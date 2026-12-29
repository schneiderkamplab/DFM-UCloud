part of 'main.dart';

extension _OpenPlayground on _HomeState {
  Future<void> openPlayground(
    AiWallet wallet, {
    String? model,
    String? thread,
    required VoidCallback refresh,
  }) async {
    if (project != wallet.project || api.demo) return;
    Json? session;
    final ok = await reviewed(
      'Open workspace chat',
      '${wallet.provider} · ${wallet.balance}\nMessages are stored in $title. Sending uses this workspace’s AI allocation.',
      () async {
        session = await api.request(
          'jobs/inference/openPlayground',
          project: wallet.project,
          body: {'providerId': wallet.provider},
        );
      },
    );
    if (!ok || !mounted || session == null || project != wallet.project) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _Playground(this, wallet, session!, model, thread),
      ),
    );
    if (mounted) refresh();
  }
}

class _Playground extends StatefulWidget {
  final _HomeState home;
  final AiWallet wallet;
  final Json session;
  final String? model, thread;
  const _Playground(
    this.home,
    this.wallet,
    this.session,
    this.model,
    this.thread,
  );
  @override
  State<_Playground> createState() => _PlaygroundState();
}

class _PlaygroundState extends State<_Playground> {
  final ucx = UcxSession(), input = TextEditingController();
  AppleCall? call;
  WebSocket? socket;
  Timer? timeout;
  bool authorized = false, failed = false, pending = false;
  String? expectedThread, expectedModel;
  final composerFocus = FocusNode();
  Json get data => ucx.model;
  String get current => data['currentThreadId'] ?? '';
  String get model => data['chat.modelId'] ?? '';
  bool get loading => pending || ucx.generating;
  bool get ready =>
      ucx.ready &&
      !failed &&
      (expectedThread == null || current == expectedThread) &&
      (expectedModel == null || expectedModel == model) &&
      !widget.home.api.closed;
  @override
  void initState() {
    super.initState();
    expectedThread = widget.thread ?? "";
    expectedModel = widget.model;
    timeout = Timer(const Duration(seconds: 25), fail);
    connect();
  }

  void fail() {
    if (!mounted || failed) return;
    setState(() => failed = true);
    close();
  }

  void close() {
    timeout?.cancel();
    call?.close();
    socket?.close();
  }

  @override
  void dispose() {
    failed = true;
    close();
    composerFocus.dispose();
    input.dispose();
    super.dispose();
  }

  Future<void> connect() async {
    try {
      final uri = Uri.parse(widget.session['connectTo']);
      final String ticket = widget.session['sessionToken'];
      if (!['https', 'wss'].contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          !uri.path.endsWith('/inference/playground') ||
          ticket.isEmpty) {
        throw const FormatException();
      }
      final url = uri.replace(scheme: 'wss').toString();
      if (appleTransport) {
        call = AppleCall((event, value) {
          if (event == 'data') receive(value);
          if (event == 'end') fail();
        });
        if (await call!.send('playground', {'url': url, 'text': ticket}) !=
            true) {
          fail();
        }
      } else {
        final ws = await WebSocket.connect(url)
            .timeout(const Duration(seconds: 15));
        if (!mounted || failed) {
          await ws.close();
          return;
        }
        socket = ws;
        ws.add(ticket);
        ws.listen(receive, onDone: fail, onError: (_) => fail());
      }
    } catch (_) {
      fail();
    }
  }

  Future<void> transmit(List<int> frame) async {
    if (!mounted || failed || widget.home.api.closed) return;
    try {
      if (call != null) {
        if (await call!.send('playgroundFrame', {
              'frame': base64Encode(frame),
            }) !=
            true) {
          fail();
        }
      } else {
        socket!.add(frame);
      }
    } catch (_) {
      fail();
    }
  }

  void receive(dynamic raw) {
    if (!mounted || failed) return;
    try {
      if (!authorized) {
        if (raw != 'OK') throw const FormatException();
        authorized = true;
        transmit(ucx.hello());
        return;
      }
      final first = !ucx.ready;
      final pong = ucx.receive(raw);
      if (pong != null) {
        transmit(pong);
        return;
      }
      if (first && ucx.ready) {
        if (widget.thread != null) {
          transmit(ucx.click('openThread', widget.thread));
        } else {
          transmit(ucx.click('newThread'));
          if (widget.model != null) {
            transmit(ucx.input('chat.modelId', widget.model!));
          }
        }
      }
      if (ready) {
        timeout?.cancel();
        expectedThread = null;
        expectedModel = null;
      }
      if (ucx.generating || raw[0] == 19) {
        pending = false;
      }
      setState(() {});
    } catch (_) {
      fail();
    }
  }

