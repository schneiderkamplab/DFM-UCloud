part of 'main.dart';

Widget _launchNote(String text, {bool warning = false}) => Container(
  width: double.infinity,
  margin: const EdgeInsets.symmetric(vertical: 8),
  padding: const EdgeInsets.all(12),
  decoration: BoxDecoration(
    color: warning ? warningTint : selectionTint,
    borderRadius: BorderRadius.circular(10),
  ),
  child: Text(
    text,
    style: TextStyle(color: warning ? amber : navy, fontSize: 13, height: 1.4),
  ),
);

Widget _launchCard(
  String title,
  List<Widget> children, {
  Widget? action,
  Key? key,
}) => SettingsSection(title, children, action: action, key: key);

PreferredSizeWidget _launchBar(String title, String workspace, int step) =>
    AppBar(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title),
          Tooltip(
            message: workspace,
            child: Text(
              workspace,
              style: small,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(42),
        child: Row(
          children: [
            for (final (j, label) in [
              '1  App',
              '2  Configure',
              '3  Review',
            ].indexed)
              Expanded(
                child: Container(
                  alignment: Alignment.center,
                  height: 42,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        width: 3,
                        color: j < step
                            ? sea
                            : j == step
                            ? blue
                            : line,
                      ),
                    ),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: j == step
                          ? blue
                          : j < step
                          ? sea
                          : navy,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

Widget _launchBody(List<Widget> content, {Widget? summary, Key? scrollKey}) =>
    LayoutBuilder(
      builder: (context, size) {
        final wide = size.maxWidth >= 940 && summary != null;
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 1100 : 804),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    key: scrollKey,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: content,
                    ),
                  ),
                ),
                if (wide)
                  SizedBox(
                    width: 330,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(0, 14, 14, 16),
                      child: summary,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );

Widget _launchFooter(String text, Widget action, {bool warning = false}) =>
    Material(
      color: surfaceCard,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: LayoutBuilder(
            builder: (c, size) {
              final label = Text(
                text,
                maxLines: warning ? 6 : 3,
                overflow: TextOverflow.ellipsis,
                style: warning ? const TextStyle(color: Colors.red) : strong,
              );
              if (size.maxWidth < 340 ||
                  MediaQuery.textScalerOf(c).scale(14) > 18 ||
                  warning) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    label,
                    const SizedBox(height: 4),
                    Align(alignment: Alignment.centerRight, child: action),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: label),
                  const SizedBox(width: 8),
                  action,
                ],
              );
            },
          ),
        ),
      ),
    );

class _LaunchReview extends StatelessWidget {
  final String workspace, label, time, impact, openedFile, origin, warning;
  final String? host;
  final Json metadata, machine, values;
  final List<Json> attachments;
  final List<String> omitted;
  final int nodes;
  final bool ssh, agent;
  final StorageSources storage;
  const _LaunchReview({
    required this.storage,
    required this.workspace,
    required this.label,
    required this.metadata,
    required this.machine,
    required this.nodes,
    required this.time,
    required this.impact,
    required this.ssh,
    required this.host,
    required this.openedFile,
    required this.values,
    required this.attachments,
    required this.origin,
    required this.agent,
    required this.omitted,
    required this.warning,
  });
  String describe(Json entry) => entry['type'] == 'file'
      ? '${storage.label(entry["path"])} › ${entry["path"]} (${entry["readOnly"] == true ? "read only" : "writable"})${entry["mountPath"] == null ? "" : " → ${entry["mountPath"]}"}'
      : '${entry["value"] ?? entry["id"] ?? entry["type"]}';
  @override
  Widget build(BuildContext context) {
    Widget edit(String section) => TextButton(
      onPressed: () => Navigator.pop(context, section),
      child: const Text('Edit'),
    );
    final resources = [
      Text(_productLabel(machine), style: strong),
      Text('$nodes node(s) · $time'),
      Text(hardware(machine, nodes)),
      _launchNote(impact),
      Text('Start time depends on the queue.', style: small),
    ];
    return Scaffold(
      appBar: _launchBar('Review launch', workspace, 2),
      body: _launchBody(
        [
          if (agent) _launchNote('Approve agent job “$label”?', warning: true),
          _launchCard(label, [
            Text('Run and charge to · $workspace'),
            if (attachments.any((a) => a['readOnly'] == true))
              Text(
                'Requested read only. The provider may use your drive permissions instead.',
                style: small,
              ),
            Text(
              '${metadata["name"]} · ${metadata["version"] ?? "Default version"}',
            ),
            if (origin.isNotEmpty) Text(origin),
          ], action: edit('job')),
          _launchCard('Resources', resources, action: edit('resources')),
          _launchCard('Access', [
            Text('SSH ${ssh ? "on" : "off"}'),
            if (host != null) Text('Hostname · $host'),
            if (openedFile.isNotEmpty) ...[
              Text('Open file · $openedFile'),
              Text(storage.label(openedFile), style: small),
              if (ArchiveTarget.fromSpec({
                    'application': metadata,
                    'openedFile': openedFile,
                    'parameters': values,
                  })
                  case final target?) ...[
                Text(
                  '${target.expected} · ${target.destination}',
                  style: strong,
                ),
                _launchNote(target.destinationNote, warning: target.extracting),
              ],
            ],
          ], action: edit('job')),
          _launchCard('Folders and app settings', [
            if (omitted.isNotEmpty)
              _launchNote(
                'Excluded bindings: ${omitted.join(", ")}',
                warning: true,
              ),
            if (warning.isNotEmpty) _launchNote(warning, warning: true),
            if (values.isEmpty && attachments.isEmpty)
              const Text('No additional settings or mounts.'),
            for (final e in values.entries)
              Text('${e.key} · ${describe(e.value)}'),
            if (attachments.any(
              (item) => item['type'] == 'file' && item['mountPath'] == null,
            ))
              Text(
                'Default folder location · /work on providers using the standard layout',
                style: small,
              ),
            for (final item in attachments)
              Text(
                '${item["type"] == "file" ? "Mount" : item["type"]} · ${describe(item)}',
              ),
          ], action: edit('settings')),
        ],
        summary: _launchCard('Current request', [
          Text(workspace),
          Text(label),
          const Divider(),
          ...resources,
        ]),
      ),
      bottomNavigationBar: _launchFooter(
        'New job · Uses the allocation in $workspace',
        Wrap(
          children: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'start'),
              child: const Text('Start job'),
            ),
          ],
        ),
      ),
    );
  }
}
