part of 'main.dart';

class Configuration extends StatefulWidget {
  final Cloud api;
  final String? project;
  final String workspace;
  final JobOptions options;
  final Json product;
  final StorageSources? storage;
  final bool mounts;
  final InterfaceDetail detail;
  final Map<String, String> drives;
  const Configuration(
    this.options,
    this.product, {
    required this.api,
    required this.project,
    required this.workspace,
    this.drives = const {},
    this.storage,
    this.mounts = true,
    this.detail = InterfaceDetail.expert,
    super.key,
  });
  @override
  State<Configuration> createState() => _ConfigurationState();
}

class _ConfigurationState extends State<Configuration> {
  JobOptions get data => widget.options;
  Future<void> advanced() async {
    final result = await Navigator.push<_SettingsDraft>(
      context,
      MaterialPageRoute(builder: (_) => _AdvancedSettings(widget)),
    );
    if (!mounted || result == null) return;
    setState(() {
      data.values
        ..clear()
        ..addAll(result.parameters);
      data.resources
        ..clear()
        ..addAll(result.resources);
    });
  }

  Future<void> editMount([Json? previous]) async {
    final item = await Navigator.push<Json>(
      context,
      MaterialPageRoute(builder: (_) => _MountEditor(widget, previous)),
    );
    if (!mounted || item == null) return;
    setState(() {
      if (previous == null) {
        data.resources.add(item);
      } else if (item.isEmpty) {
        data.resources.remove(previous);
      } else {
        data.resources[data.resources.indexOf(previous)] = item;
      }
    });
  }

