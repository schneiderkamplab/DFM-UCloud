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
          device: api.demo ? null : alerts,
          onClone: (scope, label, id) {
            if (!mounted) return;
            Navigator.pop(context);
            showSubmission(scope, label, id);
          },
          onWorkspace: (key, dest) {
            if (!mounted) return;
            Navigator.pop(context);
            goSpace(
              projectScope(key),
              key == personalId
                  ? 'My workspace'
                  : projects.firstWhere(
                      (p) => p['id'] == key,
                    )['specification']['title'],
              dest,
            );
          },
        ),
      ),
    );
  }
}

class AssistantChat extends StatefulWidget {
  final void Function(String, int)? onWorkspace;
  final void Function(String?, String, String)? onClone;
  final DeviceAlerts? device;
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
    this.device,
    this.onWorkspace,
    this.onClone,
    super.key,
  });
  @override
  State<AssistantChat> createState() => _AssistantChatState();
}

class _AssistantChatState extends State<AssistantChat> {
  final input = TextEditingController();
  final scroll = ScrollController();
  final lines = <_Line>[];
  late final history = _ChatHistory(widget.api.user);
  final results = <int, ChatResult>{};
  int? pending;
  bool expanded = false;
  Future<void> saveHistory() async {
    if (widget.api.demo) return;
    try {
      await history.save(lines);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Cannot update local history. Check secure storage.',
        );
      }
    }
  }

  Future<void> privacy() async {
    final choice = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Local conversation history'),
        scrollable: true,
        content: const Text(
          'Optional. Save up to 100 messages from this conversation in secure storage on this device for your account. Messages can include private workspace information. Tool records and the unsent draft are excluded. History stays after sign-out and expires after 30 days of inactivity on next open. Restored messages are never sent to the model. New conversation clears this transcript.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, !history.enabled),
            child: Text(
              history.enabled ? 'Delete and turn off' : 'Save on this device',
            ),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    setState(() => history.enabled = choice);
    await saveHistory();
  }

  Future<void> openJob(String scope, String id) async {
    if (!allowed || !access!.workspaces.containsKey(scope)) return;
    final current = epoch, project = projectScope(scope);
    try {
      final job = await widget.api.request(
        'jobs/retrieve',
        project: project,
        query: {
          'id': id,
          'includeApplication': 'true',
          'includeUpdates': 'true',
          'includeProduct': 'true',
        },
      );
      if (!mounted || !allowed || current != epoch) return;
      if (job['id'] != id ||
          !widget.api.demo &&
              (job['owner']?['project'] != project || job['owner'] is! Map)) {
        throw Problem('Job unavailable.');
      }
      String? cloned;
      await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => JobView(
            widget.api,
            project,
            job,
            JobConnections(job, const []),
            widget.spaces[scope]!,
            onSubmitted: (id) => cloned = id,
          ),
        ),
      );
      if (mounted && cloned != null) {
        widget.onClone?.call(project, widget.spaces[scope]!, cloned!);
      }
    } catch (_) {
      if (mounted) {
        notice(context, 'Job is no longer available in this workspace.');
      }
    }
  }

  void report(String text) {
    final waiting = text.startsWith('Pending · ');
    if (!waiting && pending != null) {
      setState(() => lines[pending!] = (role: 'MCP', text: text));
      pending = null;
      return;
    }
    if (waiting) pending = lines.length;
    addLine('MCP', text);
  }

  void endPending() {
    if (pending case final int index) {
      lines[index] = (
        role: 'MCP',
        text: lines[index].text.replaceFirst('Pending', 'Unconfirmed'),
      );
      pending = null;
    }
  }

  Widget toolLine(int index, String value) {
    final result = results[index];
    final scope = result?.data['projectId'];
    final current = epoch;
    bool valid(String id) =>
        allowed &&
        epoch == current &&
        access?.workspaces.containsKey(id) == true;
    final device = widget.device;
    return ChatToolTile(
      value,
      key: PageStorageKey((epoch, index)),
      result: result,
      waiting: pending == index,
      openWorkspace: busy || widget.onWorkspace == null
          ? null
          : (id, dest) {
              if (valid(id)) widget.onWorkspace!(id, dest);
            },
      openJob: busy || scope is! String
          ? null
          : (id) {
              if (valid(scope)) openJob(scope, id);
            },
      editRule:
          busy ||
              device == null ||
              scope is! String ||
              access?.notifications != true
          ? null
          : (rule) async {
              if (!valid(scope)) return;
              final old = device.rules.all
                  .where((r) => r.project == scope && r.id == rule['id'])
                  .firstOrNull;
              if (old == null || !mapEquals(old.json, rule)) {
                notice(
                  context,
                  'This alert changed. Ask for the latest rules.',
                );
                return;
              }
              await editAlertRule(
                context,
                device,
                {scope: widget.spaces[scope]!},
                old,
                () => valid(scope),
              );
              if (mounted && valid(scope) && !device.rules.all.contains(old)) {
                notice(
                  context,
                  'Alert updated. Ask for the latest rules to refresh this snapshot.',
                );
              }
            },
    );
  }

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
      if (!widget.api.demo) {
        profile = await ChatProfile.load(widget.api.user);
        lines.addAll(await history.load());
        if (lines.isNotEmpty) {
          lines.add((
            role: 'New context',
            text:
                'Restored for viewing only. Earlier messages will not be sent.',
          ));
        }
      }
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
    composerFocus.dispose();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void reset({bool preserve = false}) {
    failedPrompt = null;
    epoch++;
    profile?.release();
    engine = null;
    busy = false;
    error = null;
    endPending();
    results.clear();
    if (!preserve) {
      lines.clear();
      if (history.enabled) saveHistory();
      input.clear();
    } else if (lines.isNotEmpty || input.text.isNotEmpty) {
      addLine(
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
        canManageAlerts: widget.device != null,
        previous: access,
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
      notifications: false, details: jobs.details,
      launches: jobs.open != null,
      stops: jobs.stopReview != null,
      runtime: jobs.runtimeReview != null,
      grants:
          false, // Reading past applications requires explicit chat consent.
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

  void addLine(String role, String text) {
    // Do not pull the reader out of an expanded result during a multi-call reply.
    final follow =
        role == 'You' || !scroll.hasClients || scroll.position.extentAfter < 50;
    setState(() => lines.add((role: role, text: text)));
    if (history.enabled && role != 'MCP') saveHistory();
    if (!follow) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
    });
  }

  final composerFocus = FocusNode();

  bool get desktopComposer => const {
    TargetPlatform.macOS,
    TargetPlatform.windows,
    TargetPlatform.linux,
  }.contains(defaultTargetPlatform);

  KeyEventResult composerKey(FocusNode _, KeyEvent event) {
    final key = event.logicalKey;
    if (key != LogicalKeyboardKey.enter &&
        key != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    final value = input.value;
    final keyboard = HardwareKeyboard.instance;
    if (!value.composing.isCollapsed ||
        keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent && !busy) {
      if (keyboard.isShiftPressed) {
        if (!value.selection.isValid) return KeyEventResult.ignored;
        Actions.invoke(
          composerFocus.context!,
          ReplaceTextIntent(
            value,
            '\n',
            value.selection,
            SelectionChangedCause.keyboard,
          ),
        );
      } else {
        unawaited(send());
      }
    }
    return KeyEventResult.handled;
  }

  String? failedPrompt;
  bool retrySafe = false;

  Widget recovery() => Wrap(
    spacing: 8,
    children: [
      if (!retrySafe)
        const Text(
          'A workspace action may have run. Check the action list before sending again.',
        ),
      TextButton(
        onPressed: busy
            ? null
            : () async {
                if (input.text.isNotEmpty &&
                    !await confirm(
                      context,
                      'Replace draft?',
                      'Replace your current message with the failed prompt?',
                    )) {
                  return;
                }
                if (!mounted || failedPrompt == null || busy) return;
                input.text = failedPrompt!;
                composerFocus.requestFocus();
                setState(() => failedPrompt = null);
              },
        child: const Text('Edit message'),
      ),
      if (retrySafe)
        TextButton(
          onPressed: busy || !allowed || input.text.isNotEmpty
              ? null
              : () {
                  input.text = failedPrompt!;
                  send();
                },
          child: const Text('Retry'),
        ),
    ],
  );
  Future<void> send() async {
    final text = input.text.trim();
    if (busy || !allowed || text.isEmpty || profile == null) return;
    final choice = access, model = profile!, current = epoch;
    bool active() => allowed && current == epoch;
    Json? preview;
    final chat = engine ??= ChatEngine(
      choice == null
          ? null
          : buildMcpRouter(
              context,
              widget.api,
              choice.workspaces,
              linked: ledger,
              onGrantPreview: (v) {
                if (active()) preview = v;
              },
              device: choice.notifications ? widget.device : null,
              details: choice.details,
              launches: choice.launches,
              stops: choice.stops,
              runtime: choice.runtime,
              grants: choice.grants,
              assistant: true,
              waived: choice.waived,
              live: active,
              onSubmitted: widget.submitted,
            ),
      model.model,
      model.request,
      active,
      (v) {
        if (active()) report(v);
      },
      onResult: (tool, data) {
        if (!active() || lines.isEmpty || lines.last.role != 'MCP') return;
        final details = tool == AgentProjects.draft ? preview : null;
        preview = null;
        if (details != null) {
          final text = jsonEncode(details);
          if (text.length <= 80000 &&
              engine!.clean(text) == text &&
              !_EditorDraft._sensitive.hasMatch(text)) {
            data['preview'] = details;
          }
        }
        final charts = <int, TelemetrySeries>{};
        if (data['section'] == 'gpu') {
          final source = Observations.of(widget.api);
          for (final rank in rows(data['ranks'])) {
            final series = source.chart(
              projectScope(data['projectId']),
              data['jobId'],
              rank,
            );
            if (series != null) charts[rank['rank']] = series;
          }
        }
        setState(() {
          if (results.length >= 32) results.remove(results.keys.first);
          results[lines.length - 1] = ChatResult(tool, data, charts: charts);
        });
      },
      embedded: model.base.scheme == 'gguf',
      protected: [model.token, if (widget.server != null) widget.server!.token],
    );
    ledger ??= chat.router;
    if (chat.clean(text) != text) {
      setState(() => error = 'Remove credentials before sending.');
      return;
    }
    busy = true;
    error = null;
    failedPrompt = null;
    input.clear();
    addLine('You', text);
    try {
      final reply = await chat.send(text);
      if (active()) addLine('Assistant', reply);
    } catch (e) {
      if (active()) {
        failedPrompt = text;
        retrySafe = !chat.attemptedWrite;
        addLine(
          'Stopped',
          e is Problem
              ? e.text
              : 'Response interrupted. Check completed actions.',
        );
      }
    } finally {
      if (active()) {
        await model.release();
        if (active()) {
          setState(() {
            endPending();
            busy = false;
          });
        }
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
          if (!widget.api.demo)
            IconButton(
              tooltip: 'Local conversation history',
              onPressed: busy || loading ? null : privacy,
              icon: Icon(
                history.enabled ? Icons.history : Icons.history_toggle_off,
              ),
            ),
          IconButton(
            tooltip: 'New conversation',
            onPressed: busy
                ? null
                : () async {
                    if (lines.isEmpty && input.text.isEmpty ||
                        await confirm(
                          context,
                          'New conversation?',
                          'Clear the transcript and draft on this device?',
                        )) {
                      if (mounted) setState(reset);
                    }
                  },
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
                        if (v != null && p != null)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(v.model, style: strong),
                            subtitle: Text(p.workspaces.values.join(', ')),
                            onTap: () => setState(() => expanded = !expanded),
                            trailing: Icon(
                              expanded ? Icons.expand_less : Icons.expand_more,
                            ),
                          ),
                        if (v == null || p == null || expanded)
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
                                    v.billing ??
                                        'Set by the supplied credential',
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
                        if (v != null)
                          SettingsSection('MCP access', [
                            if (p == null) ...[
                              const Text(
                                'Use the lightbulb beside your message for examples. Enable MCP to share workspace data and tool results with the selected model.',
                              ),
                              if (widget.server?.active == true &&
                                  widget.server?.projects != null)
                                OutlinedButton(
                                  onPressed: busy ? null : reuse,
                                  child: const Text(
                                    'Use active MCP permissions',
                                  ),
                                ),
                              OutlinedButton(
                                onPressed: busy ? null : permissions,
                                child: const Text('Configure MCP access'),
                              ),
                            ] else ...[
                              if (expanded)
                                Text(
                                  p.workspaces.values.join(' · '),
                                  style: strong,
                                ),
                              Text(
                                [
                                  p.details
                                      ? 'Detailed job data'
                                      : 'Basic data',
                                  if (p.launches) 'Start and clone',
                                  if (p.stops) 'Stop',
                                  if (p.runtime) 'Adjust time',
                                  if (p.grants) 'Application drafts',
                                  if (p.notifications) 'Alert rules',
                                ].join(' · '),
                              ),
                              if (p.waived.isNotEmpty)
                                SettingNotice(
                                  'Without confirmation · ${p.waived.map((k) => AgentJobs.actions[k]).join(", ")}',
                                  warning: true,
                                ),
                              if (expanded)
                                Text(
                                  expires == null
                                      ? 'Until chat closes'
                                      : 'Until ${MaterialLocalizations.of(context).formatShortDate(expires!)} · ${TimeOfDay.fromDateTime(expires!).format(context)}',
                                  style: small,
                                ),
                              Wrap(
                                children: [
                                  TextButton(
                                    onPressed: busy ? null : permissions,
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
                        if (lines.isEmpty && v == null)
                          const Text(
                            'After setup, choose which workspaces and actions the assistant can use.',
                          ),
                        if (lines.isEmpty && p != null)
                          const Text(
                            'Review the action list before repeating a request.',
                          ),
                        for (final (i, l) in lines.indexed)
                          if (l.role == 'MCP')
                            toolLine(i, l.text)
                          else
                            Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                border: Border.all(color: line),
                                color: l.role == 'You'
                                    ? selectionTint
                                    : l.role == 'Stopped'
                                    ? warningTint
                                    : surfaceCard,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(l.role, style: small),
                                  if (l.role == 'Assistant')
                                    AssistantReply(l.text)
                                  else
                                    SelectableText(l.text),
                                  if (i == lines.length - 1 &&
                                      failedPrompt != null)
                                    recovery(),
                                ],
                              ),
                            ),
                      ],
                    ],
                  ),
                ),
                if (busy) const LinearProgressIndicator(),
                if (error != null) Text(error!, style: small),
                if (p != null && p.waived.isNotEmpty)
                  Material(
                    color: Theme.of(context).colorScheme.errorContainer,
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.warning_amber),
                      title: Text(
                        'Automatic · ${p.waived.map((k) => AgentJobs.actions[k]).join(", ")}',
                      ),
                      trailing: TextButton(
                        onPressed: stopAccess,
                        child: const Text('Stop access'),
                      ),
                    ),
                  ),
                if (v != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                    child: Column(
                      children: [
                        Text(
                          '${v.model} · ${v.builtin ? (v.base.scheme == 'gguf' ? 'On device' : 'Apple') : v.base.host} · ${p == null ? "MCP off" : "${p.workspaces.length} ${p.workspaces.length == 1 ? 'workspace' : 'workspaces'}"}${p == null || p.waived.isEmpty ? "" : " · Automatic actions"}',
                          style: small,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Row(
                          children: [
                            ExamplePrompts(
                              p,
                              linked: inherited,
                              onChoose: busy
                                  ? null
                                  : (prompt) {
                                      if (access != p || !allowed) return;
                                      final prior = input.text.trimRight();
                                      final next = prior.isEmpty
                                          ? prompt
                                          : '$prior\n$prompt';
                                      if (next.length > 16000) {
                                        notice(
                                          context,
                                          'Shorten the message before adding an example.',
                                        );
                                        return;
                                      }
                                      input.value = TextEditingValue(
                                        text: next,
                                        selection: TextSelection.collapsed(
                                          offset: next.length,
                                        ),
                                      );
                                      composerFocus.requestFocus();
                                      setState(() {});
                                    },
                            ),
                            Expanded(
                              child: Focus(
                                canRequestFocus: false,
                                onKeyEvent: desktopComposer
                                    ? composerKey
                                    : null,
                                child: TextField(
                                  controller: input,
                                  focusNode: composerFocus,
                                  onChanged: (_) {
                                    if (failedPrompt != null) setState(() {});
                                  },
                                  minLines: 1,
                                  maxLines: 4,
                                  maxLength: 16000,
                                  enabled: desktopComposer || !busy,
                                  readOnly: busy,
                                  decoration: const InputDecoration(
                                    hintText: 'Message the assistant',
                                    counterText: '',
                                  ),
                                ),
                              ),
                            ),
                            IconButton.filled(
                              tooltip: busy ? 'Stop response' : 'Send',
                              onPressed: busy
                                  ? () {
                                      setState(() {
                                        endPending();
                                        epoch++;
                                        profile?.release();
                                        engine = null;
                                        busy = false;
                                      });
                                      addLine(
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
