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

class _RuntimeUnavailable extends Problem {
  _RuntimeUnavailable(super.text);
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
      throw _RuntimeUnavailable(
        "Job state · ${status?['state'] ?? 'unknown'}. Only running jobs can be adjusted.",
      );
    }
    final rights = job['permissions']?['myself'];
    if (rights is! List ||
        !(rights.contains('EDIT') || rights.contains('ADMIN'))) {
      throw _RuntimeUnavailable('Edit access required.');
    }
    final expiry = status['expiresAt'];
    if (expiry is! int || expiry <= 0) {
      throw _RuntimeUnavailable('No known expiry.');
    }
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
      throw _RuntimeUnavailable(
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
      throw Problem(
        expiry <= now
            ? 'This job has reached its expiry.'
            : 'Shorten by less than the time remaining.',
      );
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
  bool shorten = false;
  RuntimeTarget? target;
  String? error;
  int? expected;
  JobRequest? get ticket => widget.request;
  int get now => DateTime.now().millisecondsSinceEpoch;
  int get delta {
    if (ticket != null) {
      return signedMinutes(
        hours.text,
        minutes.text,
        subtract: ticket!.tool == AgentJobs.shorten,
      );
    }
    if (hours.text.isEmpty && minutes.text.isEmpty) {
      throw Problem('Enter a duration.');
    }
    if (hours.text.isNotEmpty && !RegExp(r'^\d{1,4}$').hasMatch(hours.text)) {
      throw Problem('Enter whole hours.');
    }
    if (minutes.text.isNotEmpty &&
        !RegExp(r'^[0-5]?\d$').hasMatch(minutes.text)) {
      throw Problem('Minutes must be between 0 and 59.');
    }
    return signedMinutes(
      hours.text.isEmpty ? '0' : hours.text,
      minutes.text.isEmpty ? '0' : minutes.text,
      subtract: shorten,
    );
  }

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

  bool unavailable = false;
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
        target = fresh;
        error = 'The latest expiry does not confirm the requested change. Check again before making another change.';
      } else {
        target = fresh;
        if (ticket != null) fresh.proposed(delta, now);
      }
    } catch (e) {
      unavailable = e is _RuntimeUnavailable;
      if (!unknown || unavailable) target = null;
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
      unavailable = e is _RuntimeUnavailable;
      if (unavailable) target = null;
      unknown = sent && e is! RejectedJob;
      error = unknown && !unavailable
          ? 'Outcome unknown. Check job before making another change.'
          : message(e);
      ticket?.state = sent && e is! RejectedJob
          ? 'outcome_unknown'
          : 'pending_review';
      if (ticket?.automatic == true) {
        if (!sent || e is RejectedJob) ticket!.state = 'failed';
        Navigator.pop(context);
        return;
      }
      setState(() => busy = false);
    }
  }

  void editDuration(VoidCallback update) => setState(() {
    error = null;
    update();
  });
  void toggleReview(bool value) {
    FocusScope.of(context).unfocus();
    editDuration(() => review = value);
  }

  @override
  Widget build(BuildContext context) => editor();
}
