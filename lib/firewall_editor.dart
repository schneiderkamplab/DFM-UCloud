part of 'main.dart';

String _portsLabel(Iterable<Json> rules) => rules
    .map(
      (p) =>
          '${p["protocol"]} ${p["start"]}${p["end"] == p["start"] ? "" : "-${p["end"]}"}',
    )
    .join('\n');

Future<List<Json>?> _choosePorts(
  BuildContext context, {
  List<Json>? existing,
}) => showDialog<List<Json>>(
  context: context,
  builder: (_) => _PortEditor(existing),
);

class _PortEditor extends StatefulWidget {
  final List<Json>? existing;
  const _PortEditor(this.existing);

  @override
  State<_PortEditor> createState() => _PortEditorState();
}

class _PortEditorState extends State<_PortEditor> {
  late final rules = [...?widget.existing];
  final start = TextEditingController(), end = TextEditingController();
  String protocol = 'TCP';
  String? error;

  @override
  void dispose() {
    start.dispose();
    end.dispose();
    super.dispose();
  }

  void apply({required bool finish}) {
    final a = start.text.trim(), b = end.text.trim();
    try {
      final next = parseFirewall(
        [
          if (rules.isNotEmpty) _portsLabel(rules),
          if (a.isNotEmpty || b.isNotEmpty || !finish)
            '$protocol $a${b.isEmpty ? "" : "-$b"}',
        ].join('\n'),
      );
      if (widget.existing == null && next.isEmpty) {
        throw Problem('Add at least one port for this address.');
      }
      if (finish) {
        Navigator.pop(context, next);
      } else {
        setState(() {
          FocusScope.of(context).unfocus();
          rules
            ..clear()
            ..addAll(next);
          start.clear();
          end.clear();
          error = null;
        });
      }
    } on Problem catch (e) {
      setState(() => error = e.text);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Public IP firewall'),
    content: SizedBox(
      width: 390,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.existing == null
                ? 'Allow only the incoming ports this job needs. UCloud SSH access does not require a public IP.'
                : 'Remove all rules to close incoming ports.',
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final entry in const {
                'SSH': 22,
                'HTTPS': 443,
                'HTTP': 80,
              }.entries)
                ActionChip(
                  label: Text('${entry.key} · ${entry.value}'),
                  onPressed:
                      rules.any(
                        (rule) =>
                            rule['protocol'] == 'TCP' &&
                            rule['start'] <= entry.value &&
                            rule['end'] >= entry.value,
                      )
                      ? null
                      : () => setState(() {
                          rules.add({
                            'protocol': 'TCP',
                            'start': entry.value,
                            'end': entry.value,
                          });
                          error = null;
                        }),
                ),
            ],
          ),
          for (final rule in rules)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_portsLabel([rule])),
              trailing: IconButton(
                tooltip: 'Remove ${_portsLabel([rule])}',
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => setState(() {
                  rules.remove(rule);
                  error = null;
                }),
              ),
            ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: [
              for (final p in ['TCP', 'UDP'])
                ButtonSegment(value: p, label: Text(p)),
            ],
            selected: {protocol},
            onSelectionChanged: (v) => setState(() {
              protocol = v.single;
              error = null;
            }),
          ),
          const SizedBox(height: 12),
          Wrap(
            key: const ValueKey('port-inputs'),
            spacing: 8,
            runSpacing: 10,
            children: [
              for (final controller in [start, end])
                SizedBox(
                  width: 160,
                  child: TextField(
                    controller: controller,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: controller == start
                          ? 'First port'
                          : 'Last (optional)',
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) {
                      if (error != null) setState(() => error = null);
                    },
                  ),
                ),
            ],
          ),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Add rule'),
            onPressed: () => apply(finish: false),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => apply(finish: true),
        child: const Text('Review rules'),
      ),
    ],
  );
}
