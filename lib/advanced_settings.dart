part of 'main.dart';

typedef _SettingsDraft = ({Json parameters, List<Json> resources});

class _AdvancedSettings extends StatefulWidget {
  final Configuration config;
  const _AdvancedSettings(this.config);
  @override
  State<_AdvancedSettings> createState() => _AdvancedSettingsState();
}

class _AdvancedSettingsState extends State<_AdvancedSettings> {
  static const pretty = JsonEncoder.withIndent('  ');
  late final original = [
    pretty.convert(widget.config.options.values),
    pretty.convert(widget.config.options.resources),
  ];
  late final editors = original
      .map((text) => TextEditingController(text: text))
      .toList();
  int tab = 0;
  bool get dirty => editors.indexed.any((e) => e.$2.text != original[e.$1]);
  @override
  void dispose() {
    for (final c in editors) {
      c.dispose();
    }
    super.dispose();
  }

  _SettingsDraft parse() {
    final config = widget.config;
    final values = parseParameters(editors.first.text);
    final raw = jsonDecode(editors.last.text);
    if (raw is! List ||
        raw.any((item) => item is! Json || item['type'] is! String)) {
      throw Problem('Resources must be an array of typed objects.');
    }
    final resources = rows(raw).toList();
    final fields = config.options.fields(config.product);
    for (final e in values.entries) {
      final type = fields[e.key]?['type'];
      if (JobOptions.supported.contains(type) &&
          e.value['type'] != JobOptions.initial(fields[e.key]!)['type']) {
        throw Problem('Check the type of ${e.key}.');
      }
    }
    for (final item in [...values.values, ...resources]) {
      final type = item['type'];
      if (type is! String || type.trim().isEmpty) {
        throw Problem('Each entry needs a type.');
      }
      if (type == 'boolean' && item['value'] is! bool) {
        throw Problem('Boolean values must be true or false.');
      }
      if (type == 'text' && item['value'] is! String) {
        throw Problem('Text values must be strings.');
      }
      if (type == 'file') JobOptions.checkPath(item, 'file or folder');
    }
    final candidate = JobOptions()
      ..common = config.options.common
      ..byProvider = config.options.byProvider
      ..values.addAll(values)
      ..resources.addAll(resources);
    candidate.validated(config.product);
    return (parameters: values, resources: resources);
  }

  Future<void> discard() async {
    if (!dirty ||
        await confirm(
          context,
          'Discard JSON edits?',
          'The form will keep its previous settings.',
        )) {
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    _SettingsDraft? draft;
    String? error;
    try {
      draft = parse();
    } on Problem catch (e) {
      error = e.text;
    } catch (_) {
      for (final (i, c) in editors.indexed) {
        try {
          jsonDecode(c.text);
        } on FormatException catch (e) {
          final before = c.text.substring(0, e.offset ?? 0).split('\n');
          error =
              '${i == 0 ? "Parameters" : "Resources"} · Line ${before.length}, column ${before.last.length + 1} · ${e.message}';
          break;
        }
      }
      error ??=
          'Use a parameters object and a resources array with typed entries.';
    }
    final writable = draft?.resources
        .where((v) => v['type'] == 'file' && v['readOnly'] != true)
        .length;
    final editor = editors[tab];
    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) discard();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Advanced settings'),
          leading: BackButton(onPressed: discard),
        ),
        body: _launchBody([
          _launchCard(widget.config.workspace, [
            Wrap(
              spacing: 8,
              children: [
                for (final (i, name) in ['Parameters', 'Resources'].indexed)
                  ChoiceChip(
                    label: Text(name),
                    showCheckmark: false,
                    selected: tab == i,
                    onSelected: (_) => setState(() => tab = i),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: ValueKey(tab),
              controller: editor,
              minLines: 10,
              maxLines: 22,
              autocorrect: false,
              enableSuggestions: false,
              smartQuotesType: SmartQuotesType.disabled,
              smartDashesType: SmartDashesType.disabled,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              decoration: InputDecoration(
                labelText: tab == 0 ? 'Parameters (JSON)' : 'Resources (JSON)',
              ),
              onChanged: (_) => setState(() {}),
            ),
            _launchNote(
              error ??
                  'Valid · ${draft!.parameters.length} parameters · ${draft.resources.length} resources · $writable writable folders',
              warning: error != null,
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () {
                    try {
                      final text = pretty.convert(jsonDecode(editor.text));
                      setState(() => editor.text = text);
                    } on FormatException {
                      notice(
                        context,
                        'Correct the JSON syntax before formatting.',
                      );
                    }
                  },
                  child: const Text('Format'),
                ),
                TextButton(
                  onPressed: editor.text == original[tab]
                      ? null
                      : () => setState(() => editor.text = original[tab]),
                  child: const Text('Restore section'),
                ),
                TextButton(
                  onPressed: discard,
                  child: const Text('Discard edits'),
                ),
              ],
            ),
          ]),
        ]),
        bottomNavigationBar: _launchFooter(
          dirty ? 'Unsaved edits' : 'Current settings',
          FilledButton(
            onPressed: draft == null
                ? null
                : () => Navigator.pop(context, draft),
            child: const Text('Apply to draft'),
          ),
        ),
      ),
    );
  }
}
