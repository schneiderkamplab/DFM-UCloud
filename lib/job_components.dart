part of 'main.dart';

extension _JobComponents on _ConfigurationState {
  Widget moduleControl(Json def, Json item) {
    final available = rows(def['supportedModules']);
    final loaded = List<String>.from(item['modules'] ?? []);
    String? warning;
    try {
      moduleOrder(available, loaded);
    } on Problem catch (e) {
      warning = message(e);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(JobOptions.label(def), style: strong),
        Wrap(
          spacing: 6,
          children: [
            for (final name in loaded)
              InputChip(
                label: Text(name),
                onDeleted: () => updateBinding(
                  () =>
                      item['modules'] = loaded.where((v) => v != name).toList(),
                ),
              ),
          ],
        ),
        if (warning != null) SettingNotice(warning, warning: true),
        OutlinedButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('Choose module'),
          onPressed: () async {
            final selection = await Navigator.push<Json>(
              context,
              MaterialPageRoute(
                builder: (c) => Scaffold(
                  appBar: AppBar(title: const Text('Modules')),
                  body: SafeArea(
                    child: _Directory(
                      'modules',
                      () async => available,
                      (m) => _describe([
                        m['name'],
                        m['description'],
                        m['shortDescription'],
                      ]),
                      (m, _) => ListTile(
                        title: Text(m['name']),
                        subtitle: Text(
                          m['shortDescription'] ?? m['description'] ?? '',
                        ),
                        trailing: loaded.contains(m['name'])
                            ? const Icon(Icons.check)
                            : null,
                        onTap: () => Navigator.pop(c, m),
                      ),
                    ),
                  ),
                ),
              ),
            );
            if (!mounted || selection == null) return;
            final chains = [
              for (final c in selection['dependsOn'] ?? [])
                List<String>.from(c),
            ];
            List<String>? chain = [];
            if (chains.isNotEmpty) {
              chain = await showDialog<List<String>>(
                context: context,
                builder: (c) => SimpleDialog(
                  title: Text('Load with ${selection['name']}'),
                  children: [
                    for (final deps in chains)
                      SimpleDialogOption(
                        onPressed: () => Navigator.pop(c, deps),
                        child: Text(
                          deps.isEmpty ? 'No dependencies' : deps.join(' + '),
                        ),
                      ),
                  ],
                ),
              );
            }
            if (chain == null || !mounted) return;
            final next = {
              ...loaded,
              ...chain,
              selection['name'] as String,
            }.toList();
            updateBinding(() => item['modules'] = next);
          },
        ),
      ],
    );
  }

  void clearWorkflow(Json item) {
    final protected = {
      for (final d in [
        ...data.common,
        ...rows(data.byProvider[widget.product['category']?['provider']]),
      ])
        d['name'],
    };
    for (final d in rows(item['specification']?['inputs'])) {
      if (!protected.contains(d['name'])) data.values.remove(d['name']);
    }
  }

  Widget workflowControl(Json def, Json item) {
    final Json spec = item['specification'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(JobOptions.label(def), style: strong),
        if ((spec['readme'] ?? '') != '')
          AssistantReply(spec['readme'], document: true),
        if (widget.detail.full ||
            spec['language'] != 'JINJA2' ||
            spec['inputs'] is! List ||
            (spec['applicationName'] ?? data.applicationName) !=
                data.applicationName)
          OutlinedButton.icon(
            icon: const Icon(Icons.folder_open),
            label: const Text('Load workflow'),
            onPressed: () async {
              final app = data.applicationName;
              final next = await Navigator.push<Json>(
                context,
                MaterialPageRoute(
                  builder: (c) => Scaffold(
                    appBar: AppBar(title: Text('Workflows · $app')),
                    body: SafeArea(
                      child: _Directory(
                        'workflows',
                        () async =>
                            (await widget.api.list(
                                  'hpc/workflows/browse',
                                  project: widget.project,
                                  query: {'filterApplicationName': app},
                                ))
                                .where(
                                  (v) =>
                                      v['specification']?['applicationName'] ==
                                      app,
                                )
                                .toList(),
                        (v) => v['status']?['path'] ?? '',
                        (v, _) => ListTile(
                          title: Text(v['status']?['path'] ?? v['id']),
                          subtitle: Text(v['owner']?['createdBy'] ?? ''),
                          onTap: () => Navigator.pop(c, v['specification']),
                        ),
                        actions: (_) => OutlinedButton(
                          onPressed: () => Navigator.pop(
                            c,
                            JobOptions.initial(def)['specification'],
                          ),
                          child: const Text('Application default'),
                        ),
                      ),
                    ),
                  ),
                ),
              );
              if (!mounted || next == null || widget.api.closed) return;
              if (!await confirm(
                    context,
                    'Replace script?',
                    'The current script and its additional input values will be removed from this draft.',
                  ) ||
                  !mounted) {
                return;
              }
              updateBinding(() {
                clearWorkflow(item);
                item['specification'] = next;
              });
            },
          ),
        for (final e in {
          if (widget.detail.full || (spec['init'] ?? '').toString().isNotEmpty)
            'init': 'Initialization',
          'job': 'Job script',
        }.entries)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: TextFormField(
              key: ValueKey((identityHashCode(spec), e.key)),
              initialValue: spec[e.key] ?? '',
              minLines: e.key == 'job' ? 5 : 2,
              maxLines: 15,
              autocorrect: false,
              enableSuggestions: false,
              style: const TextStyle(fontFamily: 'monospace'),
              decoration: InputDecoration(
                labelText: e.value,
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => spec[e.key] = v,
            ),
          ),
      ],
    );
  }
}
