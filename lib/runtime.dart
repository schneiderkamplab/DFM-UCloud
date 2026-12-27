part of 'main.dart';

int signedMinutes(String hours, String minutes, {bool subtract = false}) {
  if (!RegExp(r'^[+-]?[0-9]{1,4}$').hasMatch(hours) ||
      !RegExp(r'^[0-5]?[0-9]$').hasMatch(minutes) ||
      subtract && hours.startsWith('+')) {
    throw Problem('Enter hours and 0–59 minutes with a single sign.');
  }
  final total = int.parse(hours).abs() * 60 + int.parse(minutes);
  if (total == 0 || total > 8760 * 60) {
    throw Problem('Choose between one minute and 8760 hours.');
  }
  return (subtract || hours.startsWith('-')) ? -total : total;
}

class RuntimeTarget {
  final String id, name;
  final int expiry;
  final int? nodes;
  final Json support;
  final String product;
  RuntimeTarget._(
    this.id,
    this.name,
    this.expiry,
    this.nodes,
    this.support,
    this.product,
  );
  factory RuntimeTarget.from(Json job, String id, String? project) {
    final status = job['status'], owner = job['owner'];
    if (job['id'] != id ||
        owner is! Map ||
        !owner.containsKey('project') ||
        owner['project'] != project) {
      throw Problem('Cannot verify this workspace and job.');
    }
    if (status?['state'] != 'RUNNING') {
      throw Problem('Only running jobs can be adjusted.');
    }
    final rights = job['permissions']?['myself'];
    if (rights is! List ||
        !(rights.contains('EDIT') || rights.contains('ADMIN'))) {
      throw Problem('Edit access required.');
    }
    final expiry = status['expiresAt'];
    if (expiry is! int || expiry <= 0) throw Problem('No known expiry.');
    final backend =
        status['resolvedApplication']?['invocation']?['tool']?['tool']?['description']?['backend'];
    final key = switch (backend) {
      'DOCKER' => 'docker',
      'NATIVE' => 'native',
      'VIRTUAL_MACHINE' => 'virtualMachine',
      _ => null,
    };
    final flags = status['resolvedSupport']?['support']?[key];
    if (key == null || flags is! Json || flags['timeExtension'] != true) {
      throw Problem(
        'This backend has no confirmed runtime adjustment support.',
      );
    }
    return RuntimeTarget._(
      id,
      jobName(job),
      expiry,
      job['specification']['replicas'],
      flags,
      jsonEncode([backend, job['specification']['product']]),
    );
  }
  // Never infer reduction support from extension support or a provider name.
  bool get reductions => support['timeReduction'] == true;
  int proposed(int delta, int now) {
    if (delta == 0 || delta.abs() > 525600) throw Problem('Invalid duration.');
    if (delta < 0 && !reductions) {
      throw Problem('Shortening is not confirmed for this backend.');
    }
    final result = expiry + delta * 60000;
    if (expiry <= now || result <= now) {
      throw Problem('Both expiry times must still be in the future.');
    }
    final limit =
        support[delta < 0
            ? 'maxTimeReductionMinutes'
            : 'maxTimeExtensionMinutes'];
    if (limit is int && delta.abs() > limit) {
      throw Problem('Provider limit is $limit minutes.');
    }
    return result;
  }

  bool matches(RuntimeTarget other) =>
      expiry == other.expiry &&
      name == other.name &&
      nodes == other.nodes &&
      product == other.product &&
      reductions == other.reductions;
}

Future<String?> reviewRuntime(
  BuildContext context,
  Cloud api,
  String? project,
  String workspace,
  String id, {
  required bool Function() authorized,
  JobRequest? request,
  ValueChanged<int>? onExpiry,
}) => showDialog<String>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _RuntimeDialog(
    api,
    project,
    workspace,
    id,
    authorized,
    request,
    onExpiry,
  ),
);

