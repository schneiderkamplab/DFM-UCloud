part of 'main.dart';

class SharingOptions extends StatefulWidget {
  final String title;
  final bool demo;
  final Map<String, String> choices;
  final String current;
  const SharingOptions(
    this.title,
    this.demo, {
    this.choices = const {},
    this.current = personalId,
    super.key,
  });
  @override
  State<SharingOptions> createState() => _SharingOptionsState();
}

typedef SharingChoice = ({
  Duration? lifetime,
  bool details,
  bool launches,
  bool stops,
  Map<String, String> workspaces,
});

class _SharingOptionsState extends State<SharingOptions> {
  late final permitted = <String>{widget.current};
  Map<String, String> get options => {
    widget.current: widget.title,
    ...widget.choices,
  };
  int choice = 30;
  String custom = '90', filter = '';
  bool details = false, launches = false, stops = false;
  static const choices = {
    15: '15 minutes',
    30: '30 minutes',
    60: '1 hour',
    240: '4 hours',
    480: '8 hours',
    1440: '24 hours',
    -1: 'Custom duration',
    0: 'Until I turn it off',
  };
  @override
  Widget build(BuildContext context) {
    final minutes = choice == -1 ? int.tryParse(custom) : choice;
    final valid =
        choice == 0 || minutes != null && minutes > 0 && minutes <= 525600;
    return AlertDialog(
      title: const Text('Enable local MCP?'),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 470,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Local clients with the key can read active job IDs, app names, states and allocations and check machines in the workspaces you select.',
              ),
              const SizedBox(height: 12),
              Text(
                'Shared workspaces (${permitted.length})',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              if (options.length > 5) ...[
                const SizedBox(height: 8),
                TextField(
                  decoration: const InputDecoration(
                    hintText: 'Find workspace',
                    prefixIcon: Icon(Icons.search, size: 18),
                  ),
                  onChanged: (v) =>
                      setState(() => filter = v.trim().toLowerCase()),
                ),
                const SizedBox(height: 6),
              ],
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: ListView(
                  shrinkWrap: true,
                  primary: false,
                  children: [
                    for (final entry in options.entries.where(
                      (e) =>
                          e.value.toLowerCase().contains(filter) ||
                          e.key.toLowerCase().contains(filter),
                    ))
                      CheckboxListTile(
                        key: ValueKey('share-${entry.key}'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(entry.value),
                        subtitle: Text(
                          entry.key == widget.current
                              ? 'Current · ${entry.key}'
                              : entry.key,
                        ),
                        value: permitted.contains(entry.key),
                        onChanged: (v) => setState(() {
                          if (v == true) {
                            permitted.add(entry.key);
                          } else {
                            permitted.remove(entry.key);
                          }
                        }),
                      ),
                  ],
                ),
              ),
              if (permitted.isNotEmpty)
                Text(
                  permitted.map((id) => options[id]).join('  ·  '),
                  style: small,
                ),
              if (permitted.isEmpty)
                const Text('Choose at least one workspace.'),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                initialValue: choice,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Sharing duration',
                ),
                items: [
                  for (final option in choices.entries)
                    DropdownMenuItem(
                      value: option.key,
                      child: Text(option.value),
                    ),
                ],
                onChanged: (v) => setState(() => choice = v!),
              ),
              if (choice == -1) ...[
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: custom,
                  keyboardType: TextInputType.number,
                  onChanged: (v) => setState(() => custom = v),
                  decoration: InputDecoration(
                    labelText: 'Minutes',
                    errorText: valid ? null : 'Enter 1 to 525600 minutes.',
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                choice != 0
                    ? 'Access also ends when you sign out or quit.'
                    : widget.demo || !Platform.isMacOS
                    ? 'No timer. This session ends when you sign out or quit.'
                    : 'No expiry. Keychain saves the key, port and permissions. Sharing resumes on reopen for this account and the checked workspaces. Signing out pauses access. Stop access deletes the saved key.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Share job details'),
                subtitle: const Text(
                  'Includes job names, hardware, times, ports, SSH endpoints, public IPs and firewall rules.',
                ),
                value: details,
                onChanged: (v) => setState(() => details = v!),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow start and clone requests'),
                subtitle: const Text(
                  'Review each proposed job here. Only your confirmation can spend allocation or mount files.',
                ),
                value: launches,
                onChanged: (v) => setState(() => launches = v!),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow stop requests'),
                subtitle: const Text(
                  'Confirm each job ID here before ending a run or cancelling a queued job.',
                ),
                value: stops,
                onChanged: (v) => setState(() => stops = v!),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: valid && permitted.isNotEmpty
              ? () => Navigator.pop<SharingChoice>(context, (
                  lifetime: choice == 0 ? null : Duration(minutes: minutes!),
                  details: details,
                  launches: launches,
                  stops: stops,
                  workspaces: {
                    for (final e in options.entries)
                      if (permitted.contains(e.key)) e.key: e.value,
                  },
                ))
              : null,
          child: const Text('Confirm'),
        ),
      ],
    );
  }
}
