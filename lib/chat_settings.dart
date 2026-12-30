part of 'main.dart';

class ModelSettings extends StatefulWidget {
  final int initialPage;
  final ValueChanged<int>? onPageChanged;
  final ValueChanged<ChatProfile?>? onSaved;
  final ValueChanged<bool>? onBusy;
  final Cloud api;
  final Map<String, String> spaces;
  final ChatProfile? current;
  final InterfaceDetail detail;
  const ModelSettings(
    this.api,
    this.spaces,
    this.current, {
    this.detail = InterfaceDetail.expert,
    this.initialPage = 0,
    this.onPageChanged,
    this.onSaved,
    this.onBusy,
    super.key,
  });
  @override
  State<ModelSettings> createState() => _ModelSettingsState();
}

class _ModelSettingsState extends State<ModelSettings> {
  late int page = widget.initialPage;
  void selectPage(int i) {
    FocusScope.of(context).unfocus();
    setState(() {
      page = i;
      show = false;
    });
    widget.onPageChanged?.call(i);
  }

  Widget get allowancePrompt => OutlinedButton(
    onPressed: () => selectPage(0),
    child: const Text('Choose an allowance in Provider'),
  );
  late final catalog = InferenceCatalog(widget.api);
  final endpoint = TextEditingController(),
      name = TextEditingController(),
      key = TextEditingController();
  late bool ucloud =
      !widget.api.demo && widget.current?.billing != null ||
      !widget.api.demo && widget.current == null;
  late String provider = widget.current?.builtin == true
      ? widget.current!.base.scheme
      : ucloud
      ? 'cloud'
      : 'api';
  bool more = false;
  bool get expert => more || widget.detail.full;
  bool get remote => provider == 'cloud' || provider == 'api';
  ModelFile? selected;
  late int contextSize = widget.current?.contextSize ?? 0;
  List<String> available = [];
  bool libraryBusy = false;
  bool busy = false, show = false;
  String? error;
  List<AiWallet>? wallets;
  AiWallet? chosen;
  List<String> models = [];
  ChatProfile? bound;
  @override
  void initState() {
    super.initState();
    SystemChat.available().then((models) {
      if (mounted) setState(() => available = models);
    });
    bound = widget.current?.builtin == true ? null : widget.current;
    if (bound != null) {
      endpoint.text = bound!.base.toString();
      name.text = bound!.model;
      key.text = bound!.token;
    }
  }

  @override
  void dispose() {
    for (final c in [endpoint, name, key]) {
      c.dispose();
    }
    super.dispose();
  }

  void clear() {
    endpoint.clear();
    resetIdentity();
  }

