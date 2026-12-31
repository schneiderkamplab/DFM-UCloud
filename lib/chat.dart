part of 'main.dart';

extension _HomeChat on _HomeState {
  void openChat({int? tourStart, String? draft, SharingChoice? initialAccess}) {
    if (panelBusy) return;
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
          tourStart: tourStart,
          book: widget.automaticGuides || tourStart != null ? guideBook : null,
          device: api.demo ? null : alerts,
          initialAccess: initialAccess,
          draft: draft,
          detail: detail,
          workspaceChat: () {
            Navigator.pop(context);
            goSpace(project, title, 4);
            updateHome(() {
              viewMemory.threads = true;
              viewMemory.sections[4] = 4;
            });
          },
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
  final VoidCallback? workspaceChat;
  final String? draft;
  final SharingChoice? initialAccess;
  final int? tourStart;
  final GuideBook? book;
  final DeviceAlerts? device;
  final Future<ChatProfile?> Function(String) loadProfile;
  final Cloud api;
  final Map<String, String> spaces;
  final String current;
  final AgentServer? server;
  final void Function(String?, JobRequest, String) submitted;
  final InterfaceDetail detail;
  const AssistantChat(
    this.api,
    this.spaces,
    this.current,
    this.server,
    this.submitted, {
    this.tourStart,
    this.book,
    this.loadProfile = ChatProfile.load,
    this.device,
    this.detail = InterfaceDetail.expert,
    this.workspaceChat,
    this.initialAccess,
    this.draft,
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
  bool extraTools = false;
  InterfaceDetail get chatDetail =>
      extraTools ? InterfaceDetail.expert : widget.detail;
  late final history = _ChatHistory.forApi(widget.api);
  List<_Line> get lines => history.current.lines;
  Map<int, ChatResult> get results => history.current.results;
  final engines = <_Conversation, ChatEngine>{};
  int? pending;
  bool expanded = false;
  Future<void> saveHistory() async {
    if (widget.api.demo) return;
    try {
      await history.save();
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Cannot update local history. Check secure storage.',
        );
      }
    }
  }

  void selectChat(_Conversation? target, {bool deleting = false}) {
    if (busy || loading || target == history.current) return;
    if (!deleting &&
        target == null &&
        lines.isEmpty &&
        input.text.isEmpty &&
        history.current.draft.isEmpty &&
        history.current.name == null) {
      composerFocus.requestFocus();
      return;
    }
    final old = history.current;
    setState(() {
      if (!deleting) {
        history.rememberDraft(input.text);
      } else {
        history.chats.remove(old);
        engines.remove(old);
      }
      reset();
      expanded = false;
      history.current = target ?? _Conversation();
      input.text = history.current.draft;
    });
    if (history.enabled) saveHistory();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
      if (desktopComposer && profile != null) composerFocus.requestFocus();
    });
  }

  Future<void> editChat(_Conversation chat, _ChatAction action) async {
    if (action == _ChatAction.delete) {
      final remove = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Delete chat?'),
          content: Text(
            '“${chat.title}” and its draft will be removed from this device.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (!mounted || remove != true) return;
      if (chat == history.current) {
        selectChat(
          history.chats.where((c) => c != chat).firstOrNull,
          deleting: true,
        );
        return;
      }
      setState(() {
        history.chats.remove(chat);
        engines.remove(chat);
      });
    } else {
      final form = GlobalKey<FormState>();
      String? title;
      final renamed = await showDialog<String>(
        context: context,
        builder: (c) {
          void submit() {
            if (!form.currentState!.validate()) return;
            form.currentState!.save();
            Navigator.pop(c, title);
          }

          return AlertDialog(
            title: const Text('Rename chat'),
            content: Form(
              key: form,
              child: TextFormField(
                autofocus: true,
                initialValue: chat.title,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'Chat name'),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Enter a name'
                    : sensitiveSetting.hasMatch(v)
                    ? 'Choose a name without credentials'
                    : null,
                onSaved: (v) => title = v!.trim(),
                onFieldSubmitted: (_) => submit(),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Cancel'),
              ),
              FilledButton(onPressed: submit, child: const Text('Rename')),
            ],
          );
        },
      );
      if (!mounted || renamed == null) return;
      setState(() {
        chat.name = renamed;
        history.touch(chat);
      });
    }
    if (history.enabled) await saveHistory();
  }

  Future<void> privacy() async {
    final choice = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Local conversation history'),
        scrollable: true,
        content: Text(
          history.enabled
              ? 'Delete all saved chats from secure storage and turn off local history? Open chats remain available until sign-out.'
              : 'Save up to 100 messages per chat in secure storage on this device for your account. Messages can include private workspace information. Drafts and tool results stay in memory only. Saved chats survive sign-out and expire after 30 days of inactivity on next open. Restored messages are never sent to the model.',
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
            detail: chatDetail,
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
      showReceipt: chatDetail.full,
      waiting: pending == index,
      openWorkspace: busy || access == null || widget.onWorkspace == null
          ? null
          : (id, dest) {
              if (valid(id)) widget.onWorkspace!(id, dest);
            },
      openJob: busy || scope is! String || !valid(scope)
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

  Future<void> reviewImport(String text, {bool newChat = false}) async {
    if (busy || loading || widget.api.closed) return;
    final source = widget.api, identity = source.user, scope = widget.current;
    final destination = profile,
        permissions = access,
        previous = history.current;
    final where = destination == null
        ? 'No model configured'
        : destination.builtin
        ? 'On device'
        : destination.base.host;
    final shares = permissions == null
        ? 'MCP off'
        : [
            'MCP · ${permissions.workspaces.values.join(", ")}',
            [
              'Read jobs',
              if (permissions.details) 'details',
              if (permissions.launches) 'launch',
              if (permissions.stops) 'stop/cancel',
              if (permissions.grants) 'applications',
              if (permissions.runtime) 'runtime',
              if (permissions.notifications) 'alerts',
            ].join(' · '),
            if (permissions.waived.isNotEmpty)
              'Without confirmation · ${permissions.waived.join(", ")}',
          ].join('\n');
    if (sensitiveSetting.hasMatch(text)) {
      notice(
        context,
        'Possible credentials detected. Select a smaller excerpt without private values.',
      );
      return;
    }
    final draft = await _input(
      context,
      'Review Assistant draft · $where',
      'Draft · review before sending',
      introduction: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (destination != null)
            Text(
              '${destination.model} · ${destination.builtin ? "On this device" : destination.base.toString()}',
            ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
              permissions == null
                  ? 'MCP off'
                  : 'MCP · ${permissions.workspaces.length} workspaces',
            ),
            initiallyExpanded: permissions?.waived.isNotEmpty == true,
            children: [Text(shares)],
          ),
          const Text('Only this excerpt moves. No automatic send.'),
          const SizedBox(height: 12),
        ],
      ),
      initial: text,
      lines: 8,
      action: 'Use draft',
    );
    if (!mounted ||
        draft == null ||
        busy ||
        widget.api.closed ||
        source != widget.api ||
        source.user != identity ||
        scope != widget.current ||
        destination != profile ||
        permissions != access ||
        previous != history.current) {
      return;
    }
    final combined = newChat || input.text.isEmpty
        ? draft
        : '${input.text}\n$draft';
    if (sensitiveSetting.hasMatch(combined)) {
      notice(context, 'Remove possible credentials before importing.');
      return;
    }
    if (combined.length > 16000) {
      notice(
        context,
        'The draft exceeds 16,000 characters. Choose a smaller excerpt.',
      );
      return;
    }
    if (newChat) selectChat(null);
    input.value = TextEditingValue(
      text: combined,
      selection: TextSelection.collapsed(offset: combined.length),
    );
    composerFocus.requestFocus();
    setState(() {});
  }

  Future<void> importText({bool drive = false}) async {
    final chat = history.current,
        source = widget.api,
        identity = source.user,
        workspace = widget.current;
    bool valid() =>
        mounted &&
        chat == history.current &&
        widget.api == source &&
        !source.closed &&
        source.user == identity &&
        widget.current == workspace;
    try {
      List<int> bytes;
      if (drive) {
        final key = widget.current;
        final store = StorageSources(
          widget.api,
          key == personalId ? null : key,
          widget.spaces[key] ?? 'Workspace',
          false,
        );
        final path = await _pickStorageFile(context, store);
        if (!valid() || path == null) {
          return;
        }
        final scope = store.scope(path);
        bytes = await widget.api.fileBytes(
          scope.isEmpty ? null : scope,
          path,
          limit: 64000,
        );
      } else {
        final file = (await openFiles()).firstOrNull;
        if (file == null) return;
        if (await file.length() > 64000) throw const FormatException();
        bytes = await file.readAsBytes();
      }
      final text = decodeDocument(bytes, limit: 64000);
      if (valid()) await reviewImport(text);
    } catch (_) {
      if (mounted) notice(context, 'Select a UTF-8 text file up to 64 KB.');
    }
  }

  Future<void> restore() async {
    try {
      if (!widget.api.demo) {
        profile = await widget.loadProfile(widget.api.user);
        await history.load();
      }
    } catch (_) {
      error = 'Cannot load model settings or history. Check secure storage.';
    }
    if (!mounted) return;
    input.text = history.current.draft;
    setState(() => loading = false);
    if (widget.initialAccess case final choice?) grant(choice);
    if (widget.draft case final draft?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) reviewImport(draft, newChat: true);
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.tourStart != null) showTour();
      if (mounted && scroll.hasClients) {
        scroll.jumpTo(scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    if (!loading) {
      endPending();
      history.rememberDraft(input.text);
      for (final chat in history.chats) {
        chat.usage = null;
        chat.results.clear();
        chat.boundary(
          'Earlier messages are for viewing only. Start a new context below.',
        );
      }
    }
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
    busy = false;
    error = null;
    endPending();
    if (!preserve) return;
    for (final chat in history.chats) {
      chat.usage = null;
      chat.results.clear();
      if (chat != history.current && engines.containsKey(chat)) {
        chat.boundary(
          'Model or permissions changed. Earlier messages will not be sent.',
        );
      }
    }
    engines.clear();
    if (lines.isNotEmpty || input.text.isNotEmpty) {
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
        builder: (_) => ModelSettings(
          widget.api,
          widget.spaces,
          profile,
          detail: chatDetail,
        ),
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
    setState(() {
      lines.add((role: role, text: text));
      if (role == 'You' || role == 'Assistant') {
        history.current.draft = input.text;
        history.touch(history.current);
      }
    });
    if (history.enabled && role != 'MCP') saveHistory();
    if (!follow) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
    });
  }

  final composerFocus = FocusNode();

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
    final choice = access, model = profile!, owner = history.current;
    late final ChatEngine chat;
    // Keep tool context local to its chat. A stopped or replaced engine
    // must not become live again when the user returns to that chat.
    bool active() =>
        allowed && history.current == owner && engines[owner] == chat;
    model.onUsage = (usage) {
      if (active()) setState(() => owner.usage = usage);
    };
    Json? preview;
    chat = engines[owner] ??= ChatEngine(
      choice == null
          ? null
          : buildMcpRouter(
              context,
              widget.api,
              choice.workspaces,
              linked: ledger,
              inherited: inherited,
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
              chat.clean(text) == text &&
              !sensitiveSetting.hasMatch(text)) {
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
        model.onUsage = null;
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
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final narrow = MediaQuery.sizeOf(context).width < 500;
    return Scaffold(
      drawer: wide
          ? null
          : Builder(
              builder: (drawerContext) => Drawer(
                child: chatList(close: () => Navigator.pop(drawerContext)),
              ),
            ),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: Navigator.canPop(context) ? const BackButton() : null,
        titleSpacing: 8,
        title: wide
            ? Text(
                history.current.empty ? 'Assistant' : history.current.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              )
            : Builder(
                builder: (c) => MediaQuery.sizeOf(c).width < 385
                    ? IconButton(
                        tooltip: 'Chats',
                        icon: const Icon(Icons.menu),
                        onPressed: () => Scaffold.of(c).openDrawer(),
                      )
                    : TextButton.icon(
                        onPressed: () => Scaffold.of(c).openDrawer(),
                        icon: const Icon(Icons.menu),
                        label: const Text('Chats'),
                      ),
              ),
        actions: [
          if (wide)
            IconButton(
              icon: const Icon(Icons.help_outline),
              tooltip: 'Assistant tour',
              onPressed: loading ? null : showTour,
            ),
          if (!chatDetail.basic && widget.workspaceChat != null)
            IconButton(
              tooltip: 'Workspace chat',
              onPressed: busy || loading ? null : widget.workspaceChat,
              icon: const Icon(Icons.cloud_outlined),
            ),
          if (!wide) newChatButton(),
          if (!widget.api.demo && !narrow && !wide)
            IconButton(
              tooltip: 'Local conversation history',
              onPressed: busy || loading ? null : privacy,
              icon: Icon(
                history.enabled ? Icons.history : Icons.history_toggle_off,
              ),
            ),
          IconButton(
            tooltip: 'Model settings',
            onPressed: busy || loading ? null : settings,
            icon: const Icon(Icons.tune),
          ),
        ],
      ),
      body: Row(
        children: [
          if (wide) ...[
            SizedBox(width: 280, child: chatList()),
            const VerticalDivider(width: 1),
          ],
          Expanded(child: conversation()),
        ],
      ),
    );
  }

  void showTour() => spotlight(
    context,
    widget.book ?? GuideBook(widget.api.user),
    Guide.assistant,
    from: widget.tourStart,
  );
  Future<void> continueTask() async {
    final owner = history.current;
    final before = lines.lastIndexWhere((v) => v.role == 'New context');
    final earlier = lines.take(before < 0 ? lines.length : before).toList();
    final turns = [
      for (final (i, line) in earlier.indexed)
        if (line.role == 'You' && !sensitiveSetting.hasMatch(line.text)) i,
    ];
    int? chosen = turns.lastOrNull;
    if (turns.length > 1) {
      chosen = await showDialog<int>(
        context: context,
        builder: (c) => SimpleDialog(
          title: const Text('Choose previous excerpts'),
          children: [
            for (final i in turns.reversed)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, i),
                child: Text(
                  earlier[i].text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      );
      if (chosen == null || !mounted || busy || history.current != owner) {
        return;
      }
    }
    final turn = chosen == null
        ? const <_Line>[]
        : [
            earlier[chosen],
            ...earlier
                .skip(chosen + 1)
                .takeWhile((v) => v.role != 'You' && v.role != 'New context'),
          ];
    String excerpt(String role) {
      final text =
          turn.where((line) => line.role == role).lastOrNull?.text ?? '';
      if (sensitiveSetting.hasMatch(text)) return '';
      final chars = text.characters;
      return chars.length > 800 ? '${chars.take(800)} … [truncated]' : text;
    }

    final summary = await _input(
      context,
      'Continue a previous task',
      'Previous excerpts',
      lines: 6,
      introduction: const Text(
        'These excerpts stay local until you press Send. Remove anything the current model should not see.',
      ),
      initial:
          'Task: ${excerpt("You")}\nLast response: ${excerpt("Assistant")}\nNext step: ',
      action: 'Insert into draft',
      validate: (v) => sensitiveSetting.hasMatch(v)
          ? 'Remove possible credentials.'
          : v.length + input.text.length + 1 > 16000
          ? 'Shorten your summary.'
          : null,
    );
    if (!mounted || busy || history.current != owner || summary == null) return;
    input.text = [summary, if (input.text.isNotEmpty) input.text].join('\n');
    history.rememberDraft(input.text);
    composerFocus.requestFocus();
    setState(() {});
  }

  Widget scopeButton(ChatProfile v, SharingChoice? p) {
    final review = p == null
        ? 'MCP off'
        : p.waived.isNotEmpty
        ? 'Automatic actions'
        : p.launches || p.runtime || p.stops || p.grants || p.notifications
        ? 'Review required'
        : 'Read only';
    final source = v.builtin
        ? (v.base.scheme == 'gguf' ? 'On device' : 'Apple')
        : v.base.host;
    final count = p == null
        ? ''
        : '${p.workspaces.length} ${p.workspaces.length == 1 ? "workspace" : "workspaces"} · ';
    return InkWell(
      onTap: () => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Next message'),
          scrollable: true,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${v.model} · $source'),
              Text(review, style: strong),
              if (p != null) ...[
                Text(
                  [
                    p.details ? 'Detailed job data' : 'Basic data',
                    if (p.launches) 'Start and clone',
                    if (p.runtime) 'Adjust time',
                    if (p.stops) 'Stop',
                    if (p.grants) 'Applications',
                    if (p.notifications) 'Alert rules',
                  ].join(' · '),
                ),
                if (p.waived.isNotEmpty)
                  Text(
                    'Automatic · ${p.waived.map((k) => AgentJobs.actions[k]).join(", ")}',
                  ),
                if (expires != null) Text('Expires ${expires!.toLocal()}'),
                for (final entry in p.workspaces.entries)
                  Text('${entry.value} · ${entry.key}'),
              ],
              Text(
                engines.containsKey(history.current)
                    ? 'This conversation uses the current model context. Older turns may be summarized.'
                    : 'Earlier messages are excluded. Only your next draft will be sent.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, size: 16),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              '$count$review · $source · ${v.model}',
              style: small,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget conversation() {
    final v = profile, p = allowed ? access : null;
    final boundary = lines.isNotEmpty && !engines.containsKey(history.current);

    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Column(
            children: [
              if (!widget.detail.full)
                _MoreTools(
                  widget.detail,
                  extraTools,
                  () => setState(() => extraTools = !extraTools),
                  'Workspace chat, usage and on-device models',
                  'Tool receipts and custom models',
                ),
              Expanded(
                child: CustomScrollView(
                  key: PageStorageKey(history.current),
                  controller: scroll,
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.all(14),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (loading)
                              const LinearProgressIndicator()
                            else ...[
                              if (v == null &&
                                  widget.book != null &&
                                  !widget.api.demo &&
                                  widget.tourStart == null)
                                GuideTip(widget.book!, Guide.model, () async {
                                  if (await walkThrough(
                                            context,
                                            widget.book!,
                                            Guide.model,
                                          ) !=
                                          null &&
                                      mounted) {
                                    await settings();
                                  }
                                }),
                              if (v != null && p != null)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(v.model, style: strong),
                                  subtitle: Text(
                                    p.workspaces.values.join(', '),
                                  ),
                                  onTap: () =>
                                      setState(() => expanded = !expanded),
                                  trailing: Icon(
                                    expanded
                                        ? Icons.expand_less
                                        : Icons.expand_more,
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
                                    if (v == null && input.text.isNotEmpty)
                                      TextField(
                                        controller: input,
                                        focusNode: composerFocus,
                                        minLines: 2,
                                        maxLines: 5,
                                        decoration: const InputDecoration(
                                          labelText: 'Unsent draft',
                                          helperText: 'Choose a model to send this draft.',
                                          helperMaxLines: 2,
                                          border: OutlineInputBorder(),
                                        ),
                                      ),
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
                                SettingsSection('MCP access · All chats', [
                                  if (p == null) ...[
                                    const Text(
                                      'Use the lightbulb beside your message for examples. Enable MCP for all chats to share workspace data and tool results with the selected model.',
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
                                            ? 'Until Assistant closes'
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
                            ],
                          ],
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      sliver: SliverList.builder(
                        itemCount: lines.length,
                        itemBuilder: (_, i) {
                          final l = lines[i];
                          if (l.role == 'MCP') return toolLine(i, l.text);
                          return Container(
                            key: ValueKey(i),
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
                          );
                        },
                      ),
                    ),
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
                      scopeButton(v, p),
                      if (boundary)
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Earlier messages excluded',
                                style: small,
                              ),
                            ),
                            TextButton(
                              onPressed: busy ? null : continueTask,
                              child: const Text('Edit summary'),
                            ),
                          ],
                        ),
                      if (!chatDetail.basic)
                        if (history.current.usage case final ContextUsage usage)
                          Tooltip(
                            triggerMode: TooltipTriggerMode.tap,
                            message: usage.detail,
                            child: Text(usage.label, style: small),
                          ),
                      Row(
                        children: [
                          PopupMenuButton<bool>(
                            tooltip: 'Insert text file',
                            enabled: !busy,
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: false,
                                child: Text('This device'),
                              ),
                              PopupMenuItem(value: true, child: Text('Drives')),
                            ],
                            onSelected: (drive) => importText(drive: drive),
                            icon: const Icon(Icons.attach_file),
                          ),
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
                                  ? (_, event) => _composerKey(
                                      event,
                                      input,
                                      composerFocus,
                                      busy,
                                      send,
                                    )
                                  : null,
                              child: TextField(
                                controller: input,
                                focusNode: composerFocus,
                                onChanged: (_) {
                                  if (failedPrompt != null) {
                                    setState(() {});
                                  }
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
                                      engines.remove(history.current);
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
    );
  }
}

bool get desktopComposer => const {
  TargetPlatform.macOS,
  TargetPlatform.windows,
  TargetPlatform.linux,
}.contains(defaultTargetPlatform);

KeyEventResult _composerKey(
  KeyEvent event,
  TextEditingController input,
  FocusNode composerFocus,
  bool busy,
  VoidCallback send,
) {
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
      send();
    }
  }
  return KeyEventResult.handled;
}
