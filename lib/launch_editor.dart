part of 'main.dart';

extension _LaunchEditor on _LaunchState {
  List<Widget> discovery() => [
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
      const Text('Search by name or enter an exact app:version.', style: small),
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
        leading: const Icon(Icons.apps, color: blue),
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
    _launchCard('Resources', key: sections['resources'], [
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
    ]),
    if (product != null)
      _launchCard('', key: sections['settings'], [
        ExpansionTile(
          controller: settingsController,
          tilePadding: EdgeInsets.zero,
          maintainState: true,
          initiallyExpanded:
              cloning ||
              widget.proposal != null ||
              options.warning.isNotEmpty ||
              options.fields(product!).values.any((d) => d['optional'] != true),
          title: const Text('Folders and app settings', style: strong),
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
              key: ObjectKey(options),
            ),
          ],
        ),
      ]),
  ];
}