  Widget mount(Json item) {
    final path = item['path'] as String? ?? '';
    final parts = path.split('/');
    final drive = parts.length > 1 ? widget.drives[parts[1]] : null;
    final source = drive == null ? path : [drive, ...parts.skip(2)].join(' / ');
    final readOnly = item['readOnly'] == true;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: panel(
        Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(source, style: strong),
              if (widget.storage != null)
                Text('${widget.storage!.label(path)} · $path', style: small),
              Text(
                'In job → ${item["mountPath"] ?? "Provider default"}',
                style: small,
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      readOnly ? 'Read only' : 'Read & write',
                      style: TextStyle(
                        color: readOnly ? sea : amber,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => editMount(item),
                    child: const Text('Edit'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void updateBinding(VoidCallback action) => setState(action);
  Widget field(Json def, Json item) {
    final title = JobOptions.label(def), type = def['type'];
    final decoration = InputDecoration(
      labelText: title,
      suffixText: def['unitName'],
    );
    if (type == 'modules') return moduleControl(def, item);
    if (type == 'workflow') return workflowControl(def, item);
    if (JobOptions.bindings.containsKey(type)) {
      final id = item[type == 'peer' ? 'jobId' : 'id'];
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: Text(
          id == null || id == ''
              ? 'Choose compatible resource'
              : _describe([id, item['hostname'], item['ips']?.join(', ')]),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => chooseBinding(item, type, title),
      );
    }
    if (item['type'] == 'file') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _BrowsePath(widget, item, title, pickFile: type == 'input_file'),
          if (item['mountPath'] != null) _destinationField(item),
          _MountAccess(item),
        ],
      );
    }
    if (type == 'boolean') {
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        value: item['value'] == true,
        onChanged: (v) => setState(() => item['value'] = v),
      );
    }
    if (type == 'enumeration') {
      final choices = {
        for (final option in rows(def['options']))
          option['value'] as String: option['name'] as String,
      };
      return DropdownButtonFormField<String>(
        decoration: decoration,
        isExpanded: true,
        initialValue: choices.containsKey(item['value']) ? item['value'] : null,
        items: [
          for (final option in choices.entries)
            DropdownMenuItem(value: option.key, child: Text(option.value)),
        ],
        onChanged: (v) => item['value'] = v,
      );
    }
    if (!JobOptions.supported.contains(type)) {
      return ListTile(
        title: Text(title),
        subtitle: Text('$type · Edit in Advanced settings'),
        onTap: advanced,
      );
    }
    return TextFormField(
      key: ValueKey('option-${def["name"]}'),
      initialValue: '${item['value'] ?? ''}',
      onChanged: (v) => item['value'] = v,
      minLines: type == 'textarea' ? 3 : 1,
      maxLines: type == 'textarea' ? 8 : 1,
      decoration: decoration,
    );
  }

  Widget removable(Json item, Widget child, VoidCallback? remove) => Padding(
    key: ObjectKey(item),
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: child),
        if (remove != null)
          IconButton(
            tooltip: 'Remove',
            onPressed: () => setState(remove),
            icon: const Icon(Icons.remove_circle_outline),
          ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    for (final def in [
      ...data.common,
      ...rows(data.byProvider[widget.product['category']?['provider']]),
    ]) {
      if (def['type'] == 'workflow' && def['optional'] != true) {
        data.values.putIfAbsent(def['name'], () => JobOptions.initial(def));
      }
    }
    final fields = data.fields(widget.product);
    final optional = <String, Json>{};
    final controls = <Widget>[];
    for (final entry in fields.entries) {
      final def = entry.value, name = entry.key;
      if (def['optional'] == true && !data.values.containsKey(name)) {
        if (def['type'] == 'modules' && widget.detail.basic) continue;
        if (def['type'] == 'workflow' && !widget.detail.full) continue;
        if (JobOptions.supported.contains(def['type'])) optional[name] = def;
        continue;
      }
      if (!data.values.containsKey(name) &&
          !JobOptions.supported.contains(def['type'])) {
        controls.add(
          Text(
            '${JobOptions.label(def)} requires Advanced settings or the portal.',
          ),
        );
        continue;
      }
      final item = data.values.putIfAbsent(name, () => JobOptions.initial(def));
      controls.add(
        removable(
          item,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              field(def, item),
              if ((def['description'] ?? '').toString().trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    def['description'],
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
          def['optional'] == true
              ? () {
                  if (def['type'] == 'workflow') clearWorkflow(item);
                  data.values.remove(name);
                }
              : null,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading('Application settings'),
        if (data.creationNotice.isNotEmpty) SettingNotice(data.creationNotice),
        if (data.warning.isNotEmpty) Text(data.warning),
        if (controls.isEmpty) const Text('No application settings selected.'),
        ...controls,
        if (optional.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Add an optional setting',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in optional.entries)
                ActionChip(
                  avatar: const Icon(Icons.add, size: 16),
                  label: Text(JobOptions.label(e.value)),
                  onPressed: () => setState(
                    () => data.values[e.key] = JobOptions.initial(e.value),
                  ),
                ),
            ],
          ),
        ],
        const Divider(height: 28),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Folders · ${data.resources.where((v) => v["type"] == "file").length}',
              style: strong,
            ),
            TextButton.icon(
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('Add folder'),
              onPressed: widget.mounts ? () => editMount() : null,
            ),
          ],
        ),
        for (final item in data.resources)
          if (item['type'] == 'file')
            mount(item)
          else
            removable(
              item,
              ListTile(
                title: Text(JobOptions.label({'name': item['type']})),
                subtitle: const Text('Edit in Advanced settings'),
                onTap: advanced,
              ),
              () => data.resources.remove(item),
            ),
        if (data.resources.any(
          (v) => v['type'] == 'file' && v['readOnly'] != true,
        ))
          _launchNote(
            'Writable folders share changes with the original files.',
            warning: true,
          ),
        if (widget.detail.full) const Divider(height: 28),
        if (widget.detail.full)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Advanced settings', style: strong),
              TextButton.icon(
                icon: const Icon(Icons.code),
                label: const Text('Edit JSON'),
                onPressed: advanced,
              ),
            ],
          ),
      ],
    );
  }
}

