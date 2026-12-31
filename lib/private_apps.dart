part of 'main.dart';

extension _PrivateApps on _HomeState {
  Future<void> privateEditor(
    VoidCallback reload, {
    String? name,
    String? version,
    int group = 0,
    bool manage = false,
  }) async {
    final scope = project, account = api;
    final custom = name?.startsWith('custom-') == true;
    String? target;
    Json? metadata;
    try {
      final eligibility = await api.request(
        'hpc/apps/retrieveEditorEligibility',
        project: scope,
      );
      final providers = rows(eligibility['providers'])
          .where((v) => v['eligible'] == true)
          .toList();
      if (!mounted || scope != project) return;
      if (providers.isEmpty) {
        throw Problem(
          'No provider offers private application creation with your current allocation.',
        );
      }
      String source = '''---
application: v2
name: ""
version: "1.0"
software:
  type: Container
  image: ""
parameters: {}
invocation: |-
  echo "Hello"
''';
      if (name != null) {
        if (custom) {
          target = providers.length == 1
              ? providers.single['provider']
              : await showDialog<String>(
                  context: context,
                  builder: (c) => SimpleDialog(
                    title: const Text('Source provider'),
                    children: [
                      for (final p in providers)
                        SimpleDialogOption(
                          onPressed: () => Navigator.pop(c, p['provider']),
                          child: Text(p['provider']),
                        ),
                    ],
                  ),
                );
          if (target == null ||
              !mounted ||
              account != api ||
              scope != project) {
            return;
          }
        }
        final result = await api.request(
          'hpc/apps/retrieveEditorSource',
          project: scope,
          query: {
            'kind': custom ? 'CUSTOM' : 'MANAGED',
            if (custom) 'serviceProvider': target!,
            'name': name,
            'version': version!,
            'intent': custom ? 'EDIT' : 'FORK',
          },
        );
        source = result['source'];
        if (custom) {
          metadata = result['custom'];
          if (metadata == null ||
              metadata['serviceProvider'] != target ||
              metadata['publishedToProject'] is! bool ||
              metadata['groupId'] is! int ||
              metadata['categoryId'] is! int ||
              metadata['flavorName'] is! String) {
            throw Problem('Cannot verify application placement.');
          }
          source = privateVersionSource(source, name, version);
        }
      }
      if (!mounted || project != scope || account != api) return;
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => _PrivateEditor(
            this,
            scope,
            source,
            providers,
            eligibility['canPublish'] == true,
            group,
            metadata,
            account,
            manage,
          ),
        ),
      );
      if (saved == true && mounted && scope == project) reload();
    } catch (e) {
      if (mounted) notice(context, message(e));
    }
  }
}

class _PrivateEditor extends StatefulWidget {
  final _HomeState home;
  final String? scope;
  final String initial;
  final List<Json> choices;
  final int group;
  final bool canPublish, manage;
  final Json? original;
  final Cloud account;
  const _PrivateEditor(
    this.home,
    this.scope,
    this.initial,
    this.choices,
    this.canPublish,
    this.group,
    this.original,
    this.account,
    this.manage,
  );
  @override
  State<_PrivateEditor> createState() => _PrivateEditorState();
}

class _PrivateEditorState extends State<_PrivateEditor> {
  late final source = TextEditingController(text: widget.initial);
  late String provider =
      widget.original?['serviceProvider'] ?? widget.choices.first['provider'];
  bool checking = false, validated = false;
  String? issue;
  _HomeState get home => widget.home;
  bool get active =>
      mounted &&
      home.mounted &&
      home.api == widget.account &&
      !home.api.closed &&
      home.project == widget.scope;
  final chosen = <String, (int, String)>{};
  String? flavor;
  Json get placement => {
    'serviceProvider': provider,
    'publishedToProject': false,
    'flavorName': flavor ?? widget.original?['flavorName'] ?? 'Default',
    'groupId':
        chosen['groupId']?.$1 ?? widget.original?['groupId'] ?? widget.group,
    'categoryId':
        chosen['categoryId']?.$1 ?? widget.original?['categoryId'] ?? 0,
  };
  @override
  void dispose() {
    source.dispose();
    super.dispose();
  }

  void reset() {
    setState(() {
      validated = false;
      issue = null;
    });
  }