  Future<void> action(String name) async {
    final id = current;
    if (name == 'Retry response') {
      transmit(ucx.click('regenerateChat', model));
      return;
    }
    if (name == 'New chat') {
      setState(() => expectedThread = '');
      timeout = Timer(const Duration(seconds: 25), fail);
      transmit(ucx.click('newThread'));
      return;
    }
    if (name == 'Settings') {
      final fields = {
        'maxCompletionTokens': 'Output tokens',
        'temperature': 'Temperature',
        'topP': 'Top P',
        'systemPrompt': 'System prompt',
        'presencePenalty': 'Presence penalty',
        'frequencyPenalty': 'Frequency penalty',
      };
      await _details(
        context,
        'Settings',
        {},
        actions: [
          for (final e in fields.entries)
            _entry(
              Icons.tune,
              e.value,
              '${data['chat.${e.key}'] ?? ''}',
              open: () async {
                Navigator.pop(context);
                final key = 'chat.${e.key}';
                final value = await _input(
                  context,
                  'Chat settings',
                  e.value,
                  initial: '${data[key] ?? ''}',
                  lines: e.key == 'systemPrompt' ? 4 : 1,
                );
                if (!mounted || value == null) return;
                final Object? parsed = e.key == 'systemPrompt'
                    ? value
                    : e.key == 'maxCompletionTokens'
                    ? int.tryParse(value)
                    : double.tryParse(value);
                if (parsed == null || parsed is num && !parsed.isFinite) {
                  notice(context, 'Enter a valid number.');
                  return;
                }
                transmit(ucx.input(key, parsed));
              },
            ),
        ],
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
          title ?? 'Delete the current workspace chat?',
          () async {
            await transmit(
              name == 'Rename'
                  ? ucx.click('renameThreadFromMenu', {
                      'id': id,
                      'title': title,
                    })
                  : ucx.click('deleteThread', id),
            );
          },
        ) &&
        mounted &&
        name == 'Delete') {
      Navigator.pop(context);
    }
  }

  void send() {
    if (!ready || loading || input.text.trim().isEmpty) return;
    final prompt = input.text.trim();
    setState(() {
      pending = true;
      input.clear();
    });
    transmit(ucx.click('chatComposer', {'prompt': prompt, 'attachments': []}));
  }

  @override
  Widget build(BuildContext context) {
    final items = expectedThread == null ? ucx.messages : <Json>[];
    final permission = data['chat.internetPermission'];
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.wallet.title),
        actions: [
          if (ready && !loading)
            _actions([
              'New chat',
              'Settings',
              if (items.isNotEmpty && items.last['role'] == 'assistant')
                'Retry response',
              if (current.isNotEmpty) ...['Rename', 'Delete'],
            ], action),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Text(
                _describe(['Workspace chat', widget.wallet.provider, model]),
                style: strong,
              ),
              if (failed)
                const SettingNotice(
                  'Disconnected. Reopen this workspace chat to check the latest response before sending again.',
                )
              else if (!ready || loading)
                const LinearProgressIndicator(),
              Expanded(
                child: ListView.builder(
                  reverse: true,
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final msg = items[items.length - index - 1];
                    final text = msg['content'] ?? '';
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
                            if (part['kind'] == 'tool')
                              Text(
                                _describe([part['toolName'], part['status']]),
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
                  permission['threadId'] == current)
                Wrap(
                  children: [
                    Text("Allow internet access to ${permission['url']}?"),
                    for (final v in [false, true])
                      TextButton(
                        onPressed: () => transmit(
                          ucx.click('internetPermissionResponse', {
                            'threadId': current,
                            'granted': v,
                          }),
                        ),
                        child: Text(v ? 'Allow' : 'Deny'),
                      ),
                  ],
                ),
              Row(
                children: [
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
                  if (loading)
                    IconButton(
                      tooltip: 'Stop response',
                      onPressed: () =>
                          transmit(ucx.click('chatComposerStop', current)),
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
    );
  }
}
