part of 'main.dart';

class Configuration extends StatefulWidget {
  final JobOptions options;
  final Json product;
  final Map<String, String> drives;
  const Configuration(
    this.options,
    this.product, {
    this.drives = const {},
    super.key,
  });
  @override
  State<Configuration> createState() => _ConfigurationState();
}

class _ConfigurationState extends State<Configuration> {
  JobOptions get data => widget.options;
  void refresh() => setState(() {});
  Future<void> advanced() async {
    const pretty = JsonEncoder.withIndent('  ');
    var params = pretty.convert(data.values),
        resources = pretty.convert(data.resources);
    String? error;
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: const Text('Advanced settings'),
          content: SizedBox(
            width: 600,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  TextFormField(
                    initialValue: params,
                    onChanged: (v) => params = v,
                    minLines: 4,
                    maxLines: 10,
                    decoration: const InputDecoration(
                      labelText: 'Parameters (JSON)',
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    initialValue: resources,
                    onChanged: (v) => resources = v,
                    minLines: 3,
                    maxLines: 10,
                    decoration: const InputDecoration(
                      labelText: 'Resources (JSON)',
                    ),
                  ),
                  if (error != null)
                    Text(error!, style: const TextStyle(color: Colors.red)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                try {
                  final parsed = parseParameters(params);
                  final items = rows(jsonDecode(resources)).toList();
                  if (items.any((i) => i['type'] is! String)) {
                    throw const FormatException();
                  }
                  data.values
                    ..clear()
                    ..addAll(parsed);
                  data.resources
                    ..clear()
                    ..addAll(items);
                  Navigator.pop(c);
                  refresh();
                } catch (_) {
                  update(
                    () => error = 'Check the JSON object and array. Each entry needs a type.',
                  );
                }
              },
              child: const Text('Apply settings'),
            ),
          ],
        ),
      ),
    );
  }

  Widget pathField(Json item, String title) => Column(
    children: [
      DrivePath(item, widget.drives, title, key: ObjectKey(item)),
      if (item['mountPath']?.toString().isNotEmpty == true) ...[
        const SizedBox(height: 12),
        TextFormField(
          initialValue: item['mountPath'],
          onChanged: (v) => item['mountPath'] = v,
          decoration: const InputDecoration(
            labelText: 'Mount path inside the job',
          ),
        ),
      ],
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: item['readOnly'] == true,
        onChanged: (v) => setState(() => item['readOnly'] = v),
        title: const Text('Read only'),
        controlAffinity: ListTileControlAffinity.leading,
      ),
    ],
  );

  Widget field(Json def, Json item) {
    final title = JobOptions.label(def), type = def['type'];
    final decoration = InputDecoration(
      labelText: title,
      suffixText: def['unitName'],
    );
    if (item['type'] == 'file') return pathField(item, title);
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
    final fields = data.fields(widget.product);
    final optional = <String, Json>{};
    final controls = <Widget>[];
    for (final entry in fields.entries) {
      final def = entry.value, name = entry.key;
      if (def['optional'] == true && !data.values.containsKey(name)) {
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
          def['optional'] == true ? () => data.values.remove(name) : null,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading('Application settings'),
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
        heading('Folders and resources'),
        const Text('A writable mount shares changes with the original files.'),
        for (final item in data.resources)
          removable(
            item,
            item['type'] == 'file'
                ? pathField(item, 'Mounted folder')
                : ListTile(
                    title: Text(JobOptions.label({'name': item['type']})),
                    subtitle: const Text('Edit in Advanced settings'),
                    onTap: advanced,
                  ),
            () => data.resources.remove(item),
          ),
        Wrap(
          spacing: 12,
          children: [
            TextButton.icon(
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('Add folder'),
              onPressed: () => setState(
                () => data.resources.add({
                  'type': 'file',
                  'path': '',
                  'readOnly': true,
                }),
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.code),
              label: const Text('Advanced settings'),
              onPressed: advanced,
            ),
          ],
        ),
      ],
    );
  }
}

class MachinePicker extends StatefulWidget {
  final Cloud api;
  final String? project;
  final List<Json> products;
  final Json? selected;
  final String replicas;
  final ValueChanged<String> onNodes;
  final ValueChanged<Json?> onSelected;
  const MachinePicker({
    super.key,
    required this.api,
    required this.project,
    required this.products,
    required this.selected,
    required this.replicas,
    required this.onNodes,
    required this.onSelected,
  });
  @override
  State<MachinePicker> createState() => _MachinePickerState();
}

