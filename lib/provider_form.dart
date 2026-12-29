part of 'main.dart';

class ProviderForm extends StatefulWidget {
  final Cloud api;
  final String? scope;
  final String workspace, name, version;
  final List<Json> products;
  final Json? stack;
  final Future<void> Function(Json)? changeAccess;
  const ProviderForm({
    super.key,
    required this.api,
    required this.scope,
    required this.workspace,
    required this.name,
    required this.version,
    required this.products,
    this.stack,
    this.changeAccess,
  });
  @override
  State<ProviderForm> createState() => _ProviderFormState();
}

class _ProviderFormState extends State<ProviderForm> {
  static const inputs = {
    'input_text',
    'textarea',
    'input_number',
    'input_slider',
    'checkbox',
    'toggle',
    'select',
    'radio_group',
    'enum_selector',
    'machine_type_selector',
    'service_provider_selector',
    'code_editor',
  };
  static const supported = {
    ...inputs,
    'table',
    'resource_table',
    'stack_machines',
    'sidebar_layout',
    'field_group',
    'list',
    'tutorial_wizard',
    'tutorial_wizard_action',
    'job_logs',
    'container_logs',
    'stack_permissions',
    'table_filter',
    'table_count',
    'dialog',
    'tabs',
    'router',
    'query_param',
    'browser_layout',
    'settings_action',
    'provider_title',
    'nav_tree',
    'copy_button',
    'input_secret',
    'external_link_button',
    'link_button',
    'cost_estimate',
    'link',
    'field_row',
    'keyboard_navigation',
    'flex',
    'box',
    'toolbar',
    'surface',
    'form',
    'accordion',
    'button',
    'heading',
    'text',
    'markdown',
    'code',
    'warning',
    'divider',
    'spinner',
    'icon',
  };
  final routeHistory = <String>[];
  String route = '';
  UcxNode? get router =>
      session.root?.tree.where((n) => n.kind == 'router').singleOrNull;
  bool navigateForm(String next, String source, {bool back = false}) {
    final target = router;
    if (!active ||
        target == null ||
        target.path.isEmpty ||
        disabled(target) ||
        reviewing ||
        awaiting ||
        next.length > 4096) {
      return false;
    }
    if (back) {
      routeHistory.removeLast();
    } else if (next != route) {
      if (routeHistory.length >= 50) routeHistory.removeAt(0);
      routeHistory.add(route);
    }
    route = next;
    session.model[target.path] = next;
    session.revision++;
    send(session.input(target.path, next, node: source));
    setState(() {});
    return true;
  }

  final listPages = Expando<int>();
  void changeListPage(List items, int page) =>
      setState(() => listPages[items] = page);
  final tabChoices = <String, int>{};
  final filters = <String, String>{};
  void filterTable(String key, String value) =>
      setState(() => filters[key] = value);
  final form = GlobalKey<FormState>();
  final controllers = <String, TextEditingController>{};
  final support = <MachineKey, Json>{};
  late Json? currentStack = widget.stack;
  UcxSession session = UcxSession(forms: true);
  ProviderChannel? channel;
  StreamSubscription<dynamic>? subscription;
  Timer? timeout;
  String? error, status, provider;
  bool reviewing = false, authenticated = false, awaiting = false;
  int generation = 0;
  final edits = <String, _FormEdit>{}, pendingEdits = <String, _FormEdit>{};
  late final (Cloud, String, String?, String, String, Object?) owner;
  (Cloud, String, String?, String, String, Object?) get identity => (
    widget.api,
    widget.api.user,
    widget.scope,
    widget.name,
    widget.version,
    widget.stack?['id'],
  );
  bool get active => mounted && !widget.api.closed && owner == identity;
  void reviewEdit(bool value) => setState(() => reviewing = value);
  void discardEdits() => setState(pendingEdits.clear);
  @override
  void initState() {
    super.initState();
    owner = identity;
    connect();
  }

  void close() {
    generation++;
    timeout?.cancel();
    subscription?.cancel();
    channel?.close();
    channel = null;
    session.disconnect();
  }

