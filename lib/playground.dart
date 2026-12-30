part of 'main.dart';

Future<void> _verifyAllowance(Cloud source, AiWallet wallet) async {
  final catalog = InferenceCatalog(source);
  final wallets = await catalog.wallets({
    wallet.project ?? personalId: wallet.title,
  });
  if (catalog.partial || !wallets.any((w) => w.provider == wallet.provider)) {
    throw Problem(
      'AI allowance changed. Check Allocations and refresh the provider list.',
    );
  }
}

extension _OpenPlayground on _HomeState {
  Future<void> openPlayground(
    AiWallet wallet, {
    String? model,
    String? thread,
    required VoidCallback refresh,
  }) async {
    final source = api, user = api.user;
    bool valid() =>
        mounted &&
        api == source &&
        !source.closed &&
        source.user == user &&
        project == wallet.project;
    if (!valid()) return;
    Json? session;
    final ok = await reviewed(
      'Open workspace chat',
      '${wallet.provider} · ${wallet.balance}\nMessages are stored in $title. Sending uses this workspace’s AI allocation.',
      () async {
        if (!valid()) throw ExpiredSession();
        await _verifyAllowance(source, wallet);
        if (!valid()) throw ExpiredSession();
        session = await source.request(
          'jobs/inference/openPlayground',
          project: wallet.project,
          body: {'providerId': wallet.provider},
        );
      },
      showSuccess: false,
    );
    if (!ok || !mounted || session == null || !valid()) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            _Playground(this, wallet, session!, model, thread, source, user),
      ),
    );
    if (mounted) refresh();
  }
}

class _Playground extends StatefulWidget {
  final _HomeState home;
  final AiWallet wallet;
  final Json session;
  final Cloud account;
  final String username;
  final String? model, thread;
  const _Playground(
    this.home,
    this.wallet,
    this.session,
    this.model,
    this.thread,
    this.account,
    this.username,
  );
  @override
  State<_Playground> createState() => _PlaygroundState();
}

class _PlaygroundState extends State<_Playground> with WidgetsBindingObserver {
  UcxSession ucx = UcxSession();
  late Json session = widget.session;
  final attachments = <Json>[];
  final pendingRemoval = <String>{};
  late final UploadReceipts receipts;
  bool trackingUploads = false;
  Cloud get account => widget.account;
  String get username => widget.username;
  bool get inScope =>
      mounted &&
      widget.home.mounted &&
      widget.home.api == account &&
      !account.closed &&
      account.user == username &&
      widget.wallet.project == widget.home.project;
  String? transfer;
  bool cancelTransfer = false;
  void update(VoidCallback change) {
    if (mounted) setState(change);
  }

  final input = TextEditingController();
  ProviderChannel? channel;
  StreamSubscription<dynamic>? subscription;
  Timer? acknowledge;
  ({String id, String? title, Completer<bool> result})? threadChange;

  Json? threadRecord(String id) =>
      rows(data['threads']).where((v) => v['id'] == id).singleOrNull;

  bool acknowledgeThreadChange() {
    final change = threadChange;
    if (change == null || data['threads'] is! List) return false;
    final deleted = change.title == null;
    final matches = rows(data['threads']).where((v) => v['id'] == change.id);
    if (deleted
        ? current == change.id || matches.isNotEmpty
        : current != change.id ||
              matches.singleOrNull?['title'] != change.title) {
      return false;
    }
    if (!change.result.isCompleted) change.result.complete(true);
    // Deleting the active thread selects a different one on the provider.
    // Never render that replacement while leaving this screen.
    return deleted;
  }

