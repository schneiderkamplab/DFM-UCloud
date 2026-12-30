part of 'main.dart';

List<WebTarget> _webChoices(JobConnections info, bool detail, int rank) {
  final choices = info.web.toList();
  if (detail && !choices.any((v) => v.rank == rank && v.target == null)) {
    choices.add((rank: rank, target: null));
  }
  choices.sort(
    (a, b) => a.rank != b.rank
        ? a.rank.compareTo(b.rank)
        : (a.target ?? '').compareTo(b.target ?? ''),
  );
  return choices;
}

ButtonStyle _jobButtonStyle(BuildContext context, {bool connect = false}) =>
    OutlinedButton.styleFrom(
      minimumSize: Size(48, _hitHeight(context, 34)),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      foregroundColor: connect ? sea : blue,
      side: BorderSide(
        color: connect
            ? sea.withValues(alpha: .34)
            : blue.withValues(alpha: .32),
      ),
      backgroundColor: connect ? successTint : surfaceCard,
    );
List<Widget> jobActions(
  BuildContext context,
  Cloud api,
  String? project,
  Json job,
  JobConnections info,
  JobConnections? Function() current, {
  InterfaceDetail level = InterfaceDetail.expert,
  bool detail = false,
  int rank = 0,
}) {
  final String id = job['id'];
  final target = info.target;
  final choices = _webChoices(info, detail, rank);
  bool validSsh() {
    final now = current()?.target;
    return !api.closed &&
        now != null &&
        now.endpoint == target?.endpoint &&
        now.user == target?.user;
  }

  Widget action(String label, IconData icon, WidgetBuilder builder) {
    void show() => showDialog<void>(
      context: context,
      builder: builder,
      barrierDismissible: false,
    );
    return detail
        ? OutlinedButton.icon(
            onPressed: show,
            icon: Icon(icon, size: 17),
            label: Text(label),
          )
        : OutlinedButton(
            style: _jobButtonStyle(context, connect: true),
            onPressed: show,
            child: Text(label),
          );
  }

  return [
    if (target != null)
      action(
        'SSH',
        Icons.terminal,
        (_) => TerminalDialog(
          simple: level.basic,
          account: api.user,
          jobName: jobName(job),
          manageKeys: api.demo
              ? null
              : (_) => KeyManager(
                  api,
                  project,
                  project ?? "My workspace",
                  showExport: level.full,
                ),
          target: target,
          jobId: id,
          demo: api.demo,
          current: validSsh,
        ),
      ),
    if (choices.isNotEmpty)
      action(
        'Web',
        Icons.language,
        (_) => JobWebDialog(
          api: api,
          project: project,
          id: id,
          name: jobName(job),
          choices: choices,
          rank: rank,
          current: (choice) {
            final now = current();
            return now != null &&
                (now.web.contains(choice) || detail && choice.target == null);
          },
        ),
      ),
  ];
}

Future<void> _launchInterface(Uri uri, bool internal) async {
  if (!internal) {
    await openWeb(uri.toString());
    return;
  }
  if (Platform.isIOS || Platform.isAndroid) {
    final mode = await supportsLaunchMode(LaunchMode.inAppBrowserView)
        ? LaunchMode.inAppBrowserView
        : LaunchMode.inAppWebView;
    if (!await launchUrl(uri, mode: mode)) {
      throw Problem('In-app browser unavailable. Try the default browser.');
    }
  } else {
    await loginChannel.invokeMethod<void>('jobWeb', uri.toString());
  }
}

class JobWebDialog extends StatefulWidget {
  final Cloud api;
  final String? project;
  final String id, name;
  final List<WebTarget> choices;
  final int rank;
  final bool copyLink;
  final bool Function(WebTarget) current;
  final Future<void> Function(Uri, bool) launch;
  const JobWebDialog({
    super.key,
    required this.api,
    required this.project,
    required this.id,
    required this.name,
    required this.choices,
    required this.current,
    this.rank = 0,
    this.copyLink = false,
    this.launch = _launchInterface,
  });
  @override
  State<JobWebDialog> createState() => _JobWebDialogState();
}

class _JobWebDialogState extends State<JobWebDialog> {
  late final prefs = JobChoices(widget.api.user, widget.id, 'web');
  late WebTarget choice;
  bool internal = false, loading = true, busy = false, remembered = false;
  String? error;
  String fingerprint(WebTarget t) =>
      sha256.convert(utf8.encode(jsonEncode([t.rank, t.target]))).toString();
  @override
  void initState() {
    super.initState();
    choice =
        widget.choices
            .where((t) => t.rank == widget.rank && t.target == null)
            .firstOrNull ??
        widget.choices.first;
    loading = !widget.api.demo;
    if (loading) restore();
  }

  Future<void> restore() async {
    try {
      final saved = prefs.load(await SharedPreferences.getInstance());
      if (saved != null) {
        remembered = true;
        internal = saved.startsWith('internal/');
        choice =
            widget.choices
                .where((t) => fingerprint(t) == saved.split('/').last)
                .firstOrNull ??
            choice;
      }
    } catch (_) {}
    if (mounted) setState(() => loading = false);
  }

