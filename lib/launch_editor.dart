part of 'main.dart';

extension _LaunchEditor on _LaunchState {
  Future<void> connectProviders() async {
    if (busy || sending || widget.proposal != null) return;
    final source = widget.api, scope = widget.project;
    bool active() =>
        mounted &&
        !source.closed &&
        source == widget.api &&
        scope == widget.project;
    await _showConnections(context, source, scope, widget.title, active);
    if (!active()) return;
    updateEditor(() => busy = true);
    try {
      final fresh = await usableMachines();
      if (!active()) return;
      refreshSelection(fresh);
      await loadBalances();
    } catch (_) {
      if (mounted) {
        notice(context, 'Could not refresh machines. The draft is still here.');
      }
    } finally {
      if (mounted) updateEditor(() => busy = false);
    }
  }

  Json? refreshSelection(List<Json> fresh) {
    final previous = product;
    final match = previous == null
        ? null
        : fresh
              .where((p) => machineKey(p) == machineKey(previous))
              .singleOrNull;
    updateEditor(() {
      products = fresh;
      if (previous != null && match == null) {
        options.changeMachine(previous, null);
        error = 'Selected machine is no longer available. Review dependent resources.';
      }
      product = match;
      if (fresh.isEmpty) {
        error = 'No usable compute products in this workspace.';
      } else if (error == 'No usable compute products in this workspace.') {
        error = '';
      }
    });
    return match;
  }

  Future<void> importParameters(bool fromDrive) async {
    if (busy || widget.proposal != null || cloning || app != null) return;
    updateEditor(() => busy = true);
    try {
      final List<int> bytes;
      if (fromDrive) {
        final source = StorageSources(
          widget.api,
          widget.project,
          widget.title,
          false,
        );
        final path = await _pickStorageFile(context, source);
        if (path == null || !mounted) return;
        final key = source.scope(path);
        bytes = await _readDocument(widget.api, key.isEmpty ? null : key, path);
      } else {
        final file = (await openFiles()).firstOrNull;
        if (file == null || !mounted) return;
        if (await file.length() > 1048576) {
          throw Problem('JobParameters.json exceeds 1 MiB.');
        }
        bytes = await file.readAsBytes();
      }
      final imported = ParameterImport.parse(
        decodeDocument(bytes, limit: 1048576),
      );
      final application = (await catalogMatches(
        widget.api,
        widget.project,
        imported.reference,
      )).single;
      final definitions = JobOptions();
      await definitions.load(widget.api, widget.project, application);
      await loadProducts();
      if (!mounted) return;
      final machine = imported.machine;
      final target = products
          .where(
            (v) =>
                machine != null &&
                machineKey(v) ==
                    (machine['provider'], machine['category'], machine['id']),
          )
          .firstOrNull;
      final fields = definitions.fields(
        target ??
            {
              'category': {'provider': null},
            },
      );
      final choices = imported.alternatives(fields);
      final mapping = choices.isEmpty
          ? <String, String>{}
          : await mapInputs(choices);
      if (mapping == null || !mounted) return;
      final d = imported.prepare(fields, mapping: mapping);
      final spec = d.spec, time = spec['timeAllocation'];
      final warnings = [
        if (target == null) 'Select a new machine.',
        for (final key in d.parameters.keys) '✓ $key',
        for (final path in d.resources)
          '${path["path"]} · ${path["readOnly"] == true ? "Read only" : "Read & write"}',
        if (definitions.warning.isNotEmpty) definitions.warning,
        if (d.omitted.isNotEmpty)
          'Reconnect or replace omitted inputs and resources: ${d.omitted.join(", ")}.',
      ].join('\n');
      if (!await confirm(
            context,
            'Import job settings',
            '${widget.title} · ${imported.reference}\n${d.name}\n${d.parameters.length} inputs · ${d.resources.length} folders\n$warnings\nReview paths and permissions before submitting.',
          ) ||
          !mounted) {
        return;
      }
      updateEditor(() {
        app = application;
        options = definitions
          ..values.addAll(d.parameters)
          ..resources.addAll(d.resources);
        product = target;
        name = d.name;
        host = d.hostname ?? '';
        ssh = d.sshEnabled;
        openedFile = spec['openedFile'] ?? '';
        hours = '${time?["hours"] ?? 1}';
        minutes = '${time?["minutes"] ?? 0}';
        seconds = '${time?["seconds"] ?? 0}';
        replicas = '${spec["replicas"] ?? 1}';
        error = warnings;
      });
    } catch (e) {
      if (mounted) {
        updateEditor(
          () => error = e is Problem ? message(e) : 'Unable to read JobParameters.json. Check the version and file contents.',
        );
      }
    } finally {
      if (mounted) updateEditor(() => busy = false);
    }
  }