  String? uncertain;
  int previousLength = 0;
  bool stopping = false;
  Timer? stopTimeout;
  List<String> uncertainFiles = const [];
  Timer? timeout;
  bool authorized = false, failed = false, pending = false;
  String? expectedThread, expectedModel;
  String? boundThread, rememberedThread;
  final answered = <String>{};
  final composerFocus = FocusNode();
  Json get data => ucx.model;
  String get current => data['currentThreadId'] ?? '';
  String get model => data['chat.modelId'] ?? '';
  bool get loading =>
      transfer != null ||
      threadChange != null ||
      !failed && (pending || ucx.generating);
  bool get ready =>
      inScope &&
      ucx.ready &&
      !failed &&
      (expectedThread == null || current == expectedThread) &&
      (expectedModel == null || expectedModel == model) &&
      !widget.home.api.closed;
  @override
  void initState() {
    super.initState();
    if (!inScope) {
      failed = true;
      return;
    }
    receipts = _uploadReceipts(account, widget.wallet, provider);
    trackingUploads = true;
    recoverUploads();
    WidgetsBinding.instance.addObserver(this);
    expectedThread = widget.thread ?? "";
    expectedModel = widget.model;
    timeout = Timer(const Duration(seconds: 25), fail);
    input.addListener(refreshDraftState);
    connect();
  }