class _RuntimeDialog extends StatefulWidget {
  final Cloud api;
  final String? project;
  final String workspace, id;
  final bool Function() authorized;
  final JobRequest? request;
  final ValueChanged<int>? onExpiry;
  const _RuntimeDialog(
    this.api,
    this.project,
    this.workspace,
    this.id,
    this.authorized,
    this.request,
    this.onExpiry,
  );
  @override
  State<_RuntimeDialog> createState() => _RuntimeState();
}

class _RuntimeState extends State<_RuntimeDialog> {
  final hours = TextEditingController(text: '1'),
      minutes = TextEditingController(text: '0');
  bool busy = true, review = false, unknown = false, custom = false;
  RuntimeTarget? target;
  String? error;
  int? expected;
  JobRequest? get ticket => widget.request;
  int get now => DateTime.now().millisecondsSinceEpoch;
  int get delta => signedMinutes(
    hours.text,
    minutes.text,
    subtract: ticket?.tool == AgentJobs.shorten,
  );
  bool get valid => mounted && widget.authorized() && !widget.api.closed;
  @override
  void initState() {
    super.initState();
    if (ticket != null) {
      hours.text = '${ticket!.arguments["hours"]}';
      minutes.text = '${ticket!.arguments["minutes"] ?? 0}';
      review = true;
    }
    load();
  }

  @override
  void dispose() {
    hours.dispose();
    minutes.dispose();
    super.dispose();
  }

  Future<RuntimeTarget> read() async {
    if (!valid) throw Problem('Access expired.');
    final job = await widget.api.request(
      'jobs/retrieve',
      project: widget.project,
      query: {
        'id': widget.id,
        'includeApplication': 'true',
        'includeSupport': 'true',
        'includeProduct': 'true',
      },
    );
    if (!valid) throw Problem('Access expired.');
    return RuntimeTarget.from(job, widget.id, widget.project);
  }

