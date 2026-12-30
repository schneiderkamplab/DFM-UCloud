part of 'main.dart';

class _FlowHeading extends StatelessWidget {
  const _FlowHeading(this.step, this.labels, this.hint, {this.exit});
  final int step;
  final List<String> labels;
  final String hint;
  final VoidCallback? exit;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Step ${step + 1} of ${labels.length} · ${labels[step]}',
                style: strong,
              ),
            ),
            if (exit != null)
              OutlinedButton(onPressed: exit, child: const Text('Full editor')),
          ],
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: (step + 1) / labels.length),
        const SizedBox(height: 10),
        Text(hint, style: small),
      ],
    ),
  );
}

extension _GuidedGrant on _HomeState {
  Future<void> guidedGrant() async {
    final scope = project, owner = api.user, source = api;
    bool valid() =>
        mounted &&
        source == api &&
        api.user == owner &&
        !api.closed &&
        project == scope;
    final recipient = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('Guided application'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _FlowHeading(
                0,
                _grantSteps,
                scope == null ? 'Choose who should receive the resources.' : 'To apply for another project, switch workspaces before starting.',
              ),
              ListTile(
                leading: const Icon(Icons.workspaces_outline),
                title: Text(title),
                subtitle: const Text('Current workspace'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(c, false),
              ),
              if (scope == null)
                ListTile(
                  leading: const Icon(Icons.create_new_folder_outlined),
                  title: const Text('New project'),
                  subtitle: const Text(
                    'Request a project as part of this application.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(c, true),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (!mounted || !valid() || recipient == null) return;
    final name = recipient
        ? await _input(
            context,
            'Apply for a new project',
            'Project name',
            action: 'Continue',
          )
        : null;
    if (!valid() || recipient && name == null) return;
    applyForResources(scope, guided: true, newProject: name);
  }
}

const _grantSteps = [
  'Recipient',
  'Grant givers',
  'Period and amounts',
  'Provider questions',
];
const _jobSteps = [
  'Workspace and app',
  'Machine and runtime',
  'Job and SSH',
  'Folders and settings',
];

const _fileSteps = [
  'Source and operation',
  'Destination',
  'Permissions and conflicts',
];

extension _GuidedTransfer on _DrivesState {
  Future<void> guidedTransfer() async {
    final ids = selected.keys.toList(), ticket = rev, owner = api.user;
    final original = path;
    bool valid() =>
        mounted &&
        active &&
        !home.busy &&
        owner == api.user &&
        ticket == rev &&
        path == original &&
        selected.length == ids.length &&
        ids.every(selected.containsKey);
    if (!valid() || ids.isEmpty) return;
    final items = listed.where((e) => ids.contains(entryPath(e))).toList();
    final folders =
        items.length == ids.length &&
        items.every((e) => e['status']?['type'] == 'DIRECTORY');
    final action = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Guided transfer'),
        scrollable: true,
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _FlowHeading(
                0,
                _fileSteps,
                'From ${home.title} · ${ids.length} selected',
              ),
              for (final id in ids) Text(id, style: small),
              const Divider(),
              for (final (label, hint) in [
                (
                  'Copy to folder',
                  'Keep originals. Choose a folder in this or another workspace on the same provider.',
                ),
                if (selected.values.every((v) => v))
                  (
                    'Move to folder',
                    'Remove originals after moving them on the same provider.',
                  ),
                if (folders)
                  (
                    'Transfer to provider',
                    'Copy folders to a different provider in the background. Originals stay in place.',
                  ),
              ])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(label),
                  subtitle: Text(hint),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(c, label),
                ),
              if (!folders)
                const Text('For a different provider, select folders only.'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (action == null || !valid()) return;
    final transfer = action == 'Transfer to provider';
    final storage = StorageSources(api, scope, home.title, false);
    var retry = true;
    while (retry) {
      if (!mounted || !valid()) return;
      retry = false;
      final folder = await _pickStorageFile(
        context,
        storage,
        folder: true,
        transfer: transfer,
        guided: true,
        sourceProvider: items.isEmpty ? null : _provider(items.first),
        showMembers: m.showMembers ?? true,
      );
      if (!valid() || folder == null) return;
      final dest = storage.scope(folder);
      await reviewFiles(
        action,
        ids,
        folder,
        transfer: transfer,
        to: dest.isEmpty ? null : dest,
        destinationLabel: storage.label(folder),
        chooseAgain: () {
          retry = true;
        },
      );
    }
  }

  Future<bool?> checkTransfer(
    List<FileReview> reviews,
    Map<String, FileDecision> choices,
    String label, {
    String? error,
  }) {
    final conflicts = reviews.where((r) => r.collision).toList();
    return showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, rebuild) => AlertDialog(
          scrollable: true,
          title: const Text('Check transfer'),
          content: SizedBox(
            width: 470,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _FlowHeading(2, _fileSteps, label),
                if (error != null)
                  SettingNotice(error, warning: true)
                else ...[
                  Text(
                    'Writable destination · ${reviews.first.destinationProvider}',
                    style: strong,
                  ),
                  Text(
                    conflicts.isEmpty
                        ? 'No name conflicts.'
                        : 'Choose what happens for each matching name.',
                  ),
                  for (final r in conflicts) ...[
                    const Divider(),
                    Text(r.plan.target, style: strong),
                    for (final (value, title) in [
                      if (!r.plan.transfer)
                        (
                          FileDecision.keepBoth,
                          'Keep both · rename incoming item',
                        ),
                      if (r.canReplace)
                        (
                          FileDecision.replace,
                          'Replace existing file permanently',
                        ),
                      (FileDecision.skip, 'Skip this item'),
                    ])
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          choices[r.plan.source] == value
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                        ),
                        title: Text(title),
                        selected: choices[r.plan.source] == value,
                        onTap: () =>
                            rebuild(() => choices[r.plan.source] = value),
                      ),
                  ],
                  if (choices.isNotEmpty &&
                      choices.length == reviews.length &&
                      choices.values.every((d) => d == FileDecision.skip))
                    const Text(
                      'All items skipped. Choose a different destination or cancel.',
                    ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Change destination'),
            ),
            if (error == null)
              FilledButton(
                onPressed:
                    choices.length == reviews.length &&
                        choices.values.any((d) => d != FileDecision.skip)
                    ? () => Navigator.pop(c, true)
                    : null,
                child: const Text('Review transfer'),
              ),
          ],
        ),
      ),
    );
  }
}