class _MachinePickerState extends State<MachinePicker> {
  Map<MachineKey, MachineStatus> statuses = {};
  Timer? timer;
  bool checking = false, failed = false;
  DateTime? checked;
  int revision = 0;
  late int? nodes = int.tryParse(widget.replicas);
  @override
  void initState() {
    super.initState();
    refresh();
    timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (ModalRoute.of(context)?.isCurrent == true) refresh();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> refresh() async {
    if (checking || widget.products.isEmpty) return;
    setState(() {
      revision++;
      checking = true;
      failed = false;
      statuses = {};
      checked = null;
    });
    try {
      final result = await MachineStatus.fetch(
        widget.api,
        widget.project,
        widget.products,
      );
      if (!mounted) return;
      statuses = result;
      checked = DateTime.now();
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  MachineStatus status(Json p) =>
      statuses[machineKey(p)] ?? const MachineStatus(Capacity.unknown);
  Color color(Capacity c) => switch (c) {
    Capacity.available => sea,
    Capacity.busy => const Color(0xff925000),
    Capacity.full || Capacity.maintenance => const Color(0xffa52b38),
    Capacity.unknown => const Color(0xff526377),
  };
  @override
  Widget build(BuildContext context) {
    final p = widget.selected;
    String group(Json option) {
      final key = machineKey(option);
      final model = option['gpuModel'];
      final mig = (option['fraction']?['denominator'] ?? 1) > 1;
      return '${key.$1} / ${key.$2}${model is String && model.isNotEmpty ? ' · $model' : ''}${mig ? ' · MIG' : ''}';
    }

    final families = widget.products.map(group).toSet().toList()..sort();
    final family = p == null ? null : group(p);
    final variants = widget.products
        .where((v) => family == null || group(v) == family)
        .toList();
    final gpus = family == null || !variants.any((v) => (v['gpu'] ?? 0) > 0)
        ? <int>[]
        : (variants.map((v) => (v['gpu'] ?? 0) as int).toSet().toList()
            ..sort());
    final sliced = (p?['fraction']?['denominator'] ?? 1) > 1;
    final report = p == null ? null : status(p);
    final checkedAt = checked == null
        ? ''
        : TimeOfDay.fromDateTime(checked!).format(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey(('family', family)),
          initialValue: family,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Machine type'),
          items: [
            for (final f in families)
              DropdownMenuItem(
                value: f,
                child: Text(f, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (f) {
            final choices = widget.products.where((v) => group(v) == f);
            final same = choices.where((v) => v['gpu'] == p?['gpu']);
            widget.onSelected(same.firstOrNull ?? choices.first);
          },
        ),
        if (gpus.isNotEmpty) ...[
          const SizedBox(height: 14),
          DropdownButtonFormField<int>(
            key: ValueKey(('gpu', family, p?['gpu'])),
            initialValue: p?['gpu'] ?? 0,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: sliced ? 'MIG slices per node' : 'GPUs per node',
            ),
            items: [
              for (final n in gpus)
                DropdownMenuItem(value: n, child: Text('$n')),
            ],
            onChanged: (n) => widget.onSelected(
              variants.firstWhere((v) => (v['gpu'] ?? 0) == n),
            ),
          ),
        ],
        const SizedBox(height: 14),
        DropdownButtonFormField<Json>(
          key: ObjectKey(p),
          initialValue: p,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Compute product'),
          items: [
            for (final option in variants)
              DropdownMenuItem(
                value: option,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        "${option['category']['provider']} / ${option['category']['name']} / ${option['name']}",
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      checking ? '…' : status(option).capacity.label,
                      style: TextStyle(
                        color: color(status(option).capacity),
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          onChanged: widget.onSelected,
        ),
        const SizedBox(height: 14),
        TextFormField(
          initialValue: widget.replicas,
          keyboardType: TextInputType.number,
          onChanged: (v) {
            widget.onNodes(v);
            setState(() => nodes = int.tryParse(v));
          },
          decoration: const InputDecoration(
            labelText: 'Number of nodes',
            hintText: '1',
          ),
        ),
        const SizedBox(height: 12),
        panel(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        checking
                            ? 'Checking availability…'
                            : failed
                            ? 'Availability check failed'
                            : report == null
                            ? 'Machine availability'
                            : '${report.capacity.label}  ·  ${p!['name']}',
                        style: TextStyle(
                          color: report == null ? navy : color(report.capacity),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (checked != null)
                      Text(
                        checkedAt,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    IconButton(
                      onPressed: checking ? null : refresh,
                      tooltip: 'Refresh availability',
                      icon: const Icon(Icons.refresh, size: 20),
                    ),
                  ],
                ),
                if (report != null && !checking) Text(report.guidance(nodes)),
                if (report == null && !checking)
                  const Text(
                    'Choose a machine to see the queue status and total resources.',
                  ),
                if (p != null && hardware(p, 1).isNotEmpty) ...[
                  const Divider(height: 20),
                  Text('Per node   ${hardware(p, 1)}'),
                  if ((nodes ?? 0) > 1)
                    Text(
                      'Total for $nodes nodes   ${hardware(p, nodes!)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                ],
                if (p != null && (nodes ?? 0) > 0)
                  VisibleQueue(
                    key: ValueKey(revision),
                    api: widget.api,
                    project: widget.project,
                    machine: machineKey(p),
                    nodes: nodes!,
                  ),
              ],
            ),
          ),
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
                      : () => setState(() => pending = load()),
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