  List<Widget> discovery() => [
    if (widget.proposal == null && !editorDetail.basic)
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: busy ? null : () => presets(false),
          icon: const Icon(Icons.bookmarks_outlined),
          label: const Text("My saved settings"),
        ),
      ),
    if (widget.proposal == null && editorDetail.full)
      ExpansionTile(
        title: const Text('Import JobParameters.json'),
        leading: const Icon(Icons.file_open_outlined),
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final drive in [true, false])
                OutlinedButton.icon(
                  onPressed: busy ? null : () => importParameters(drive),
                  icon: Icon(drive ? Icons.cloud_outlined : Icons.devices),
                  label: Text(drive ? 'Drives' : 'This device'),
                ),
            ],
          ),
        ],
      ),
    _launchCard('Find an application', [
      TextFormField(
        initialValue: query,
        enabled: !busy,
        onChanged: (v) => query = v,
        onFieldSubmitted: (_) => search(),
        decoration: InputDecoration(
          labelText: 'Search apps',
          hintText: 'Name or app:version',
          suffixIcon: IconButton(
            tooltip: 'Search apps',
            onPressed: busy ? null : search,
            icon: const Icon(Icons.search),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text('Search by name or enter an exact app:version.', style: small),
      TextButton.icon(
        onPressed: busy ? null : () => search('terminal-ubuntu'),
        icon: const Icon(Icons.terminal),
        label: const Text('Terminal Ubuntu · terminal-ubuntu'),
      ),
    ]),
    if (apps.isNotEmpty) ...[
      heading('Search results'),
      for (final a in apps)
        appTile(
          a['metadata']['title'] ?? a['metadata']['name'],
          '${a["metadata"]["name"]} • ${a["metadata"]["version"] ?? "Default version"}',
          () => selectApp(a),
        ),
    ] else if (recent.isNotEmpty) ...[
      heading('Recently used in this workspace'),
      for (final ref in recent)
        appTile(
          ref.split(':').first,
          ref.contains(':') ? ref.split(':').last : 'Default version',
          () => search(ref),
        ),
    ],
  ];
  Widget appTile(String title, String subtitle, VoidCallback choose) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: panel(
      ListTile(
        leading: Icon(Icons.apps, color: blue),
        title: Text(title, style: strong),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: busy ? null : choose,
      ),
    ),
  );
  Widget number(String label, String initial, ValueChanged<String> change) =>
      Expanded(
        child: TextFormField(
          initialValue: initial,
          keyboardType: TextInputType.number,
          onChanged: (v) => updateEditor(() => change(v)),
          decoration: InputDecoration(labelText: label),
        ),
      );
  String get appLabel =>
      '${app!["metadata"]["name"]} • ${app!["metadata"]["version"] ?? "Default version"}';
  List<Widget> editor() => [
    _launchCard(
      appLabel,
      [
        if (!cloning && widget.proposal == null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: changeVersion,
              child: const Text('Change version'),
            ),
          ),
      ],
      action: cloning || widget.proposal != null
          ? null
          : TextButton(onPressed: changeApp, child: const Text('Change app')),
    ),
    if (guideStep == null || guideStep == 1)
      _launchCard('Resources', key: sections['resources'], [
        if (widget.proposal == null &&
            (!editorDetail.basic || products.isEmpty))
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: busy || sending ? null : connectProviders,
              icon: const Icon(Icons.cloud_outlined),
              label: const Text('Provider connections'),
            ),
          ),
        MachinePicker(
          key: ObjectKey(products),
          api: widget.api,
          project: widget.project,
          workspace: widget.title,
          products: products,
          selected: product,
          replicas: replicas,
          impact: impact,
          onNodes: (v) => updateEditor(() => replicas = v),
          onSelected: (v) => updateEditor(() {
            options.changeMachine(product, v);
            product = v;
            error = '';
          }),
          duration: Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Row(
              children: [
                number('Hours', hours, (v) => hours = v),
                const SizedBox(width: 8),
                number('Minutes', minutes, (v) => minutes = v),
                const SizedBox(width: 8),
                number('Seconds', seconds, (v) => seconds = v),
              ],
            ),
          ),
        ),
      ]),
    if (guideStep == null || guideStep == 2)
      _launchCard('Job and access', key: sections['job'], [
        TextFormField(
          initialValue: name,
          onChanged: (v) => name = v,
          decoration: const InputDecoration(labelText: 'Job name (optional)'),
        ),
        if (cloning) ...[
          const SizedBox(height: 14),
          TextFormField(
            initialValue: host,
            onChanged: (v) => host = v,
            decoration: const InputDecoration(labelText: 'Hostname (optional)'),
          ),
          if (draft?.spec['openedFile']?.isNotEmpty == true) ...[
            const SizedBox(height: 14),
            TextFormField(
              initialValue: openedFile,
              onChanged: (v) => openedFile = v,
              decoration: const InputDecoration(labelText: 'File to open'),
            ),
          ],
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Enable SSH'),
          value: ssh,
          onChanged: (v) => updateEditor(() => ssh = v),
        ),
        if (guideStep == 2 && ssh)
          FutureBuilder<KeyReadiness>(
            future: readiness,
            builder: (c, s) {
              final status = s.data;
              if (status == null) return const LinearProgressIndicator();
              return SettingNotice(
                status == KeyReadiness.ready
                    ? status.label
                    : '${status.label}. Check Access → SSH keys before connecting. You can still use a key from another device.',
                warning: status != KeyReadiness.ready,
              );
            },
          ),
      ]),
    if (product != null && (guideStep == null || guideStep == 3))
      _launchCard('', key: sections['settings'], [
        ExpansionTile(
          controller: settingsController,
          tilePadding: EdgeInsets.zero,
          maintainState: true,
          initiallyExpanded:
              guideStep == 3 ||
              cloning ||
              widget.proposal != null ||
              options.warning.isNotEmpty ||
              options.fields(product!).values.any((d) => d['optional'] != true),
          title: Text('Folders and app settings', style: strong),
          children: [
            Configuration(
              options,
              product!,
              api: widget.api,
              project: widget.project,
              workspace: widget.title,
              drives: drives,
              storage: storage,
              mounts: mountsAllowed,
              detail: editorDetail,
              key: ObjectKey(options),
            ),
          ],
        ),
      ]),
  ];
}
