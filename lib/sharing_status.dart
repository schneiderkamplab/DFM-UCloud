part of 'main.dart';

enum SharingAction { stop, retry }

class SharingStatus extends StatefulWidget {
  final AgentServer? server;
  final SavedSharing? grant;
  final String reason;
  final bool persistent;
  final int? page;
  final ValueChanged<SharingAction>? onAction;
  const SharingStatus({
    super.key,
    required this.server,
    this.grant,
    this.reason = '',
    this.persistent = false,
    this.onAction,
    this.page,
  });
  @override
  State<SharingStatus> createState() => _SharingStatusState();
}

class _SharingStatusState extends State<SharingStatus>
    with WidgetsBindingObserver {
  bool reveal = false;
  String feedback = '';
  Timer? tick;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.server != null) {
      tick = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (widget.server!.active) {
          if (widget.server!.expires != null) setState(() {});
        } else {
          timer.cancel();
          setState(() {
            reveal = false;
            feedback = '';
          });
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && reveal) {
      setState(() => reveal = false);
    }
  }

  @override
  void dispose() {
    tick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> copy(bool key) async {
    final server = widget.server;
    if (server == null || !server.active) return;
    try {
      await Clipboard.setData(
        ClipboardData(text: key ? server.token : server.url),
      );
      if (mounted) {
        setState(() => feedback = key ? 'MCP key copied' : 'Server URL copied');
      }
    } catch (_) {
      if (mounted) setState(() => feedback = 'Clipboard unavailable');
    }
  }

  void perform(SharingAction action) {
    if (widget.onAction == null) {
      Navigator.pop(context, action);
    } else {
      widget.onAction!(action);
    }
  }

  Future<void> stop() async {
    setState(() => reveal = false);
    final approved = await confirm(
      context,
      widget.server == null ? 'Remove saved access?' : 'Stop agent access?',
      'This revokes the MCP key for all shared workspaces. Connected clients will lose access. Running jobs are unaffected.',
    );
    if (mounted && approved) perform(SharingAction.stop);
  }

  Widget field(AgentServer server, bool secret) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(secret ? 'MCP key' : 'Server URL', style: small),
            Text(
              secret ? (reveal ? server.token : '•••• •••• ••••') : server.url,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            ),
          ],
        ),
      ),
      if (secret)
        IconButton(
          tooltip: reveal ? 'Hide MCP key' : 'Show MCP key',
          onPressed: () => setState(() => reveal = !reveal && server.active),
          icon: Icon(
            reveal ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          ),
        ),
      IconButton(
        tooltip: secret ? 'Copy MCP key' : 'Copy server URL',
        icon: Icon(Icons.copy_outlined, color: blue, size: 19),
        onPressed: () => copy(secret),
      ),
    ],
  );

  int standalone = 0;
  int get section => widget.page ?? standalone;
  @override
  void didUpdateWidget(SharingStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.page != oldWidget.page) {
      reveal = false;
      feedback = '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final server = widget.server, grant = widget.grant;
    final paused = server == null;
    final active = server?.active == true;
    final access = server?.access;
    final details = paused ? grant?.details == true : access?.details == true;
    final launches = paused ? grant?.launches == true : access?.open != null;
    final runtime = paused
        ? grant?.runtime == true
        : access?.runtimeReview != null;
    final grants = paused ? grant?.grants == true : access?.grantReview != null;
    final waived =
        (paused ? grant?.waived : access?.waived) ?? const <String>{};
    final stops = paused ? grant?.stops == true : access?.stopReview != null;
    final workspaces =
        server?.projects?.allowed ??
        grant?.selection ??
        const <String, String>{};
    final end = server?.expires;
    final remaining = end == null
        ? null
        : math.max(
            1,
            (end.difference(DateTime.now()).inMilliseconds / 60000).ceil(),
          );
    return _accessDialog(
      active
          ? 'Active'
          : paused
          ? 'Paused'
          : 'Expired',
      [
        if (widget.page == null)
          Subtabs(
            const ['Connection', 'Permissions', 'Activity'],
            section,
            (v) => setState(() {
              standalone = v;
              reveal = false;
            }),
          ),
        if (section == 2)
          _accessCard('Recent requests', [
            if (server?.projects?.activity.isNotEmpty != true)
              const Text('No tool requests in this session.'),
            for (final entry in server?.projects?.activity ?? [])
              ListTile(
                title: Text(entry.tool),
                subtitle: Text(
                  '${entry.workspace} · ${TimeOfDay.fromDateTime(entry.time).format(context)}',
                ),
              ),
          ]),
        if (section != 2 && waived.isNotEmpty)
          SettingNotice(
            'Without confirmation · ${waived.map((k) => AgentJobs.actions[k]).join(", ")}',
            warning: true,
          ),
        if (section == 0)
          if (active) ...[
            _accessCard(
              waived.isNotEmpty
                  ? 'Automatic actions'
                  : _accessMode(launches || grants || runtime, stops),
              [
                Text(
                  end == null
                      ? (widget.persistent
                            ? 'Saved in Keychain. Signing out pauses access.'
                            : 'Access ends at sign-out or quit.')
                      : 'Expires ${MaterialLocalizations.of(context).formatShortDate(end)} at ${TimeOfDay.fromDateTime(end).format(context)}',
                  style: small,
                ),
              ],
              trailing: remaining == null
                  ? (widget.persistent ? 'Until stopped' : 'This session')
                  : '$remaining min left',
            ),
            _accessCard('Connect your client', [
              Text('Streamable HTTP · Bearer authentication', style: small),
              field(server!, false),
              const Divider(),
              field(server, true),
              if (feedback.isNotEmpty)
                Semantics(
                  liveRegion: true,
                  child: Text(feedback, style: small.copyWith(color: sea)),
                ),
              const SizedBox(height: 8),
              Text(
                'Use the key only in a trusted client’s secure credential field. Clipboard history may retain it.',
                style: TextStyle(color: amber, fontSize: 13),
              ),
            ]),
          ] else
            _accessCard(paused ? 'Saved access · Offline' : 'Access ended', [
              if (paused)
                for (final e in workspaces.entries)
                  Text('${e.value} · ${e.key}', style: strong),
              Text(
                paused ? widget.reason : 'The server is no longer accepting connections. Close this dialog to set up new access.',
              ),
            ]),
        if (section == 1 && (active || paused) && workspaces.isNotEmpty)
          _accessCard(paused ? 'Saved permissions' : 'Access summary', [
            for (final e in workspaces.entries)
              Text('${e.value} · ${e.key}', style: strong),
            const SizedBox(height: 6),
            Text(_basicRead, style: small),
            for (final (label, value) in [
              ('Job details and connections', details ? 'Shared' : 'Off'),
              (
                'Start and clone requests',
                launches
                    ? (waived.contains(AgentJobs.start) ||
                              waived.contains(AgentJobs.clone)
                          ? 'Check exceptions'
                          : 'Review required')
                    : 'Off',
              ),
              (
                'Stop and cancel requests',
                stops
                    ? (waived.contains(AgentJobs.stop)
                          ? 'Automatic'
                          : 'Review required')
                    : 'Off',
              ),
              for (final tool in [AgentJobs.extend, AgentJobs.shorten])
                (
                  AgentJobs.actions[tool]!,
                  runtime
                      ? (waived.contains(tool)
                            ? 'Automatic'
                            : 'Review required')
                      : 'Off',
                ),
              (
                'Resource applications',
                grants
                    ? (waived.contains(AgentJobs.apply)
                          ? 'Automatic'
                          : 'Review required')
                    : 'Off',
              ),
            ]) ...[
              const Divider(height: 18),
              Row(
                children: [
                  Expanded(child: Text(label)),
                  Text(
                    value,
                    style: small.copyWith(color: value == 'Off' ? muted : sea),
                  ),
                ],
              ),
            ],
          ]),
        if (active)
          Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(
              'Stop access before changing workspaces or permissions.',
              style: small,
            ),
          ),
      ],
      [
        if (active || paused)
          Flexible(
            child: TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.red.shade800),
              onPressed: stop,
              child: Text(paused ? 'Remove saved access' : 'Stop access'),
            ),
          ),
        const Spacer(),
        if (paused && grant != null)
          TextButton(
            onPressed: () => perform(SharingAction.retry),
            child: const Text('Retry'),
          ),
        if (widget.onAction == null)
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
      ],
      inline: widget.onAction != null,
    );
  }
}