  bool backgrounded = false;
  int allowanceCheck = 0;
  bool accessChanged = false;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      backgrounded = true;
    } else if (state == AppLifecycleState.resumed && backgrounded) {
      backgrounded = false;
      if (!inScope) {
        if (!failed) fail();
        if (mounted) setState(() {});
      } else if (!failed) {
        unawaited(checkAfterResume());
      }
    }
  }

  // Returning from a picker also resumes the app. Keep the existing stream
  // and draft while refreshing entitlement. Never replay a provider action.
  Future<void> checkAfterResume() async {
    final active = ucx, check = ++allowanceCheck;
    bool available = true;
    try {
      await _verifyAllowance(account, widget.wallet);
    } catch (_) {
      available = false;
    }
    if (!mounted || failed || active != ucx || check != allowanceCheck) return;
    if (!available || !inScope) {
      accessChanged = true;
      fail();
    }
  }

  bool draftPresent = false;
  void refreshDraftState() {
    if (mounted && draftPresent != input.text.isNotEmpty) {
      setState(() => draftPresent = input.text.isNotEmpty);
    }
  }

  void fail() {
    if (!mounted || failed) return;
    setState(() => failed = true);
    close();
  }

  void close() {
    final receipt = threadChange?.result;
    if (receipt != null && !receipt.isCompleted) receipt.complete(false);
    stopTimeout?.cancel();
    stopping = false;
    ucx.disconnect();
    timeout?.cancel();
    acknowledge?.cancel();
    subscription?.cancel();
    channel?.close();
    channel = null;
  }

  @override
  void dispose() {
    if (trackingUploads) receipts.close();
    WidgetsBinding.instance.removeObserver(this);
    failed = true;
    close();
    composerFocus.dispose();
    input.dispose();
    super.dispose();
  }

  Future<void> reconnect() async {
    if (!failed || transfer != null || !inScope) {
      return;
    }
    final id = expectedThread ?? current;
    final choice = expectedModel ?? model;
    Json? fresh;
    if (!await widget.home.reviewed(
          'Reconnect',
          '${widget.wallet.title} · Reload the conversation without resending messages.',
          () async {
            if (!inScope) throw ExpiredSession();
            await _verifyAllowance(account, widget.wallet);
            if (!inScope) {
              throw ExpiredSession();
            }
            fresh = await widget.home.api.request(
              'jobs/inference/openPlayground',
              project: widget.wallet.project,
              body: {'providerId': widget.wallet.provider},
            );
          },
          showSuccess: false,
        ) ||
        !mounted ||
        fresh == null ||
        !inScope) {
      return;
    }
    final destination = Uri.tryParse(
      fresh!['connectTo'] is String ? fresh!['connectTo'] : '',
    );
    if (destination == null ||
        !const {'https', 'wss'}.contains(destination.scheme) ||
        destination.authority != provider.authority) {
      notice(
        context,
        'The provider address changed. Save your draft and reopen the conversation from Workspace chat.',
      );
      return;
    }
    if (attachments.any((a) => a['attachmentId'] != '')) {
      pendingRemoval.addAll(
        attachments
            .map((a) => a['attachmentId'])
            .whereType<String>()
            .where((s) => s.isNotEmpty),
      );
      attachments.removeWhere((a) => a['attachmentId'] != '');
      notice(
        context,
        'Reattach uploaded files after reconnecting. The provider may still hold the previous uploads.',
      );
    }
    setState(() {
      session = fresh!;
      ucx = UcxSession();
      boundThread = null;
      expectedThread = id;
      expectedModel = id.isEmpty && choice.isNotEmpty ? choice : null;
      accessChanged = false;
      authorized = failed = pending = false;
    });
    timeout = Timer(const Duration(seconds: 25), fail);
    connect();
  }

  Future<void> connect() async {
    final active = ucx;
    try {
      final opened = await widget.home.api.providerChannel(session);
      if (!inScope || failed || active != ucx) {
        opened.close();
        return;
      }
      channel = opened;
      subscription = opened.events.listen(
        (raw) {
          if (active == ucx) receive(raw);
        },
        onDone: () {
          if (active == ucx) fail();
        },
        onError: (_) {
          if (active == ucx) fail();
        },
      );
    } catch (_) {
      if (active == ucx) fail();
    }
  }

  Future<void> transmit(List<int> frame) async {
    final active = ucx;
    if (!inScope || failed) {
      fail();
      return;
    }
    try {
      await channel!.send(frame);
    } catch (_) {
      if (active == ucx) fail();
    }
  }

  void markPending([String? prompt]) {
    pending = true;
    if (prompt != null) {
      final history = data['chat.messages'];
      previousLength = history is List ? history.length : 0;
      uncertain = prompt;
    }
    acknowledge?.cancel();
    acknowledge = Timer(const Duration(seconds: 30), () {
      if (pending) fail();
    });
  }

  void stopResponse() {
    if (!ready || !ucx.generating || stopping || current.isEmpty) return;
    setState(() => stopping = true);
    stopTimeout = Timer(const Duration(seconds: 30), fail);
    transmit(ucx.click('chatComposerStop', current));
  }

  void receive(dynamic raw) {
    if (!mounted || failed) return;
    if (!inScope) {
      fail();
      return;
    }
    try {
      if (!authorized) {
        if (raw != 'OK') throw const FormatException();
        authorized = true;
        transmit(ucx.hello());
        return;
      }
      final first = !ucx.ready;
      final snapshot = Map<String, dynamic>.of(data);
      final previous = snapshot['chat.messages'];
      final pong = ucx.receive(raw);
      if (pong != null) {
        transmit(pong);
        return;
      }
      if (first && ucx.ready) {
        if ((expectedThread ?? '').isNotEmpty) {
          transmit(ucx.click('openThread', expectedThread));
        } else {
          transmit(ucx.click('newThread'));
          if (expectedModel != null) {
            transmit(ucx.input('chat.modelId', expectedModel!));
          }
        }
      }
      if (acknowledgeThreadChange()) {
        data
          ..clear()
          ..addAll(snapshot);
        return;
      }
      final accepted =
          pending &&
          uncertain != null &&
          ucx.acceptedPrompt(uncertain!, previousLength);
      if (expectedThread == null &&
          boundThread != null &&
          boundThread != current &&
          !(boundThread!.isEmpty && accepted)) {
        // Leave the last good snapshot available offline. In particular do
        // not save this draft under the unexpected thread on disconnect.
        data
          ..clear()
          ..addAll(snapshot);
        fail();
        return;
      }
      if (!ucx.generating && stopping) {
        stopTimeout?.cancel();
        stopping = false;
      }
      if (ready) {
        boundThread = current;
        if (current.isNotEmpty) {
          if (rememberedThread != current) {
            rememberedThread = current;
            rememberConversation(widget.home.api, widget.wallet, current);
          }
        }
        timeout?.cancel();
        expectedThread = null;
        expectedModel = null;
      }
      if (ready &&
          pending &&
          (accepted ||
              uncertain == null &&
                  (ucx.generating ||
                      !const DeepCollectionEquality().equals(
                        previous,
                        data['chat.messages'],
                      )))) {
        acknowledge?.cancel();
        uncertain = null;
        uncertainFiles = const [];
        pending = false;
      }
      setState(() {});
    } catch (_) {
      fail();
    }
  }

  final deniedThreads = <String>{};

  Future<void> internetDecision(bool grant, {Json? request}) async {
    final thread = current, connection = ucx;
    if (!ready || thread.isEmpty) return;
    if (request != null) {
      if (!identical(request, data['chat.internetPermission']) ||
          request['threadId'] != thread ||
          request['active'] != true) {
        return;
      }
      if (grant &&
          (!canApproveInternet(request, DateTime.now()) ||
              deniedThreads.contains(thread))) {
        return;
      }
      if ((request['id'] != null || request['requestId'] != null) &&
          !answered.add(permissionKey(request))) {
        return;
      }
    } else {
      if (grant ||
          loading ||
          !await confirm(
            context,
            'Block provider internet access?',
            '${widget.wallet.provider} · This conversation only. The provider remembers this choice. Start a new conversation to ask again. Existing requests may already have run.',
          )) {
        return;
      }
      if (!mounted ||
          !ready ||
          loading ||
          current != thread ||
          connection != ucx) {
        return;
      }
    }
    setState(() {
      if (!grant) deniedThreads.add(thread);
      data.remove('chat.internetPermission');
    });
    await transmit(
      ucx.click('internetPermissionResponse', {
        'threadId': thread,
        'granted': grant,
      }),
    );
    if (!mounted || connection != ucx || thread != current) return;
    if (failed) {
      notice(
        context,
        'Decision not confirmed. Reconnect and check this conversation.',
      );
    } else if (request == null) {
      notice(context, 'Block requested for this conversation.');
    }
  }

  Widget internetRequest(Json request) {
    final replay = answered.contains(permissionKey(request));
    final valid = canApproveInternet(request, DateTime.now());
    final blocked = deniedThreads.contains(current);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: math.max(76.0, MediaQuery.sizeOf(context).height * .23),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${widget.wallet.provider} · Internet access', style: strong),
            Text(
              replay
                  ? 'Already answered. Waiting for the provider.'
                  : blocked
                  ? 'You blocked access for this conversation.'
                  : !valid
                  ? 'Expired or invalid request.'
                  : 'Allow internet access for this conversation, including future requests. MCP permissions stay unchanged.',
            ),
            if (valid)
              Text(
                'Requested site · ${Uri.parse(request["url"]).host}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            if (!replay)
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () => internetDecision(false, request: request),
                    child: const Text('Deny'),
                  ),
                  if (valid && !blocked)
                    FilledButton.tonal(
                      onPressed: () => internetDecision(true, request: request),
                      child: const Text('Allow'),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Future<void> action(String name) async {
    if (!ready || loading) return;
    if (name == 'Block internet access') return internetDecision(false);
    if (name == 'Save text locally' || name == 'Saved prompt') {
      await localDraft(save: name == 'Save text locally');
      return;
    }
    final id = current;
    if (name == 'Image prompt' || name == 'Transcribe audio') {
      final command = name == 'Image prompt' ? '/image' : '/transcribe';
      input.text =
          '$command ${input.text.replaceFirst(RegExp(r'^/(image|transcribe)\s*'), "")}';
      composerFocus.requestFocus();
      return;
    }
    if (name == 'Usage' || name == 'Choose model') {
      await inspect(name);
      return;
    }
    if (name == 'Retry response') {
      if (uncertain != null ||
          ucx.messages.lastOrNull?['role'] != 'assistant') {
        return;
      }
      setState(() => markPending());
      transmit(ucx.click('regenerateChat', model));
      return;
    }
    if (name == 'New chat') {
      if (input.text.isNotEmpty ||
          attachments.isNotEmpty ||
          uncertain != null) {
        return;
      }
      setState(() {
        expectedThread = '';
        boundThread = null;
      });
      timeout = Timer(const Duration(seconds: 25), fail);
      transmit(ucx.click('newThread'));
      return;
    }
    if (name == 'Client setup') {
      final choice = model, connection = ucx;
      try {
        final result = await widget.home.api.request(
          'jobs/inference/retrieveModels',
          project: widget.wallet.project,
          query: {'providerId': widget.wallet.provider},
        );
        if (!mounted || !ready || connection != ucx || choice != model) return;
        if (result['providerId'] != widget.wallet.provider ||
            !rows(result['models']).any((item) => item['name'] == choice)) {
          throw const FormatException();
        }
        await _details(context, 'Client setup', {
          'Provider': widget.wallet.provider,
          'Workspace': widget.wallet.title,
          'Privacy': 'Examples use sample text and omit your system prompt, conversation and credentials.',
          ...inferenceExamples(
            modelBase(result['server']),
            choice,
            settings: data,
          ),
        });
      } catch (_) {
        if (mounted) notice(context, 'Could not verify the model endpoint.');
      }
      return;
    }
    if (name == 'Settings') {
      final connection = ucx, initialModel = model;
      final snapshot = Map<String, dynamic>.of(data);
      bool valid(String key) {
        if (!mounted) return false;
        if (!ready ||
            loading ||
            connection != ucx ||
            id != current ||
            model != initialModel ||
            snapshot[key] != data[key]) {
          notice(
            context,
            'Chat or settings changed. Reopen Settings and review again.',
          );
          return false;
        }
        return true;
      }

      Widget toggle(String field, String label) {
        final key = 'chat.$field';
        return SwitchListTile(
          title: Text(label),
          value: snapshot[key] == true,
          onChanged: (value) {
            Navigator.pop(context);
            if (valid(key)) transmit(ucx.input(key, value));
          },
        );
      }

      Widget setting(String field, String label) => _entry(
        Icons.tune,
        label,
        '${data['chat.$field'] ?? ''}',
        open: () async {
          Navigator.pop(context);
          final key = 'chat.$field';
          String? validate(String v) {
            final parsed = providerSetting(field, v);
            if (parsed == null || parsed is num && !parsed.isFinite) {
              return 'Enter a valid number.';
            }
            final room = availableOutput(data, selectedModel?['contextWindow']);
            if (field == 'maxCompletionTokens' &&
                parsed is int &&
                room != null &&
                parsed > room) {
              return 'The current context has room for at most $room more tokens.';
            }
            return null;
          }

          final value = await _input(
            context,
            'Chat settings',
            label,
            initial: '${data[key] ?? ''}',
            lines: field == 'systemPrompt' ? 4 : 1,
            allowEmpty: field == 'systemPrompt',
            validate: validate,
          );
          if (!mounted || value == null || !valid(key)) return;
          final error = validate(value);
          if (error != null) {
            notice(context, error);
            return;
          }
          final parsed = providerSetting(field, value);
          if (parsed != null) transmit(ucx.input(key, parsed));
        },
      );

      final efforts = rows(
        selectedModel?['reasoningEfforts'],
      ).where((e) => e['value'] is String && (e['value'] as String).isNotEmpty);
      await _details(
        context,
        'Settings',
        {'Model': model},
        actions: [
          toggle('streaming', 'Stream replies'),
          setting('maxCompletionTokens', 'Output tokens'),
          if (widget.home.workspaceDetail.full) ...[
            setting('temperature', 'Temperature (0–2)'),
            setting('topP', 'Top P'),
          ],
          setting('systemPrompt', 'System prompt'),
          if (efforts.isNotEmpty)
            ExpansionTile(
              title: const Text('Reasoning'),
              subtitle: Text(
                '${snapshot['chat.reasoningEffort'] ?? 'Provider default'}',
              ),
              children: [
                for (final e in efforts)
                  ListTile(
                    selected: e['value'] == snapshot['chat.reasoningEffort'],
                    title: Text(
                      '${e['name'] == null || e['name'] == '' ? e['value'] : e['name']}',
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      if (!valid('chat.reasoningEffort')) return;
                      if (!rows(selectedModel?['reasoningEfforts']).any(
                        (item) =>
                            item['value'] == e['value'] &&
                            item['name'] == e['name'],
                      )) {
                        notice(
                          context,
                          'Reasoning options changed. Reopen Settings.',
                        );
                        return;
                      }
                      transmit(ucx.input('chat.reasoningEffort', e['value']));
                    },
                  ),
              ],
            ),
          ExpansionTile(
            title: const Text('Advanced settings'),

            children: [
              if (!widget.home.workspaceDetail.full) ...[
                setting('temperature', 'Temperature (0–2)'),
                setting('topP', 'Top P'),
              ],
              setting('presencePenalty', 'Presence penalty (−2 to 2)'),
              setting('frequencyPenalty', 'Frequency penalty (−2 to 2)'),
              toggle('logprobs', 'Log probabilities'),
              setting('topLogprobs', 'Top log probabilities (0–20)'),
            ],
          ),
        ],
      );
      return;
    }
    if (!{'Rename', 'Delete'}.contains(name) || !ready || loading) return;
    final connection = ucx;
    final original = threadRecord(id);
    if (original == null) {
      notice(
        context,
        'Refresh the conversation list before editing this chat.',
      );
      return;
    }
    final title = name == 'Rename'
        ? await _input(context, 'Rename chat', 'Title')
        : null;
    if (!mounted ||
        id.isEmpty ||
        id != current ||
        name == 'Rename' && title == null) {
      return;
    }
    if (await widget.home.reviewed(
          name,
          '${original['title'] ?? id}\n${title == null ? 'Delete this workspace chat?' : 'New title · $title'}',
          () async {
            if (!mounted ||
                connection != ucx ||
                !ready ||
                loading ||
                id != current ||
                !const DeepCollectionEquality().equals(
                  original,
                  threadRecord(id),
                ) ||
                name == 'Delete' &&
                    (uncertain != null ||
                        input.text.isNotEmpty ||
                        attachments.isNotEmpty)) {
              throw Problem('Conversation changed. Review it again.');
            }
            if (title != null && original['title'] == title.trim()) return;
            final result = Completer<bool>();
            setState(
              () =>
                  threadChange = (id: id, title: title?.trim(), result: result),
            );
            try {
              await transmit(
                name == 'Rename'
                    ? ucx.click('renameThreadFromMenu', {
                        'id': id,
                        'title': title,
                      })
                    : ucx.click('deleteThread', id),
              );
              if (!await result.future.timeout(
                    const Duration(seconds: 15),
                    onTimeout: () => false,
                  ) ||
                  failed ||
                  connection != ucx ||
                  !inScope) {
                fail();
                throw Problem(
                  'Delivery unknown. Reload the conversation list.',
                );
              }
            } finally {
              update(() => threadChange = null);
            }
          },
          showSuccess: false,
        ) &&
        mounted &&
        name == 'Delete') {
      Navigator.pop(context);
    }
  }

  Future<void> send() async {
    if (!ready || loading || input.text.trim().isEmpty) return;
    if (uncertain != null) {
      notice(context, 'Review or dismiss the previous prompt first.');
      return;
    }
    if (data['models'] != null && selectedModel == null) {
      notice(
        context,
        'This model is unavailable. Choose a model before sending.',
      );
      return;
    }
    final prompt = input.text.trim();
    final problem = commandInputError(
      prompt,
      attachments.map((a) => a['kind'] as String).toList(),
      data,
      capabilities,
    );
    if (problem != null) {
      notice(context, problem);
      return;
    }
    final files = attachments.toList();
    if (files.isNotEmpty && !await prepareAttachments(files, prompt)) return;
    if (!ready || loading || input.text.trim() != prompt) return;
    attachments.clear();
    setState(() {
      uncertainFiles = [for (final f in files) f['fileName']];
      markPending(prompt);
      input.clear();
    });
    transmit(
      ucx.click('chatComposer', {'prompt': prompt, 'attachments': files}),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!inScope) {
      return Scaffold(
        appBar: AppBar(title: const Text('Workspace chat')),
        body: const Center(
          child: Text(
            'Account or workspace changed. Reopen chat in the intended workspace.',
          ),
        ),
      );
    }
    final items = expectedThread == null ? ucx.messages : <Json>[];
    final window = selectedModel?['contextWindow'];
    final tokens = ['input', 'cachedInput', 'output'].fold<num>(
      0,
      (n, key) => n + (data['chat.usage.lastQuery.$key'] as num? ?? 0),
    );
    final permission = data['chat.internetPermission'];
    return _DropFiles(
      label: ready && !loading ? 'Attach to ${widget.wallet.title}' : null,
      receive: addFiles,
      child: PopScope(
        canPop:
            transfer == null &&
            input.text.isEmpty &&
            attachments.isEmpty &&
            pendingRemoval.isEmpty &&
            uncertain == null,
        onPopInvokedWithResult: (done, _) async {
          if (done || !mounted) return;
          if (transfer != null) {
            cancelTransfer = true;
            notice(
              context,
              'Cancelling transfer. Wait for it to finish before leaving.',
            );
            return;
          }
          if (!await confirm(
                context,
                'Discard draft?',
                uncertain != null
                    ? 'Delivery is unconfirmed. Leaving discards your recovery copy.'
                    : pendingRemoval.isNotEmpty
                    ? 'Some uploads may still exist on the provider. You can review saved cleanup references when you return to this provider.'
                    : !ready && attachments.isNotEmpty
                    ? 'The provider is disconnected. Review unfinished uploads when you return.'
                    : 'Unsent text and attachments will be discarded.',
              ) ||
              !mounted) {
            return;
          }
          final files = attachments.toList();
          setState(() {
            transfer = 'Discarding draft…';
            attachments.clear();
          });
          for (final f in files) {
            await cleanUp(f['attachmentId']);
          }
          if (context.mounted) {
            if (files.isNotEmpty && pendingRemoval.isNotEmpty) {
              setState(() => transfer = null);
              return;
            }
            Navigator.pop(context);
          }
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(widget.wallet.title),
            actions: [
              if (failed && input.text.trim().isNotEmpty && transfer == null)
                IconButton(
                  tooltip: 'Save text locally',
                  icon: const Icon(Icons.save_outlined),
                  onPressed: () => localDraft(save: true),
                ),
              if (ready && !loading)
                _actions([
                  if (draftPresent) 'Save text locally',
                  'Saved prompt',
                  if (uncertain == null &&
                      attachments.isEmpty &&
                      input.text.isEmpty)
                    'New chat',
                  'Usage',
                  if ((data['imageGenerationModel'] ?? '') != '' ||
                      (data['imageEditModel'] ?? '') != '')
                    'Image prompt',
                  if ((data['transcriptionModel'] ?? '') != '')
                    'Transcribe audio',
                  if (attachments.isEmpty) 'Choose model',
                  'Settings',
                  if (current.isNotEmpty) 'Block internet access',
                  if (model.isNotEmpty) 'Client setup',
                  if (uncertain == null &&
                      items.isNotEmpty &&
                      items.last['role'] == 'assistant')
                    'Retry response',
                  if (current.isNotEmpty && threadRecord(current) != null) ...[
                    'Rename',
                    if (uncertain == null &&
                        attachments.isEmpty &&
                        input.text.isEmpty)
                      'Delete',
                  ],
                ], action),
            ],
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  Text(
                    _describe([
                      'Workspace chat',
                      widget.wallet.provider,
                      model,
                    ]),
                    style: strong,
                  ),
                  if (threadChange != null)
                    const Text(
                      'Waiting for the provider to confirm the change…',
                    ),
                  if (ready && window is num && window > 0 && tokens > 0)
                    TextButton(
                      onPressed: () => inspect('Usage'),
                      child: Text(
                        'Last query · $tokens / $window tokens · ${(tokens * 100 / window).round()}%',
                      ),
                    ),
                  if (uncertain != null && !pending)
                    Row(
                      children: [
                        Expanded(
                          child: TextButton(
                            onPressed: () async {
                              final recovered = await _input(
                                context,
                                'Check delivery first',
                                uncertainFiles.isEmpty
                                    ? 'Review the text before sending again.'
                                    : 'Reattach if needed · ${uncertainFiles.join(", ")}',
                                initial: uncertain!,
                                lines: 4,
                                action: 'Restore text',
                              );
                              if (mounted && recovered != null) {
                                setState(() {
                                  input.text = [
                                    input.text,
                                    recovered,
                                  ].where((s) => s.isNotEmpty).join('\n');
                                  uncertain = null;
                                  uncertainFiles = const [];
                                });
                              }
                            },
                            child: const Text(
                              'Delivery unknown · Review previous prompt',
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Dismiss recovery copy',
                          icon: const Icon(Icons.close),
                          onPressed: () async {
                            final recovery = uncertain;
                            if (await confirm(
                                  context,
                                  'Discard recovery copy?',
                                  'Check the conversation first. This cannot cancel a sent message.',
                                ) &&
                                mounted &&
                                uncertain == recovery) {
                              setState(() {
                                uncertain = null;
                                uncertainFiles = const [];
                              });
                            }
                          },
                        ),
                      ],
                    ),
                  if (failed && accessChanged)
                    const Text(
                      'Could not verify AI allowance. Check Allocations or retry the connection.',
                    ),
                  if (failed)
                    OutlinedButton.icon(
                      onPressed: reconnect,
                      icon: const Icon(Icons.refresh),
                      label: const Text(
                        'Disconnected · Reload without resending',
                      ),
                    )
                  else if (!ready || loading)
                    const LinearProgressIndicator(),
                  Expanded(
                    child: ListView.builder(
                      reverse: true,
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final msg = items[items.length - index - 1];
                        final String text = (msg['content'] ?? '') != ''
                            ? msg['content']
                            : rows(msg['parts'])
                                  .where((p) => p['kind'] == 'text')
                                  .map((p) => p['text'] ?? '')
                                  .join('\n');
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                msg['role'] == 'user'
                                    ? 'You'
                                    : msg['modelName'] ?? 'Model',
                                style: small,
                              ),
                              if (msg['role'] == 'user')
                                SelectableText(text)
                              else
                                AssistantReply(text),
                              for (final part in rows(msg['parts']))
                                if (part['kind'] != 'text' ||
                                    (part['fileName'] ?? '') != '')
                                  partCard(part),
                              if (text.isNotEmpty && ready && !loading)
                                TextButton.icon(
                                  icon: const Icon(Icons.forward),
                                  label: const Text('Draft in Assistant'),
                                  onPressed: () =>
                                      widget.home.openChat(draft: text),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  if (ready &&
                      permission is Json &&
                      permission['active'] == true &&
                      current.isNotEmpty &&
                      permission['threadId'] == current)
                    internetRequest(permission),
                  if (transfer != null)
                    Row(
                      children: [
                        Expanded(child: Text(transfer!)),
                        TextButton(
                          onPressed: () =>
                              setState(() => cancelTransfer = true),
                          child: const Text('Cancel'),
                        ),
                      ],
                    ),
                  if (pendingRemoval.isNotEmpty)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.delete_outline),
                      label: Text(
                        'Review unfinished uploads (${pendingRemoval.length})',
                      ),
                      onPressed: ready && !loading ? reviewRemoval : null,
                    ),
                  if (attachments.isNotEmpty)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final f in attachments)
                            InputChip(
                              label: Text(f['fileName']),
                              onPressed: f['text'] == ''
                                  ? null
                                  : () => _details(context, f['fileName'], {
                                      'Preview': f['text'],
                                    }),
                              onDeleted: !ready || loading
                                  ? null
                                  : () {
                                      setState(() => attachments.remove(f));
                                      cleanUp(f['attachmentId']);
                                    },
                            ),
                        ],
                      ),
                    ),
                  Row(
                    children: [
                      PopupMenuButton<String>(
                        tooltip: 'Attach file',
                        enabled: ready && !loading && attachments.length < 8,
                        icon: const Icon(Icons.attach_file),
                        itemBuilder: (_) => [
                          for (final label in [
                            'This device',
                            'Drives',
                            'Paste image',
                            if (Platform.isIOS || Platform.isAndroid) ...[
                              'Take photo',
                              'Photo library',
                            ],
                          ])
                            PopupMenuItem(value: label, child: Text(label)),
                        ],
                        onSelected: selectAttachment,
                      ),
                      Expanded(
                        child: Focus(
                          onKeyEvent: desktopComposer
                              ? (_, event) => _composerKey(
                                  event,
                                  input,
                                  composerFocus,
                                  loading,
                                  send,
                                )
                              : null,
                          child: TextField(
                            focusNode: composerFocus,
                            controller: input,
                            minLines: 1,
                            maxLines: 5,
                            enabled: ready,
                            decoration: const InputDecoration(
                              hintText: 'Message workspace model',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ),
                      if (loading && transfer == null)
                        IconButton(
                          tooltip: 'Stop response',
                          onPressed:
                              ready &&
                                  ucx.generating &&
                                  !stopping &&
                                  current.isNotEmpty
                              ? stopResponse
                              : null,
                          icon: const Icon(Icons.stop),
                        )
                      else
                        IconButton(
                          tooltip: 'Send',
                          onPressed: ready ? send : null,
                          icon: const Icon(Icons.send),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