  @override
  void dispose() {
    close();
    for (final c in controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void fail() {
    if (!mounted) return;
    if (active && !awaiting) {
      pendingEdits.addAll(edits);
    } else {
      pendingEdits.clear();
    }
    edits.clear();
    close();
    setState(() {
      error = awaiting
          ? 'Delivery unknown. Check Jobs and Stacks before starting over.'
          : 'Form unavailable or disconnected. No actions will be replayed.';
    });
  }

  Future<void> reconnect() async {
    if (!active || error == null) return;
    if (awaiting &&
        !await confirm(
          context,
          'Reconnect to a fresh form?',
          'The previous action may already have succeeded. Check Jobs and Stacks before submitting anything again. No actions will be repeated.',
        )) {
      return;
    }
    if (!active || error == null) return;
    connect(target: provider);
    setState(() {});
  }

  Future<void> connect({String? target, Json? handoff}) async {
    if (!active) return;
    close();
    if (handoff != null) pendingEdits.clear();
    edits.clear();
    support.clear();
    checkingSupport = false;
    reviewing = false;
    final current = generation;
    route = '';
    routeHistory.clear();
    tabChoices.clear();
    filters.clear();
    session = UcxSession(forms: true);
    authenticated = false;
    awaiting = false;
    provider = target;
    status = null;
    error = null;
    timeout = Timer(const Duration(seconds: 45), fail);
    try {
      final job = stackController(currentStack, widget.scope);
      if (currentStack != null && job == null) throw const FormatException();
      final opened = job != null
          ? await widget.api.stackChannel(
              widget.scope,
              session.hello({'jobId': job}),
            )
          : await widget.api.applicationChannel(
              widget.scope,
              session.hello({
                'name': widget.name,
                'version': widget.version,
                'provider': ?target,
                'handoff': ?handoff,
              }),
            );
      if (!active || current != generation) {
        opened.close();
        return;
      }
      channel = opened;
      subscription = opened.events.listen(
        (raw) {
          if (!active || current != generation) return;
          try {
            if (!authenticated) {
              if (raw != 'OK') throw const FormatException();
              authenticated = true;
              return;
            }
            final response = session.receive(raw as List<int>);
            if (response != null) send(response);
            final call = session.incoming;
            if (call != null) {
              dispatch(call);
              return;
            }
            if (!session.ready) return;
            if (raw.first == 21 || raw.first == 22) {
              setState(() {});
              return;
            }
            if (raw.first == 18 || raw.first == 19) {
              timeout?.cancel();
              awaiting = false;
              checkEdits();
              for (final entry in controllers.entries) {
                final value = bound(entry.key, null)?.toString() ?? '';
                if (entry.value.text != value) entry.value.text = value;
              }
              if (session.root!.tree.any(
                    (n) => n.kind == 'machine_type_selector',
                  ) &&
                  support.isEmpty &&
                  !checkingSupport) {
                loadSupport();
              }
              setState(() {});
            }
          } catch (_) {
            fail();
          }
        },
        onError: (Object e) {
          if (current == generation) fail();
        },
        onDone: () {
          if (current == generation) fail();
        },
      );
    } catch (_) {
      if (current == generation) fail();
    }
  }

  bool checkingSupport = false;
  Future<void> loadSupport() async {
    final epoch = generation;
    checkingSupport = true;
    try {
      final result = await widget.api.request(
        'jobs/retrieveProducts',
        project: widget.scope,
        query: {
          'providers': widget.products
              .map((p) => machineKey(p).$1)
              .toSet()
              .join(','),
        },
      );
      if (!active || generation != epoch) return;
      for (final group in (result['productsByProvider'] as Json).values) {
        for (final e in rows(group)) {
          support[machineKey(e['product'])] = e['support'];
        }
      }
    } catch (_) {
      if (!active || generation != epoch) return;
      status = 'Could not verify machine support.';
    }
    checkingSupport = false;
    if (active) setState(() {});
  }

  Future<void> send(List<int> frame) async {
    final current = generation;
    try {
      if (!active || channel == null) throw const FormatException();
      await channel!.send(frame);
    } catch (_) {
      if (current == generation) fail();
    }
  }

  Future<void> dispatch(UcxCall call) async {
    final args = call.args;
    final target = args['provider'];
    if (call.method == 'routerPushPage') {
      final next = args['path'];
      final ok = next is String && navigateForm(next, 'rpc:routerPushPage');
      await send(session.respond(call.sequence, ok ? 0 : 2));
      return;
    }
    if (currentStack != null &&
        call.method.startsWith('stack') &&
        call.method != 'stackOpen') {
      final epoch = generation;
      try {
        if (call.method == 'stackRefresh') {
          final fresh = await refreshedStack();
          if (!active || epoch != generation) return;
          setState(() {
            currentStack = fresh;
            session.revision++;
            awaiting = false;
            timeout?.cancel();
          });
        } else if (call.method == 'stackShowResources') {
          if (reviewing) throw const FormatException();
          await _details(context, 'Stack resources', stackInfo(currentStack!));
        } else if (call.method != 'stackInfo') {
          throw const FormatException();
        }
        if (active && epoch == generation) {
          await send(
            session.respond(
              call.sequence,
              0,
              call.method == 'stackInfo' ? stackInfo(currentStack!) : {},
            ),
          );
        }
      } catch (_) {
        if (active && epoch == generation) {
          await send(session.respond(call.sequence, 2));
        }
      }
      return;
    }
    if (currentStack == null &&
        call.method == 'switchProvider' &&
        target is String &&
        target.isNotEmpty &&
        !reviewing &&
        (args['handoff'] == null || args['handoff'] is Json)) {
      final current = generation;
      setState(() => reviewing = true);
      final yes = await confirm(
        context,
        'Switch provider?',
        '${widget.workspace} · $target\nThe provider may carry over settings. Review the new form before continuing.',
      );
      if (!active || current != generation) return;
      await send(session.respond(call.sequence, yes ? 0 : 4));
      if (!active || current != generation) return;
      setState(() {
        reviewing = false;
        if (yes) {
          connect(
            target: target,
            handoff: args['handoff'] ?? <String, dynamic>{},
          );
        }
      });
      return;
    }
    final info = call.method == 'uiSendMessage' && args['message'] is String;
    final stack = call.method == 'stackOpen' && args['id'] is String;
    if (info || stack) {
      timeout?.cancel();
      setState(() {
        awaiting = false;
        status = stack
            ? 'Stack ${args["id"]} · Open Jobs → Stacks to follow progress.'
            : args['message'];
      });
    }
    await send(session.respond(call.sequence, info || stack ? 0 : 2));
  }

  Future<Json> refreshedStack() async {
    final id = currentStack!['id'];
    final fresh = await widget.api.request(
      'jobs/stacks/retrieve',
      project: widget.scope,
      query: {'id': id},
    );
    if (fresh['id'] != id ||
        stackController(fresh, widget.scope) !=
            stackController(currentStack, widget.scope)) {
      throw const FormatException();
    }
    return fresh;
  }

  bool disabled(UcxNode n, [Json? row]) =>
      n.props['disabled'] == true ||
      n.props['busy'] == true ||
      [
        n.props['disabledPath'],
        n.props['busyPath'],
      ].whereType<String>().any((p) => p.isNotEmpty && bound(p, row) != false);
  void update(UcxNode n, Object value) {
    if (!active || reviewing || awaiting || disabled(n)) return;
    rememberField(n, value);
    session.model[n.path] = value;
    session.revision++;
    send(session.input(n.path, value, node: n.id));
    setState(() {});
  }

  String label(UcxNode n) =>
      '${n.props['label'] ?? n.props['title'] ?? n.path}';
  Future<void> action(
    UcxNode n,
    String? parent, {
    String? event,
    Object? payload,
    String? description,
    Json? row,
  }) async {
    final submit = n.props['submit'] == true;
    if (!active ||
        disabled(n, row) ||
        reviewing ||
        awaiting ||
        !session.ready) {
      return;
    }
    if (event == null && !validateInputs()) return;
    final revision = session.revision, current = generation;
    final details = [
      widget.workspace,
      '${widget.name} · ${widget.version}',
      ?provider,
      ?description,
      for (final f in session.root!.tree.where((f) => inputs.contains(f.kind)))
        reviewInput(f),
      for (final cost in session.root!.tree.where(
        (f) => f.kind == 'cost_estimate',
      )) ...[
        '30-day estimate',
        ...providerCosts(cost.props, session.model, widget.products),
      ],
      'This provider action may create resources and incur charges.',
    ].join('\n');
    setState(() => reviewing = true);
    final confirmed = await confirm(
      context,
      'Review ${description ?? label(n)}',
      details,
    );
    if (!active || current != generation) return;
    setState(() => reviewing = false);
    if (!confirmed) return;
    if (currentStack != null) {
      setState(() => reviewing = true);
      try {
        final fresh = await refreshedStack();
        if (!active || generation != current) return;
        if (_stackDependencies(fresh) != _stackDependencies(currentStack!) ||
            !_edits(fresh)) {
          setState(() {
            currentStack = fresh;
            status = 'Stack or permissions changed. Review again.';
          });
          return;
        }
      } catch (_) {
        if (active && generation == current) {
          setState(
            () => status =
                'Cannot verify this stack. Return to Stacks and refresh.',
          );
        }
        return;
      } finally {
        if (active && generation == current) setState(() => reviewing = false);
      }
    }
    if (session.revision != revision || disabled(n, row)) {
      setState(
        () => status = 'The provider changed the form. Review the new values.',
      );
      return;
    }
    edits.clear();
    pendingEdits.clear();
    setState(() {
      awaiting = true;
      status = 'Waiting for the provider…';
    });
    timeout = Timer(const Duration(seconds: 45), fail);
    final value = n.props['eventValuePath'];
    await send(
      session.event(
        submit ? parent ?? n.id : n.id,
        event ?? (submit ? 'submit' : 'click'),
        payload ??
            (value is String && value.isNotEmpty ? session.model[value] : null),
      ),
    );
  }

  Map<String, Object> choices(UcxNode n) {
    if (n.kind == 'service_provider_selector') {
      return {
        for (final p in widget.products) machineKey(p).$1: machineKey(p).$1,
      };
    }
    if (n.kind != 'machine_type_selector') {
      return {
        for (final item in rows(n.props['options']))
          if (item['key'] is String)
            '${item['value'] ?? item['key']}': item['key'],
      };
    }
    final filter = session.model[n.props['providerBindPath']] ?? provider;
    final caps = (n.props['capabilities'] as List? ?? [])
        .map((v) => v == 'vm' ? 'virtualMachine' : v)
        .toSet();
    final result = <String, Object>{};
    for (final p in widget.products) {
      final k = machineKey(p), s = support[machineKey(p)];
      if (s == null ||
          s['maintenance']?['availability'] == 'NO_SERVICE' ||
          filter != null && filter != '' && k.$1 != filter) {
        continue;
      }
      if (caps.isNotEmpty && !caps.any((c) => s[c]?['enabled'] == true)) {
        continue;
      }
      result[_productLabel(p)] = {
        'provider': k.$1,
        'category': k.$2,
        'id': k.$3,
      };
    }
    return result;
  }

  Widget control(UcxNode n, String? parent, [Json? row]) {
    final value = bound(n.path, row), props = n.props;
    final text =
        '${n.path.isEmpty ? props["text"] ?? props["content"] ?? "" : value ?? ""}';
    final enabled = !disabled(n, row) && !reviewing && !awaiting;
    switch (n.kind) {
      case 'keyboard_navigation':
        return keyboardSection(n, parent, enabled);
      case 'accordion':
        return ExpansionTile(
          key: ValueKey((generation, n.id, n.path)),
          title: Text(n.path.isEmpty ? '${props["title"] ?? "Section"}' : text),
          initiallyExpanded: props['open'] == true,
          maintainState: true,
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final child in n.children)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: control(child, parent, row),
              ),
          ],
        );
      case 'list':
        return listSection(n, parent, value);
      case 'tutorial_wizard_action':
        // Event-only nodes are sent by the wizard builder alongside its fields.
        return const SizedBox.shrink();
      case 'tutorial_wizard':
        return steps(n, parent, enabled);
      case 'stack_permissions':
        final stack = currentStack;
        if (stack == null ||
            stack['id'] != props['stackId'] ||
            !_administers(stack) ||
            widget.scope == null ||
            widget.changeAccess == null) {
          return const Text(
            'Only stack administrators in the active project can change permissions.',
          );
        }
        return OutlinedButton.icon(
          onPressed: enabled ? () => widget.changeAccess!(stack) : null,
          icon: const Icon(Icons.group_outlined),
          label: const Text('Stack permissions'),
        );
      case 'job_logs':
        final id = n.path.isEmpty ? props['jobId'] : value;
        return initializationButton(id, enabled);
      case 'container_logs':
        return ExpansionTile(
          title: const Text('Container logs'),
          children: [
            SelectableText(
              text.length > 64000
                  ? '…${text.substring(text.length - 64000)}'
                  : text.isEmpty
                  ? 'No output yet'
                  : text,
            ),
          ],
        );
      case 'stack_machines':
        final filter = props['labelFilter'];
        return Column(
          children: [
            for (final job in rows(currentStack?['status']?['jobs']))
              if (filter == null ||
                  filter is Json &&
                      filter['label'] is String &&
                      filter['value'] is String &&
                      job['specification']?['labels']?[filter['label']] ==
                          filter['value'])
                ListTile(
                  title: Text(jobName(job)),
                  subtitle: Text(
                    _describe([
                      job['id'],
                      job['status']?['state'],
                      machineLabel(job),
                    ]),
                  ),
                ),
          ],
        );
      case 'table':
      case 'resource_table':
      case 'table_filter':
      case 'table_count':
        return tableControl(n, enabled);
      case 'dialog':
        if (props['open'] != true) return const SizedBox.shrink();
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(label(n), style: strong),
                for (final child in n.children) control(child, parent),
                OutlinedButton(
                  onPressed: enabled
                      ? () => action(
                          n,
                          null,
                          event: 'close',
                          description: 'Close dialog',
                        )
                      : null,
                  child: const Text('Close dialog'),
                ),
              ],
            ),
          ),
        );
      case 'router':
      case 'query_param':
        return const SizedBox.shrink();
      case 'link':
        final next = props['to'];
        return OutlinedButton.icon(
          onPressed: enabled && next is String
              ? () => navigateForm(next, 'link:${n.id}')
              : null,
          icon: const Icon(Icons.arrow_forward),
          label: Text('${props["label"] ?? next ?? "Open"}'),
        );
      case 'tabs':
        final pages = n.children
            .where((v) => v.props['rightControls'] != true)
            .toList();
        final routed = props['bindToRoute'] == true;
        final keys = [
          for (final (i, child) in pages.indexed)
            child.id.isNotEmpty && !child.id.startsWith('auto-')
                ? child.id
                : '${child.props["name"] ?? "Tab ${i + 1}"}',
        ];
        final index = (routed ? keys.indexOf(route) : tabChoices[n.id] ?? 0)
            .clamp(0, math.max(0, pages.length - 1))
            .toInt();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (pages.length > 1)
              Subtabs(
                [
                  for (final e in pages.indexed)
                    e.$2.props['name'] ?? 'Tab ${e.$1 + 1}',
                ],
                index,
                (i) {
                  if (!enabled) return;
                  if (routed) {
                    navigateForm(keys[i], 'link:${n.id}');
                  } else {
                    setState(() => tabChoices[n.id] = i);
                  }
                },
              ),
            for (final v in n.children.where(
              (v) => v.props['rightControls'] == true,
            ))
              control(v, parent),
            if (pages.isNotEmpty) control(pages[index], parent),
          ],
        );
      case 'icon':
        return const SizedBox.shrink();
      case 'divider':
        return const Divider();
      case 'spinner':
        return const LinearProgressIndicator();
      case 'heading':
        return Text(text, style: Theme.of(context).textTheme.titleMedium);
      case 'markdown':
        return AssistantReply(text, document: true);
      case 'text':
      case 'code':
        return SelectableText(text);
      case 'warning':
        return SettingNotice(text);
      case 'input_secret':
        return _ProviderSecret(
          label(n),
          value is String && value.isNotEmpty
              ? value
              : '${props["value"] ?? ""}',
        );
      case 'nav_tree':
        return navigationTree(n, enabled);
      case 'provider_title':
        return Text('${props["providerId"] ?? ""}', style: strong);
      case 'cost_estimate':
        return SettingsSection('30-day estimate', [
          for (final row in providerCosts(
            props,
            session.model,
            widget.products,
          ))
            Text(row),
        ]);
      case 'external_link_button':
        return providerExternalLink(n, enabled);
      case 'copy_button':
        final copy = value is String && value.isNotEmpty
            ? value
            : props['text'];
        return OutlinedButton.icon(
          icon: const Icon(Icons.copy),
          label: Text(props['tooltip'] ?? 'Copy to clipboard'),
          onPressed: enabled && copy is String && copy.isNotEmpty
              ? () async {
                  await Clipboard.setData(ClipboardData(text: copy));
                  if (mounted && active) {
                    notice(context, 'Copied to clipboard.');
                  }
                }
              : null,
        );
      case 'link_button':
        final name = text.isEmpty ? label(n) : text;
        return OutlinedButton(
          onPressed: enabled
              ? () => action(n, parent, event: 'click', description: name)
              : null,
          child: Text(name),
        );
      case 'button':
        return OutlinedButton(
          key: ValueKey(n),
          onPressed: enabled ? () => rowAction(n, parent, row) : null,
          child: Text(label(n)),
        );
      case 'checkbox':
      case 'toggle':
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label(n)),
          value: value == true,
          onChanged: enabled ? (v) => update(n, v) : null,
        );
      case 'input_text':
      case 'input_number':
      case 'input_slider':
      case 'textarea':
      case 'code_editor':
        final numeric = ['input_number', 'input_slider'].contains(n.kind);
        final controller = controllers.putIfAbsent(
          n.path,
          () => TextEditingController(text: text),
        );
        return TextFormField(
          controller: controller,
          readOnly: !enabled,
          decoration: InputDecoration(
            labelText: label(n),
            hintText: props['placeholder'],
          ),
          maxLines: ['textarea', 'code_editor'].contains(n.kind) ? 5 : 1,
          validator: (s) {
            if ((s ?? '').isEmpty && props['required'] == true) {
              return 'Required';
            }
            if (numeric) {
              final number = num.tryParse(s ?? '');
              if (number == null ||
                  !number.isFinite ||
                  props['min'] is num && number < props['min'] ||
                  props['max'] is num && number > props['max']) {
                return 'Check the number and its range.';
              }
            }
            return null;
          },
          onChanged: (s) {
            final v = numeric ? num.tryParse(s) : s;
            if (v != null && !(v is num && !v.isFinite)) update(n, v);
          },
        );
      case 'select':
      case 'enum_selector':
      case 'radio_group':
      case 'machine_type_selector':
      case 'service_provider_selector':
        final options = choices(n);
        final selected = options.entries
            .where((e) => const DeepCollectionEquality().equals(e.value, value))
            .firstOrNull
            ?.key;
        return DropdownButtonFormField<String>(
          key: ValueKey((n.id, selected)),
          isExpanded: true,
          initialValue: selected,
          decoration: InputDecoration(labelText: label(n)),
          hint: Text(
            options.isEmpty ? 'No matching options' : 'Choose an option',
          ),
          items: [
            for (final k in options.keys)
              DropdownMenuItem(
                value: k,
                child: Text(k, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: enabled
              ? (v) {
                  if (v != null) update(n, options[v]!);
                }
              : null,
          validator: (v) =>
              v == null &&
                  (props['required'] == true ||
                      n.kind == 'machine_type_selector' ||
                      value != null && value != '')
              ? 'Choose a valid option'
              : null,
        );
      default:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (n.kind == 'settings_action') ...[
              Text(label(n), style: strong),
              if (props['description'] is String) Text(props['description']),
            ],
            for (final child in n.children)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: control(child, n.kind == 'form' ? n.id : parent, row),
              ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!active) {
      return const Scaffold(
        body: SafeArea(
          child: Center(
            child: Text('Workspace session changed. Reopen the form.'),
          ),
        ),
      );
    }
    final root = session.root;
    final modal = root?.tree
        .where((n) => n.kind == 'dialog' && n.props['open'] == true)
        .lastOrNull;
    final unsupported = root?.tree
        .where(
          (n) =>
              !supported.contains(n.kind) ||
              n.kind == 'tutorial_wizard' && n.id.isEmpty ||
              n.kind == 'list' &&
                  n.tree
                      .skip(1)
                      .any(
                        (child) =>
                            !_ProviderSections.rowKinds.contains(child.kind),
                      ) ||
              n.kind == 'stack_machines' && currentStack == null ||
              (n.kind == 'router' ||
                      n.kind == 'link' ||
                      n.props['bindToRoute'] == true) &&
                  (router == null || router!.path.isEmpty) ||
              n.kind == 'link' && n.props['to'] is! String ||
              inputs.contains(n.kind) && (n.path.isEmpty || n.id.isEmpty) ||
              ['button', 'form', 'nav_tree', 'link_button'].contains(n.kind) &&
                  n.id.isEmpty,
        )
        .map((n) => n.kind)
        .toSet();
    return Scaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Text(widget.workspace, style: strong),
              Text('Provider form · ${widget.version}'),
              if (routeHistory.isNotEmpty && error == null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: reviewing || awaiting
                        ? null
                        : () => navigateForm(
                            routeHistory.last,
                            'router:location',
                            back: true,
                          ),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Previous page'),
                  ),
                ),
              const SizedBox(height: 12),
              if (error != null) ...[
                SettingNotice(error!),
                OutlinedButton(
                  onPressed: reconnect,
                  child: const Text('Reconnect without replaying actions'),
                ),
              ] else if (root == null)
                const LinearProgressIndicator()
              else if (unsupported!.isNotEmpty)
                SettingNotice(
                  'Unsupported provider controls · ${unsupported.join(", ")}. No action will be sent. Use the web form.',
                )
              else ...[
                if (pendingEdits.isNotEmpty) editRecovery(),
                if (status != null) SettingNotice(status!),
                if (awaiting || checkingSupport)
                  const LinearProgressIndicator(),
                Form(key: form, child: control(modal ?? root, null)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