  bool get valid => mounted && !widget.api.closed && widget.current(choice);
  Future<void> open() async {
    if (busy || loading || widget.api.demo) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (!valid) {
        throw Problem('Job or interface unavailable. Refresh and try again.');
      }
      final reply = await widget.api.bulk(
        'jobs/interactiveSession',
        widget.project,
        {
          'id': widget.id,
          'rank': choice.rank,
          'sessionType': 'WEB',
          if (choice.target != null) 'target': choice.target,
        },
      );
      if (!valid) {
        throw Problem('Job or interface unavailable. Refresh and try again.');
      }
      final session = reply['session'];
      if (session is! Json ||
          session['type'] != 'web' ||
          session['jobId'] != widget.id) {
        throw Problem('No web interface for this job.');
      }
      final url = session['redirectClientTo'];
      final uri = url is String ? Uri.tryParse(url) : null;
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw Problem('Invalid HTTPS address for this interface.');
      }
      if (widget.copyLink) {
        await Clipboard.setData(ClipboardData(text: uri.toString()));
        if (mounted) {
          notice(context, 'Private web address copied');
          Navigator.pop(context);
        }
        return;
      }
      await widget.launch(uri, internal);
      try {
        await prefs.save(
          await SharedPreferences.getInstance(),
          "${internal ? 'internal' : 'external'}/${fingerprint(choice)}",
        );
      } catch (_) {}
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e is Problem
              ? message(e)
              : widget.copyLink
              ? 'Could not copy the web address.'
              : 'Could not open the interface. Try a different browser.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: Text(widget.copyLink ? 'Copy web address?' : 'Web interface'),
      insetPadding: const EdgeInsets.all(16),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${widget.name} · #${widget.id}', style: strong),
              const SizedBox(height: 14),
              if (loading)
                const LinearProgressIndicator()
              else ...[
                SettingsSection('Interface', [
                  if (widget.choices.length > 1)
                    DropdownButtonFormField<WebTarget>(
                      initialValue: choice,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Endpoint and rank',
                      ),
                      items: [
                        for (final t in widget.choices)
                          DropdownMenuItem(
                            value: t,
                            child: Text(
                              "${t.target ?? 'Default'} · Rank ${t.rank}",
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (v) => setState(() => choice = v!),
                    )
                  else
                    Text('${choice.target ?? "Default"} · Rank ${choice.rank}'),
                ]),
                if (widget.copyLink)
                  const Text(
                    'This creates a private session link and puts it on your clipboard. Anyone with the link may be able to access the interface. Do not share it.',
                  )
                else ...[
                  SettingsSection('Browser', [
                    if (remembered)
                      const Text(
                        'Restored the browser preference for this job.',
                      ),
                    RadioGroup<bool>(
                      groupValue: internal,
                      onChanged: (v) => setState(() => internal = v!),
                      child: Column(
                        children: [
                          for (final v in [true, false])
                            RadioListTile<bool>(
                              contentPadding: EdgeInsets.zero,
                              value: v,
                              enabled: !busy,
                              title: Text(
                                v ? 'In-app browser' : 'Default browser',
                              ),
                              subtitle: Text(
                                v ? 'Stay in UCloud' : 'Open in a separate app',
                                style: small,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ]),
                ],
                if (widget.api.demo)
                  Text('Demo jobs have no web interface.', style: small),
                if (error != null) Text(error!, style: TextStyle(color: amber)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: busy || loading || widget.api.demo ? null : open,
          child: Text(
            widget.copyLink
                ? (busy ? 'Copying…' : 'Create and copy')
                : busy
                ? 'Opening…'
                : internal
                ? 'Open in app'
                : 'Open in browser',
          ),
        ),
      ],
    ),
  );
}

List<Widget> connectionRows(
  BuildContext context,
  Cloud api,
  String? project,
  Json job,
  JobConnections info,
  JobConnections? Function() currentConnections, {
  required bool detail,
  int rank = 0,
}) {
  final String id = job['id'];
  final choices = _webChoices(info, detail, rank);
  void copyWeb() => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => JobWebDialog(
      api: api,
      project: project,
      id: id,
      name: jobName(job),
      choices: choices,
      rank: rank,
      copyLink: true,
      current: (choice) {
        final now = currentConnections();
        return now != null && _webChoices(now, detail, rank).contains(choice);
      },
    ),
  );
  return [
    _ConnectionRow('SSH', info.sshEndpoint, canCopy: info.target != null),
    if (info.target case final target?)
      _ConnectionRow('SSH command', target.command(ShellMode.plain, '')),
    for (final address in info.addresses.keys)
      _ConnectionRow('Public IP', address),
    if (info.addresses.isEmpty || info.ipNote != null)
      _ConnectionRow(
        'Public IP',
        info.ipNote ?? 'None reported',
        canCopy: false,
      ),
    if (choices.isNotEmpty)
      _ConnectionRow(
        'Web address',
        api.demo ? 'Unavailable in demo' : 'Private session link',
        canCopy: !api.demo,
        action: copyWeb,
      ),
    _ConnectionRow('App ports', info.appPorts, canCopy: info.ports.isNotEmpty),
    for (final entry in info.fields.entries)
      if (entry.key.startsWith('Firewall'))
        _ConnectionRow(entry.key, entry.value),
    Text(
      'App ports are internal. Firewall rules alone cannot confirm a listening service.',
      style: small,
    ),
  ];
}
