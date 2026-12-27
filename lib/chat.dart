part of 'main.dart';

extension _HomeChat on _HomeState {
  void openChat() {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => AssistantChat(
          api,
          {
            if (api.personalAvailable) personalId: 'My workspace',
            for (final p in projects) p['id']: p['specification']['title'],
          },
          project ?? personalId,
          agent,
          submitted,
        ),
      ),
    );
  }
}

class AssistantChat extends StatefulWidget {
  final Cloud api;
  final Map<String, String> spaces;
  final String current;
  final AgentServer? server;
  final void Function(String?, JobRequest, String) submitted;
  const AssistantChat(
    this.api,
    this.spaces,
    this.current,
    this.server,
    this.submitted, {
    super.key,
  });
  @override
  State<AssistantChat> createState() => _AssistantChatState();
}

class _AssistantChatState extends State<AssistantChat> {
  final input = TextEditingController();
  final scroll = ScrollController();
  final lines = <({String role, String text})>[];
  ChatProfile? profile;
  SharingChoice? access;
  DateTime? expires;
  ChatEngine? engine;
  AgentProjects? ledger;
  Timer? timer;
  bool loading = true, busy = false, inherited = false;
  int epoch = 0;
  String? error;
  @override
  void initState() {
    super.initState();
    restore();
  }

  Future<void> restore() async {
    try {
      if (!widget.api.demo) profile = await ChatProfile.load(widget.api.user);
    } catch (_) {
      error = 'Cannot load model settings. Check secure storage.';
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  void dispose() {
    epoch++;
    profile?.release();
    timer?.cancel();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void reset({bool preserve = false}) {
    epoch++;
    profile?.release();
    engine = null;
    busy = false;
    error = null;
    if (!preserve) {
      lines.clear();
      input.clear();
    } else if (lines.isNotEmpty || input.text.isNotEmpty) {
      line(
        'New context',
        'Model or permissions changed. Earlier messages stay here and are excluded from future requests. Review your draft before sending.',
      );
    }
  }

  void stopAccess() {
    setState(() {
      reset(preserve: true);
      ledger = null;
      access = null;
      timer?.cancel();
      inherited = false;
      expires = null;
    });
  }

  bool get allowed =>
      mounted &&
      !widget.api.closed &&
      profile != null &&
      (!inherited || widget.server?.active == true) &&
      (expires == null || expires!.isAfter(DateTime.now()));
  void grant(SharingChoice choice, {bool linked = false}) {
    setState(() {
      reset(preserve: true);
      ledger = linked ? widget.server?.projects : null;
      access = choice;
      inherited = linked;
      expires = linked
          ? widget.server?.expires
          : choice.lifetime == null
          ? null
          : DateTime.now().add(choice.lifetime!);
      timer?.cancel();
      timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!allowed) stopAccess();
      });
    });
  }

  Future<void> permissions() async {
    final choice = await showDialog<SharingChoice>(
      context: context,
      builder: (_) => SharingOptions(
        widget.spaces[widget.current] ?? widget.current,
        false,
        choices: widget.spaces,
        current: widget.current,
        internal: true,
      ),
    );
    if (mounted && choice != null) grant(choice);
  }

  Future<void> reuse() async {
    final server = widget.server!;
    if (!server.active) return;
    final jobs = server.projects!.defaults;
    if (jobs.waived.isNotEmpty &&
        !await confirm(
          context,
          'Use automatic actions?',
          'These MCP actions can run without review · ${jobs.waived.map((k) => AgentJobs.actions[k]).join(", ")}. A model mistake or untrusted tool output can cause real changes.',
        )) {
      return;
    }
    if (!mounted || !server.active) return;
    grant((
      workspaces: server.projects!.allowed,
      details: jobs.details,
      launches: jobs.open != null,
      stops: jobs.stopReview != null,
      runtime: jobs.runtimeReview != null,
      grants: jobs.grantReview != null,
      waived: jobs.waived,
      lifetime: null,
    ), linked: true);
  }

  Future<void> settings() async {
    final result = await Navigator.push<Object>(
      context,
      MaterialPageRoute(
        builder: (_) => ModelSettings(widget.api, widget.spaces, profile),
      ),
    );
    if (!mounted || result == null) return;
    stopAccess();
    setState(() => profile = result is ChatProfile ? result : null);
  }