  void resetIdentity() {
    bound = null;
    name.clear();
    key.clear();
    models = [];
    chosen = null;
    show = false;
    error = null;
  }

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    widget.onBusy?.call(true);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await work();
    } catch (e) {
      error = e is Problem
          ? e.text
          : 'Could not finish setup. Check access and secure storage.';
    } finally {
      if (mounted) {
        widget.onBusy?.call(libraryBusy);
        setState(() => busy = false);
      }
    }
  }

  Future<void> discover() async {
    wallets = await catalog.wallets(widget.spaces);
    if (wallets!.isEmpty) {
      throw Problem(
        'No available UCloud AI allowance found. Check project access or select OpenAI compatible to enter the URL and key.',
      );
    }
  }

  Future<void> choose(AiWallet wallet) async {
    clear();
    final info = await catalog.models(wallet);
    if (!mounted) return;
    chosen = wallet;
    endpoint.text = info.base.toString();
    models = info.models.toSet().toList();
    if (models.isNotEmpty) name.text = models.first;
  }

  ChatProfile profile() {
    final v = ChatProfile(
      endpoint.text,
      name.text.trim(),
      key.text.trim(),
      billing: bound?.billing,
      expires: bound?.expires,
    );
    if (bound != null && v.base != bound!.base) {
      throw Problem('Re-enter the credential for this endpoint.');
    }
    if (ucloud && v.token.isEmpty) {
      throw Problem('Paste an inference token or generate one.');
    }
    return v;
  }

  Future<void> generate() async {
    final w = chosen!;
    final base = modelBase(endpoint.text);
    final model = name.text.trim();
    if (!models.contains(model)) {
      throw Problem('Select a tool-capable UCloud model.');
    }
    if (!await confirm(
      context,
      'Generate inference token?',
      '${widget.api.user} · ${w.title} · ${w.provider}\n$base\n\nCreate a 30-day inference-only token. Requests will use this project’s allowance. Closing settings does not revoke the token.',
    )) {
      return;
    }
    if (!mounted) return;
    final issued = await catalog.issue(w, base, model);
    if (!mounted) return;
    bound = issued;
    key.text = issued.token;
    show = false;
  }

  Future<void> listModels() async {
    final v = ChatProfile(endpoint.text, 'discovery', key.text.trim());
    final result = await v.request();
    if (!mounted) return;
    models = rows(result['data'])
        .map((m) => m['id'])
        .whereType<String>()
        .toSet()
        .toList();
    if (models.isNotEmpty && !models.contains(name.text)) {
      name.text = models.first;
    }
    if (models.isEmpty) {
      throw Problem('No models listed. Enter the model ID manually.');
    }
  }

  ChatProfile destination() => remote
      ? profile()
      : provider == 'gguf'
      ? ChatProfile.builtin(
          'gguf',
          selected!.name,
          digest: selected!.digest,
          contextSize: contextSize,
        )
      : ChatProfile.builtin(provider, systemModels[provider]!);
  Future<void> testConnection() async {
    final v = destination();
    if (!await confirm(
      context,
      provider == 'gguf' ? 'Test model?' : 'Test connection?',
      provider == 'gguf' || provider == 'apple'
          ? 'Ask ${v.model} to reply with “OK” on this device. No conversation or tools are included.'
          : 'Send “Reply with OK” to ${v.source} · ${v.model}? No conversation or tools are included. Provider charges may apply.',
    )) {
      return;
    }
    try {
      final result = await v.request({
        'model': v.model,
        'messages': [
          {'role': 'user', 'content': 'Reply with OK'},
        ],
      });
      final reply = rows(result['choices']).firstOrNull?['message']?['content'];
      if (reply is! String || reply.trim().isEmpty) {
        throw Problem('No text response. Check model compatibility.');
      }
      if (mounted) notice(context, 'Model responded · ${v.source}');
    } finally {
      await v.release();
    }
  }

  void finish(ChatProfile? value) {
    if (widget.onSaved != null) {
      widget.onSaved!(value);
    } else {
      Navigator.pop(context, value ?? false);
    }
  }

  Future<void> save() async {
    final v = destination();
    if (!widget.api.demo) await v.save(widget.api.user);
    if (mounted) finish(v);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && !libraryBusy,
    child: Scaffold(
      appBar: widget.onSaved != null
          ? null
          : AppBar(title: const Text('Model settings')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: AbsorbPointer(
              absorbing: busy,

              child: Column(
                children: [
                  if (widget.onSaved == null)
                    _MoreTools(
                      widget.detail,
                      more,
                      () => setState(() => more = !more),
                      'On-device models',
                      'Custom endpoints, models and context',
                    ),
                  Subtabs(
                    const ['Provider', 'Models', 'Configuration'],
                    page,
                    selectPage,
                  ),
                  Expanded(
                    child: IndexedStack(
                      index: page,
                      sizing: StackFit.expand,
                      children: [
                        ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            SettingsSection(
                              'Choose how to run your assistant',
                              [
                                DropdownButtonFormField<String>(
                                  initialValue: provider,
                                  decoration: const InputDecoration(
                                    labelText: 'Provider',
                                  ),
                                  isExpanded: true,
                                  items: [
                                    if (!widget.api.demo)
                                      const DropdownMenuItem(
                                        value: 'cloud',
                                        child: Text('UCloud AI'),
                                      ),
                                    if (expert || provider == 'api')
                                      const DropdownMenuItem(
                                        value: 'api',
                                        child: Text('OpenAI compatible'),
                                      ),
                                    if (!widget.detail.basic ||
                                        more ||
                                        provider == 'gguf')
                                      const DropdownMenuItem(
                                        value: 'gguf',
                                        child: Text('On device · llama.cpp'),
                                      ),
                                    for (final entry in systemModels.entries)
                                      if (available.contains(entry.key) ||
                                          provider == entry.key ||
                                          entry.key == 'apple' &&
                                              appleTransport)
                                        DropdownMenuItem(
                                          value: entry.key,
                                          child: Text(entry.value),
                                        ),
                                  ],
                                  onChanged: libraryBusy
                                      ? null
                                      : (value) => setState(() {
                                          clear();
                                          provider = value!;
                                          ucloud = value == 'cloud';
                                          selected = null;
                                        }),
                                ),
                                const SizedBox(height: 8),
                                if (provider == 'api')
                                  const Text(
                                    'Local or remote OpenAI-compatible endpoint. Remote processing may be billable.',
                                  ),
                                if (provider == 'gguf' && supportsGguf)
                                  const Text(
                                    'Choose a download or use an installed model. No inference charges.',
                                  ),
                                if (provider == 'gguf' && !supportsGguf)
                                  const SettingNotice(
                                    'Requires a 64-bit device and, on Apple, iOS 16.4 or macOS 14 or newer.',
                                    warning: true,
                                  ),
                                if (systemModels.containsKey(provider) &&
                                    !available.contains(provider))
                                  const SettingNotice(
                                    'Unavailable. Check system support and Apple Intelligence settings.',
                                    warning: true,
                                  ),
                                if (ucloud) ...[
                                  const Text(
                                    'Generated tokens bill the selected project. Pasted keys use their own allowance. MCP chooses job destinations separately.',
                                  ),
                                  OutlinedButton(
                                    onPressed: () => run(discover),
                                    child: const Text('Find AI allowances'),
                                  ),
                                  if (catalog.partial)
                                    const SettingNotice(
                                      'Some workspaces could not be checked.',
                                      warning: true,
                                    ),
                                  if (chosen == null && endpoint.text.isEmpty)
                                    const Text(
                                      'Choose an allowance to load the provider URL and models before entering a key.',
                                    ),
                                  for (final w in wallets ?? <AiWallet>[])
                                    ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: Text(w.title),
                                      subtitle: Text(
                                        '${w.provider} · ${w.balance}',
                                      ),
                                      selected: w == chosen,
                                      trailing: Icon(
                                        w == chosen
                                            ? Icons.check
                                            : Icons.chevron_right,
                                      ),
                                      onTap: () => run(() => choose(w)),
                                    ),
                                ],
                                if (remote &&
                                    (!ucloud || endpoint.text.isNotEmpty)) ...[
                                  const SizedBox(height: 10),
                                  TextField(
                                    controller: endpoint,
                                    readOnly: ucloud,
                                    autocorrect: false,
                                    enableSuggestions: false,
                                    decoration: const InputDecoration(
                                      labelText: 'API base URL',
                                      hintText: 'https://example.org/v1',
                                    ),
                                    onChanged: (_) => setState(resetIdentity),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                        ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            if (ucloud && endpoint.text.isEmpty)
                              allowancePrompt,
                            if (systemModels.containsKey(provider))
                              SettingsSection('System model', [
                                Text(systemModels[provider]!),
                              ]),
                            if (provider == 'gguf' && !supportsGguf)
                              const SettingNotice(
                                'On-device models are unavailable on this device.',
                                warning: true,
                              ),
                            if (provider == 'gguf' && supportsGguf)
                              ModelLibrary(
                                showCustom: expert,
                                selected?.digest ??
                                    (widget.current?.base.scheme == 'gguf'
                                        ? widget.current?.base.path
                                        : null),
                                (file) => setState(() => selected = file),
                                (value) {
                                  widget.onBusy?.call(value || busy);
                                  setState(() => libraryBusy = value);
                                },
                              ),
                            if (remote && (!ucloud || endpoint.text.isNotEmpty))
                              SettingsSection('Model selection', [
                                if (models.isNotEmpty)
                                  DropdownButtonFormField<String>(
                                    key: ValueKey(models),
                                    initialValue: models.contains(name.text)
                                        ? name.text
                                        : null,
                                    isExpanded: true,
                                    items: [
                                      for (final m in models)
                                        DropdownMenuItem(
                                          value: m,
                                          child: Text(
                                            m,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                    ],
                                    onChanged: (v) =>
                                        setState(() => name.text = v!),
                                    decoration: const InputDecoration(
                                      labelText: 'Available models',
                                    ),
                                  ),
                                if (!ucloud || models.isEmpty)
                                  TextField(
                                    controller: name,
                                    decoration: const InputDecoration(
                                      labelText: 'Model ID',
                                    ),
                                    autocorrect: false,
                                  ),
                                if (!ucloud)
                                  OutlinedButton(
                                    onPressed: () => run(listModels),
                                    child: const Text('List models'),
                                  ),
                              ]),
                          ],
                        ),
                        ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            if (ucloud && endpoint.text.isEmpty)
                              allowancePrompt,
                            if ((expert || contextSize != 0) &&
                                provider == 'gguf' &&
                                supportsGguf)
                              SettingsSection('Context window', [
                                DropdownButtonFormField<int>(
                                  initialValue: contextSize,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Tokens',
                                  ),
                                  items: [
                                    for (final size in ContextWindow.choices)
                                      DropdownMenuItem(
                                        value: size,
                                        child: Text(
                                          size == 0
                                              ? 'Automatic (${ContextWindow.automatic(ContextWindow.mobile) ~/ 1024}K)'
                                              : '${size ~/ 1024}K',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: busy || libraryBusy
                                      ? null
                                      : (value) => setState(
                                          () => contextSize = value!,
                                        ),
                                ),
                                Text(
                                  'Larger windows keep more conversation and tool results, but use more memory. The app lowers the limit when needed for this model or device.',
                                  style: small,
                                ),
                              ]),
                            if (remote && (!ucloud || endpoint.text.isNotEmpty))
                              SettingsSection('Authentication', [
                                TextField(
                                  controller: key,
                                  obscureText: !show,
                                  autocorrect: false,
                                  enableSuggestions: false,
                                  onChanged: (_) =>
                                      setState(() => bound = null),
                                  decoration: InputDecoration(
                                    labelText: ucloud
                                        ? 'Paste inference token'
                                        : 'API key if required',
                                    suffixIcon: IconButton(
                                      tooltip: show ? 'Hide key' : 'Show key',
                                      onPressed: () =>
                                          setState(() => show = !show),
                                      icon: Icon(
                                        show
                                            ? Icons.visibility_off
                                            : Icons.visibility,
                                      ),
                                    ),
                                  ),
                                ),
                                if (ucloud &&
                                    chosen != null &&
                                    widget.api.canProvision)
                                  OutlinedButton(
                                    onPressed: () => run(generate),
                                    child: const Text('Generate token'),
                                  ),
                                if (ucloud && !widget.api.canProvision)
                                  const Text(
                                    'Browser sign-in is required to generate a new token.',
                                  ),
                                if (bound?.expires != null)
                                  Text(
                                    '${bound!.billing} · expires ${MaterialLocalizations.of(context).formatShortDate(bound!.expires!.toLocal())}',
                                  ),
                              ]),
                            SettingNotice(
                              provider == 'pcc'
                                  ? 'Messages and permitted MCP results will be sent to Apple Private Cloud Compute.'
                                  : !remote
                                  ? 'Inference runs on this device. MCP actions still use your configured workspace access.'
                                  : widget.api.demo
                                  ? 'Demo · Synthetic MCP data only. Your messages go to the configured endpoint. Settings last until you leave chat.'
                                  : 'Saving replaces the model settings in secure storage and starts a separate model context. Your messages and permitted tool results go to the selected endpoint.',
                            ),
                            if (widget.current != null && !libraryBusy)
                              TextButton(
                                onPressed: () => run(() async {
                                  if (!widget.api.demo) {
                                    await ChatProfile.forget(widget.api.user);
                                  }
                                  if (context.mounted) finish(null);
                                }),
                                child: const Text(
                                  'Forget settings on this device',
                                ),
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
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy) const LinearProgressIndicator(),
              if (error != null) SettingNotice(error!, warning: true),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton(
                    onPressed:
                        busy ||
                            libraryBusy ||
                            provider == 'gguf' && selected == null ||
                            systemModels.containsKey(provider) &&
                                !available.contains(provider)
                        ? null
                        : () => run(testConnection),
                    child: Text(
                      provider == 'gguf' ? 'Test model' : 'Test connection',
                    ),
                  ),
                  FilledButton(
                    onPressed:
                        busy ||
                            libraryBusy ||
                            provider == 'gguf' && selected == null ||
                            systemModels.containsKey(provider) &&
                                !available.contains(provider)
                        ? null
                        : () => run(save),
                    child: const Text('Use model'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _AssistantPreferences extends StatefulWidget {
  final _HomeState home;
  const _AssistantPreferences(this.home);
  @override
  State<_AssistantPreferences> createState() => _AssistantPreferencesState();
}

class _AssistantPreferencesState extends State<_AssistantPreferences> {
  _HomeState get home => widget.home;
  late Future<ChatProfile?> profile = ChatProfile.load(home.api.user);
  @override
  Widget build(BuildContext context) {
    if (home.api.demo) {
      return _settingList([
        const SettingNotice('Demo settings last until the chat closes.'),
        FilledButton(
          onPressed: home.openChat,
          child: const Text('Open Assistant'),
        ),
      ]);
    }
    return FutureBuilder(
      future: profile,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return _settingList([
            const SettingNotice(
              'Cannot read model settings. Check secure storage.',
              warning: true,
            ),
            OutlinedButton(
              onPressed: () => setState(() {
                profile = ChatProfile.load(home.api.user);
              }),
              child: const Text('Retry'),
            ),
          ]);
        }
        return ModelSettings(
          home.api,
          home.accountSpaces,
          snapshot.data,
          detail: home.hubDetail,
          initialPage: home.modelPage,
          onPageChanged: (v) => home.modelPage = v,
          onBusy: (v) => home.panelBusy = v,
          onSaved: (value) {
            home.panelBusy = false;
            setState(() {
              profile = Future.value(value);
            });
            notice(
              context,
              value == null
                  ? 'Model settings removed.'
                  : 'Model settings saved.',
            );
          },
        );
      },
    );
  }
}