  void finish(RuntimeTarget fresh) {
    ticket?.expiresAt = fresh.expiry;
    ticket?.state = 'submitted';
    widget.onExpiry?.call(fresh.expiry);
    Navigator.pop(context, widget.id);
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final fresh = await read();
      if (unknown) {
        if (fresh.expiry == expected) {
          finish(fresh);
          return;
        }
        error =
            'Latest expiry · ${stamp(fresh.expiry)}. The change is still unconfirmed.';
      } else {
        target = fresh;
        if (ticket != null) fresh.proposed(delta, now);
      }
    } catch (e) {
      if (!unknown) target = null;
      error = message(e);
    }
    if (!mounted) return;
    setState(() => busy = false);
    if (ticket?.automatic == true) {
      if (target == null) {
        ticket!.state = 'failed';
        Navigator.pop(context);
      } else {
        await submit();
      }
    }
  }

  Future<void> submit() async {
    if (busy || unknown || target == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    var sent = false;
    try {
      final change = delta;
      final fresh = await read();
      if (!target!.matches(fresh)) {
        target = fresh;
        throw Problem(
          'Job or expiry changed. Review the updated time before confirming.',
        );
      }
      expected = fresh.proposed(change, now);
      if (!mounted || !valid || ModalRoute.of(context)?.isCurrent != true) {
        throw Problem('Review closed or access expired.');
      }
      ticket?.state = 'submitting';
      sent = true;
      final result = await widget.api.request(
        'jobs/extend',
        project: widget.project,
        body: {
          'items': [
            {
              'jobId': fresh.id,
              'requestedTime': {
                'hours': change ~/ 60,
                'minutes': change.remainder(60),
                'seconds': 0,
              },
            },
          ],
        },
      );
      if (result['responses'] is! List || result['responses'].length != 1) {
        throw const FormatException();
      }
      final updated = await read();
      if (updated.expiry != expected) throw Problem('Update pending.');
      finish(updated);
      return;
    } catch (e) {
      if (!mounted) return;
      unknown = sent && e is! RejectedJob;
      error = unknown
          ? 'Outcome unknown. Check job before making another change.'
          : message(e);
      ticket?.state = unknown ? 'outcome_unknown' : 'pending_review';
      if (ticket?.automatic == true) {
        if (!unknown) ticket!.state = 'failed';
        Navigator.pop(context);
        return;
      }
      setState(() => busy = false);
    }
  }

  String stamp(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.toString().split(".").first} ${d.timeZoneName}';
  }

  String span(int min) => '${min.abs() ~/ 60} h ${min.abs() % 60} min';
  @override
  Widget build(BuildContext context) {
    final t = target;
    int? proposed;
    int change = 0;
    String? invalid;
    try {
      change = delta;
      proposed = t?.proposed(change, now);
    } on Problem catch (e) {
      invalid = e.text;
    }
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(unknown ? 'Outcome unknown' : 'Adjust time'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${widget.workspace} · #${widget.id}'),
            if (t != null) ...[
              Text(t.name, style: strong),
              Text('Expires · ${stamp(t.expiry)}'),
              Text('${span((t.expiry - now) ~/ 60000)} remaining'),
              if (!review && !unknown) ...[
                Wrap(
                  children: [
                    for (final n in [1, 8, 24])
                      TextButton(
                        onPressed: () => setState(() {
                          hours.text = '$n';
                          minutes.text = '0';
                          custom = false;
                          error = null;
                        }),
                        child: Text('+$n h'),
                      ),
                    TextButton(
                      onPressed: () => setState(() => custom = true),
                      child: const Text('Custom…'),
                    ),
                  ],
                ),
                if (custom)
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Change sign',
                        onPressed: !t.reductions
                            ? null
                            : () => setState(() {
                                hours.text = hours.text.startsWith('-')
                                    ? hours.text.substring(1)
                                    : '-${hours.text.replaceFirst("+", "")}';
                              }),
                        icon: const Icon(Icons.exposure),
                      ),
                      for (final c in [hours, minutes])
                        Expanded(
                          child: TextField(
                            controller: c,
                            keyboardType: const TextInputType.numberWithOptions(
                              signed: true,
                            ),
                            onChanged: (_) => setState(() => error = null),
                            decoration: InputDecoration(
                              labelText: c == hours ? 'Hours' : 'Minutes',
                            ),
                          ),
                        ),
                    ],
                  ),
                if (!t.reductions)
                  const Text(
                    'Shortening is not confirmed for this backend.',
                    style: small,
                  ),
              ],
              if (proposed != null) ...[
                Text(
                  '${change < 0 ? "−" : "+"}${span(change)} · New expiry ${stamp(proposed)}',
                  style: strong,
                ),
                Text(
                  '${span((proposed - now) ~/ 60000)} remaining after change',
                ),
                Text(
                  t.nodes == null
                      ? 'Resource estimate unavailable'
                      : '${t.nodes} node(s) · ${(change * t.nodes! / 60).toStringAsFixed(2)} node-hours change',
                ),
                if (change < 0)
                  const Text('An earlier expiry can interrupt running work.'),
              ],
            ],
            if (busy) const LinearProgressIndicator(),
            if (error != null || invalid != null)
              Text(
                error ?? invalid!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
        actions: busy
            ? []
            : [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(unknown ? 'Close' : 'Cancel'),
                ),
                if (unknown || t == null)
                  TextButton(
                    onPressed: load,
                    child: Text(unknown ? 'Check job' : 'Retry'),
                  )
                else if (review) ...[
                  if (ticket == null)
                    TextButton(
                      onPressed: () => setState(() => review = false),
                      child: const Text('Edit'),
                    ),
                  FilledButton(
                    onPressed: proposed == null ? null : submit,
                    child: Text(change < 0 ? 'Shorten job' : 'Extend job'),
                  ),
                ] else
                  FilledButton(
                    onPressed: proposed == null
                        ? null
                        : () => setState(() => review = true),
                    child: Text(
                      change < 0 ? 'Review shortening' : 'Review extension',
                    ),
                  ),
              ],
      ),
    );
  }
}