  void line(String role, String text) {
    setState(() => lines.add((role: role, text: text)));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
    });
  }

  Future<void> send() async {
    final text = input.text.trim();
    if (busy || !allowed || text.isEmpty || profile == null) return;
    final choice = access, model = profile!, current = epoch;
    bool active() => allowed && current == epoch;
    final chat = engine ??= ChatEngine(
      choice == null
          ? null
          : buildMcpRouter(
              context,
              widget.api,
              choice.workspaces,
              linked: ledger,
              details: choice.details,
              launches: choice.launches,
              stops: choice.stops,
              runtime: choice.runtime,
              grants: choice.grants,
              waived: choice.waived,
              live: active,
              onSubmitted: widget.submitted,
            ),
      model.model,
      model.request,
      active,
      (v) {
        if (active()) line('MCP', v);
      },
      protected: [model.token, if (widget.server != null) widget.server!.token],
    );
    ledger ??= chat.router;
    if (chat.clean(text) != text) {
      setState(() => error = 'Remove credentials before sending.');
      return;
    }
    busy = true;
    error = null;
    input.clear();
    line('You', text);
    try {
      final reply = await chat.send(text);
      if (active()) line('Assistant', reply);
    } catch (e) {
      if (active()) {
        line(
          'Stopped',
          e is Problem
              ? e.text
              : 'Response interrupted. Check completed actions.',
        );
      }
    } finally {
      if (active()) {
        await model.release();
        if (active()) setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = profile, p = access;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Assistant'),
        actions: [
          IconButton(
            tooltip: 'New conversation',
            onPressed: busy ? null : () => setState(reset),
            icon: const Icon(Icons.add_comment_outlined),
          ),
          IconButton(
            tooltip: 'Model settings',
            onPressed: busy || loading ? null : settings,
            icon: const Icon(Icons.tune),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    controller: scroll,
                    padding: const EdgeInsets.all(14),
                    children: [
                      if (loading)
                        const LinearProgressIndicator()
                      else ...[
                        SettingsSection(
                          'Model',
                          [
                            if (v == null)
                              const Text(
                                'Choose a provider or run a model on this device.',
                              )
                            else ...[
                              Text(v.model, style: strong),
                              if (v.source != v.model) Text(v.source),
                              if (!v.builtin)
                                SettingDetail(
                                  'AI billing',
                                  v.billing ?? 'Set by the supplied credential',
                                ),
                            ],
                            if (v == null)
                              FilledButton(
                                onPressed: settings,
                                child: const Text('Configure model'),
                              ),
                          ],
                          action: v == null
                              ? null
                              : TextButton(
                                  onPressed: busy ? null : settings,
                                  child: const Text('Change'),
                                ),
                        ),
                        SettingsSection('MCP access', [
                          if (p == null) ...[
                            const Text(
                              'You can chat without tools. Enable MCP to share workspace data and tool results with the selected model.',
                            ),
                            if (widget.server?.active == true &&
                                widget.server?.projects != null)
                              OutlinedButton(
                                onPressed: busy || v == null ? null : reuse,
                                child: const Text('Use active MCP permissions'),
                              ),
                            OutlinedButton(
                              onPressed: busy || v == null ? null : permissions,
                              child: const Text('Configure MCP access'),
                            ),
                          ] else ...[
                            Text(
                              p.workspaces.values.join(' · '),
                              style: strong,
                            ),
                            Text(
                              [
                                p.details ? 'Detailed job data' : 'Basic data',
                                if (p.launches) 'Start and clone',
                                if (p.stops) 'Stop',
                                if (p.runtime) 'Adjust time',
                                if (p.grants) 'Applications',
                              ].join(' · '),
                            ),
                            if (p.waived.isNotEmpty)
                              SettingNotice(
                                'Without confirmation · ${p.waived.map((k) => AgentJobs.actions[k]).join(", ")}',
                                warning: true,
                              ),
                            Text(
                              expires == null
                                  ? 'Until chat closes'
                                  : 'Until ${MaterialLocalizations.of(context).formatShortDate(expires!)} · ${TimeOfDay.fromDateTime(expires!).format(context)}',
                              style: small,
                            ),
                            Wrap(
                              children: [
                                TextButton(
                                  onPressed: busy || v == null
                                      ? null
                                      : permissions,
                                  child: const Text('Change access'),
                                ),
                                TextButton(
                                  onPressed: stopAccess,
                                  child: const Text('Stop access'),
                                ),
                              ],
                            ),
                          ],
                        ]),
                        if (lines.isEmpty)
                          const Text(
                            'Ask about jobs, available machines or allocations, or describe a task. Review the action list before repeating a request.',
                          ),
                        for (final l in lines)
                          Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: l.role == 'You'
                                  ? const Color(0xffe6f0ff)
                                  : l.role == 'Stopped'
                                  ? const Color(0xffffefe4)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(l.role, style: small),
                                SelectableText(
                                  l.text,
                                  style: l.role == 'MCP' ? small : null,
                                ),
                              ],
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
                if (busy) const LinearProgressIndicator(),
                if (error != null) Text(error!, style: small),
                if (v != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                    child: Column(
                      children: [
                        Text(
                          '${v.model} · ${v.builtin ? (v.base.scheme == 'gguf' ? 'On device' : 'Apple') : v.base.host} · ${p == null ? "MCP off" : "${p.workspaces.length} workspace(s)"}${p == null || p.waived.isEmpty ? "" : " · Automatic actions"}',
                          style: small,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: input,
                                minLines: 1,
                                maxLines: 4,
                                maxLength: 16000,
                                enabled: !busy,
                                decoration: const InputDecoration(
                                  hintText: 'Message the assistant',
                                  counterText: '',
                                ),
                              ),
                            ),
                            IconButton.filled(
                              tooltip: busy ? 'Stop response' : 'Send',
                              onPressed: busy
                                  ? () {
                                      setState(() {
                                        epoch++;
                                        profile?.release();
                                        engine = null;
                                        busy = false;
                                      });
                                      line(
                                        'Stopped',
                                        'No further calls. Submitted actions cannot be undone.',
                                      );
                                    }
                                  : send,
                              icon: Icon(busy ? Icons.stop : Icons.send),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