class VisibleQueue extends StatefulWidget {
  final Cloud api;
  final String? project;
  final MachineKey? machine;
  final int nodes;
  final Json? current;
  const VisibleQueue({
    super.key,
    required this.api,
    required this.project,
    required this.machine,
    required this.nodes,
    this.current,
  });
  @override
  State<VisibleQueue> createState() => _VisibleQueueState();
}

class _VisibleQueueState extends State<VisibleQueue> {
  late Future<List<Json>> pending = load();
  Future<List<Json>> load() => widget.api.list(
    'jobs/browse',
    project: widget.project,
    query: const {'filterState': 'IN_QUEUE'},
  );
  @override
  Widget build(BuildContext context) => FutureBuilder<List<Json>>(
    future: pending,
    builder: (context, snapshot) {
      final waiting = snapshot.connectionState != ConnectionState.done;
      final depth = waiting || !snapshot.hasData
          ? null
          : QueueDepth.count(
              snapshot.data!,
              widget.machine,
              widget.nodes,
              current: widget.current,
            );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 20),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Visible workspace queue',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (widget.current != null)
                IconButton(
                  tooltip: 'Refresh queue',
                  onPressed: waiting
                      ? null
                      : () => setState(() {
                          pending = load();
                        }),
                  icon: const Icon(Icons.refresh),
                ),
            ],
          ),
          Text(
            waiting
                ? 'Checking queue…'
                : depth?.summary(
                        widget.nodes,
                        existing: widget.current != null,
                      ) ??
                      'Queue count unavailable.',
          ),
          Text(
            'Other workspaces are hidden. Priority and backfilling can change the start order.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      );
    },
  );
}

class DrivePath extends StatefulWidget {
  final Json item;
  final Map<String, String> drives;
  final String label;
  const DrivePath(this.item, this.drives, this.label, {super.key});
  @override
  State<DrivePath> createState() => _DrivePathState();
}

class _DrivePathState extends State<DrivePath> {
  late String path = widget.item['path'] ?? '';
  String? get drive =>
      path.startsWith('/') && path.length > 1 ? path.split('/')[1] : null;
  String get relative =>
      drive == null ? path : path.split('/').skip(2).join('/');
  void write(String? id, String suffix) {
    path = id == null
        ? suffix
        : '/$id${suffix.isEmpty ? "" : "/${suffix.replaceFirst(RegExp(r'^/+'), "")}"}';
    widget.item['path'] = path;
  }

  @override
  Widget build(BuildContext context) {
    final id = drive;
    final names = widget.drives;
    final known = names.containsKey(id);
    return Column(
      children: [
        if (names.isNotEmpty) ...[
          DropdownButtonFormField<String>(
            key: ValueKey((id, known)),
            isExpanded: true,
            initialValue: id,
            decoration: InputDecoration(labelText: '${widget.label} · Drive'),
            items: [
              if (id != null && !known)
                DropdownMenuItem(
                  value: id,
                  child: Text('Drive $id · name unavailable'),
                ),
              for (final e in names.entries)
                DropdownMenuItem(
                  value: e.key,
                  child: Text(
                    '${e.value}  ·  ${e.key}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) => setState(() => write(v, relative)),
          ),
          const SizedBox(height: 12),
        ],
        TextFormField(
          enabled: names.isEmpty || id != null,
          key: ValueKey(names.isEmpty ? 'absolute' : 'relative'),
          initialValue: names.isEmpty ? path : relative,
          onChanged: (value) => write(names.isEmpty ? null : drive, value),
          decoration: InputDecoration(
            labelText: names.isEmpty ? widget.label : 'Path within drive',
            hintText: names.isEmpty ? '/drive-id/folder' : 'folder/subfolder',
            helperText: names.isEmpty
                ? 'Drive names unavailable. Use the absolute UCloud path.'
                : 'Leave empty to mount the entire drive.',
          ),
        ),
      ],
    );
  }
}