  Future<void> validate() async {
    if (!active || checking) return;
    setState(() {
      checking = true;
      issue = null;
    });
    try {
      final draft = privateApplication(source.text);
      if (widget.original != null) {
        final before = privateApplication(widget.initial);
        if (draft['name'] != before['name'] ||
            draft['version'] == before['version'] ||
            (draft['version'] as String).trim().isEmpty) {
          throw Problem('Keep the original name and enter a new version.');
        }
      }
      final result = await home.api.request(
        'hpc/apps/editorValidate',
        project: widget.scope,
        body: {'kind': 'CUSTOM', 'source': source.text, 'custom': placement},
      );
      final errors = rows(result['errors']);
      if (errors.isNotEmpty) {
        throw Problem(
          errors
              .map(
                (e) => _describe([
                  e['path'],
                  if (e['location']?['line'] != null)
                    'Line ${e["location"]["line"]}',
                  e['message'],
                ]),
              )
              .join('\n'),
        );
      }
      if (result['application'] is! Json) {
        throw Problem('The provider did not confirm validation.');
      }
      validated = true;
    } catch (e) {
      issue = message(e);
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  Future<void> save() async {
    if (!active || !validated || checking) return;
    final app = privateApplication(source.text);
    setState(() => checking = true);
    final ok = await home.reviewed(
      'Create private application',
      _describe([
        app['name'],
        app['version'],
        provider,
        app['software']?['image'],
        'Only you can see this version. No job will start.',
      ]),
      () async {
        await _requirePrivateApps(home.api, widget.scope);
        if (!active) throw Problem('Workspace changed.');
        await home.api.request(
          'hpc/apps/createCustom',
          project: widget.scope,
          body: {...app, ...placement},
        );
      },
    );
    if (!mounted) return;
    setState(() => checking = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop:
        !checking &&
        source.text == widget.initial &&
        chosen.isEmpty &&
        flavor == null,
    onPopInvokedWithResult: (done, _) async {
      if (!done &&
          !checking &&
          await confirm(
            context,
            'Discard application source?',
            'Unsaved edits will be lost.',
          ) &&
          context.mounted) {
        Navigator.pop(context);
      }
    },
    child: Scaffold(
      appBar: AppBar(title: const Text('Private application')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('${home.title} · Only you', style: strong),
            if (widget.original != null)
              const SettingNotice(
                'Choose a new version in the YAML. The existing version stays in place. The new version is private, even if the original was shared.',
              ),
            DropdownButtonFormField<String>(
              initialValue: provider,
              decoration: const InputDecoration(labelText: 'Eligible provider'),
              items: [
                for (final p in widget.choices)
                  DropdownMenuItem(
                    value: p['provider'],
                    child: Text(p['provider']),
                  ),
              ],
              onChanged: checking || widget.original != null
                  ? null
                  : (v) {
                      provider = v!;
                      reset();
                    },
            ),
            ExpansionTile(
              initiallyExpanded: widget.manage,
              title: const Text('Placement and version'),
              children: [
                for (final item in {
                  'groupId': 'Group',
                  'categoryId': 'Category',
                }.entries)
                  ListTile(
                    title: Text(item.value),
                    subtitle: Text(
                      chosen[item.key]?.$2 ??
                          (placement[item.key] == 0
                              ? 'Default'
                              : '#${placement[item.key]}'),
                    ),
                    onTap: checking
                        ? null
                        : () => choosePlacement(item.key == 'categoryId'),
                  ),
                ListTile(
                  title: const Text('Flavor'),
                  subtitle: Text(placement['flavorName']),
                  onTap: checking
                      ? null
                      : () async {
                          final value = await _input(
                            context,
                            'Flavor',
                            'Name',
                            initial: placement['flavorName'],
                          );
                          if (active &&
                              value != null &&
                              value.trim().isNotEmpty) {
                            flavor = value.trim();
                            reset();
                          }
                        },
                ),
                OutlinedButton(
                  onPressed: checking ? null : previewVersion,
                  child: const Text('Preview version'),
                ),
                if (widget.original != null &&
                    source.text == widget.initial &&
                    chosen.isEmpty &&
                    flavor == null) ...[
                  const Divider(),
                  const Text('Existing version'),
                  if (widget.scope != null &&
                      (widget.canPublish ||
                          widget.original?['publishedToProject'] == true))
                    OutlinedButton(
                      onPressed: checking ? null : () => originalAction(false),
                      child: Text(
                        widget.original?['publishedToProject'] == true
                            ? 'Make private'
                            : 'Share with project',
                      ),
                    ),
                  OutlinedButton(
                    onPressed: checking ? null : () => originalAction(true),
                    child: const Text('Delete version'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: source,
              readOnly: checking,
              minLines: 10,
              maxLines: 24,
              smartQuotesType: SmartQuotesType.disabled,
              smartDashesType: SmartDashesType.disabled,
              autocorrect: false,
              style: const TextStyle(fontFamily: 'monospace'),
              onChanged: (_) => reset(),
              decoration: const InputDecoration(
                labelText: 'Application YAML',
                border: OutlineInputBorder(),
              ),
            ),
            const Text(
              'Validation sends this source to UCloud. Keep credentials out of the source.',
            ),
            if (issue != null) SettingNotice(issue!),
            if (checking)
              const LinearProgressIndicator()
            else
              FilledButton(
                onPressed: validated ? save : validate,
                child: Text(
                  validated ? 'Review private application' : 'Validate source',
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
