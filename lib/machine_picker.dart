part of 'main.dart';

String _productLabel(Json p) =>
    [machineKey(p).$1, machineKey(p).$2, machineKey(p).$3].join(' / ');

class MachinePicker extends StatefulWidget {
  final Cloud api;
  final String? project;
  final List<Json> products;
  final Json? selected;
  final String replicas;
  final String workspace;
  final String Function(Json)? impact;
  final Widget? duration;
  final ValueChanged<String> onNodes;
  final ValueChanged<Json?> onSelected;
  const MachinePicker({
    super.key,
    required this.api,
    required this.project,
    required this.products,
    required this.selected,
    required this.replicas,
    this.workspace = 'Workspace',
    this.duration,
    this.impact,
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
  Future<void> compare() async {
    if (!checking &&
        (checked == null ||
            DateTime.now().difference(checked!) >=
                const Duration(minutes: 1))) {
      await refresh();
    }
    if (!mounted) return;
    final choice = await Navigator.push<Json>(
      context,
      MaterialPageRoute(
        builder: (_) => _CompareMachines(widget, statuses, checked),
      ),
    );
    if (mounted && choice != null) widget.onSelected(choice);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.selected;
    final report = p == null ? null : status(p);
    final checkedAt = checked == null
        ? ''
        : TimeOfDay.fromDateTime(checked!).format(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                p == null ? 'Choose a machine' : _productLabel(p),
                style: strong,
              ),
            ),
            TextButton(
              onPressed: widget.products.isEmpty || checking ? null : compare,
              child: const Text('Compare machines'),
            ),
          ],
        ),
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
        if (widget.duration != null) widget.duration!,
        if (p != null && (nodes ?? 0) > 0)
          _launchNote(
            [
              hardware(p, nodes!),
              if (widget.impact != null) widget.impact!(p),
            ].where((s) => s.isNotEmpty).join('\n'),
          ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(
            failed
                ? "Availability check failed"
                : checking
                ? "Checking availability…"
                : report == null
                ? "Availability"
                : "${report.capacity.label} · Queue details",
          ),
          initiallyExpanded: false,
          children: [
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
                              ? 'Retry availability check'
                              : report == null
                              ? 'Machine availability'
                              : '${report.capacity.label}  ·  ${p!['name']}',
                          style: TextStyle(
                            color: report == null
                                ? navy
                                : color(report.capacity),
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
          ],
        ),
      ],
    );
  }
}

class _CompareMachines extends StatefulWidget {
  final MachinePicker picker;
  final Map<MachineKey, MachineStatus> statuses;
  final DateTime? checked;
  const _CompareMachines(this.picker, this.statuses, this.checked);
  @override
  State<_CompareMachines> createState() => _CompareMachinesState();
}

class _CompareMachinesState extends State<_CompareMachines> {
  late Json? choice = widget.picker.selected;
  String? provider;
  int filter = 0;
  String query = '';
  @override
  Widget build(BuildContext context) {
    final picker = widget.picker;
    final nodes = int.tryParse(picker.replicas) ?? 0;
    final providers = picker.products.map((p) => machineKey(p).$1).toSet();
    final products = picker.products.where((p) {
      final gpu = (p['gpu'] ?? 0) > 0;
      return (provider == null || machineKey(p).$1 == provider) &&
          (filter == 0 || gpu == (filter == 2)) &&
          '${_productLabel(p)} ${hardware(p, 1)}'.toLowerCase().contains(query);
    }).toList();
    final p = choice;
    final status = p == null ? null : widget.statuses[machineKey(p)];
    final details = p == null
        ? null
        : _launchCard(p['name'], [
            if (nodes > 0)
              Text('Total for $nodes node(s) · ${hardware(p, nodes)}'),
            if (picker.impact != null) _launchNote(picker.impact!(p)),
            Text(
              status?.guidance(nodes) ??
                  'Capacity unknown. Start time is not guaranteed.',
            ),
            if (nodes > 0)
              VisibleQueue(
                key: ValueKey(machineKey(p)),
                api: picker.api,
                project: picker.project,
                machine: machineKey(p),
                nodes: nodes,
              ),
          ]);
    final wide = MediaQuery.sizeOf(context).width >= 940;
    return Scaffold(
      appBar: _launchBar('Compare machines', picker.workspace, 1),
      body: _launchBody([
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            labelText: 'Provider, machine or GPU model',
          ),
          onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
        ),
        if (providers.length > 1)
          DropdownButton<String>(
            isExpanded: true,
            value: provider,
            hint: const Text('All providers'),
            items: [
              const DropdownMenuItem(value: null, child: Text('All providers')),
              for (final v in providers)
                DropdownMenuItem(value: v, child: Text(v)),
            ],
            onChanged: (v) => setState(() => provider = v),
          ),
        Wrap(
          spacing: 6,
          children: [
            for (final (j, label) in ['All', 'CPU only', 'GPU'].indexed)
              ChoiceChip(
                showCheckmark: false,
                label: Text(label),
                selected: filter == j,
                onSelected: (_) => setState(() => filter = j),
              ),
          ],
        ),
        Text(
          'Hardware per node · ${widget.checked == null ? "Capacity unknown" : "Checked ${TimeOfDay.fromDateTime(widget.checked!).format(context)}"}',
          style: small,
        ),
        const SizedBox(height: 8),
        if (products.isEmpty)
          const Text('No matching machines. Try another filter.'),
        for (final option in products) ...[
          panel(
            ListTile(
              selected: choice == option,
              selectedTileColor: const Color(0xffeaf2fe),
              contentPadding: const EdgeInsets.symmetric(horizontal: 10),
              horizontalTitleGap: 8,
              leading: Icon(
                choice == option ? Icons.check_circle : Icons.circle_outlined,
                size: 20,
              ),
              title: Text(_productLabel(option), style: strong),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(hardware(option, 1)),
                  Text(
                    (widget.statuses[machineKey(option)]?.capacity ??
                            Capacity.unknown)
                        .label,
                    style: strong,
                  ),
                  if (picker.impact != null)
                    Text(picker.impact!(option), style: small),
                ],
              ),
              onTap: () => setState(() => choice = option),
            ),
          ),
          const SizedBox(height: 8),
          if (!wide && option == choice && details != null) details,
        ],
      ], summary: details),
      bottomNavigationBar: _launchFooter(
        p == null
            ? 'Select a machine'
            : '${p["name"]} · ${picker.replicas} node(s)',
        FilledButton(
          onPressed: p == null || !products.contains(p)
              ? null
              : () => Navigator.pop(context, p),
          child: const Text('Use machine'),
        ),
      ),
    );
  }
}
