part of 'main.dart';

extension _Navigation on _HomeState {
  Future<void> switchWorkspace(VoidCallback closeMenu) async {
    final current = project ?? '';
    final spaces = <String, String>{
      if (api.personalAvailable) '': 'My workspace',
      for (final p in projects) p['id']: p['specification']['title'],
    };
    final id = await _workspacePicker(
      context,
      spaces,
      current,
      'Switch workspace',
    );
    if (!mounted || id == null || busy || starting) return;
    final name = id.isEmpty
        ? (api.personalAvailable ? 'My workspace' : null)
        : projects
              .where((p) => p['id'] == id)
              .firstOrNull?['specification']['title'];
    if (name == null) return;
    closeMenu();
    goSpace(
      id.isEmpty ? null : id,
      name,
      tab == 3
          ? (_views[id.isEmpty ? null : id]?.tab ?? 0)
          : id.isEmpty && tab == 2
          ? 0
          : tab,
    );
  }

  Future<void> accountMenu() async {
    final action = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('Account'),
        content: SizedBox(
          width: 400,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsSection(api.user, [
                SettingDetail(
                  'Access',
                  api.demo
                      ? 'Demo'
                      : api is PlatformCloud
                      ? 'Workspace tokens'
                      : 'Browser sign-in',
                ),
                SettingDetail('Workspace', title),
                if (project != null && status['myRole'] != null)
                  SettingDetail('Role', _roleName(status['myRole'])),
              ]),
              const _AppearancePicker(),
              if (!api.demo && widget.connectTokens != null)
                ListTile(
                  leading: const Icon(Icons.key),
                  title: const Text('API tokens'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(c, 'tokens'),
                ),
              if (!api.demo)
                const SettingNotice(
                  'Signing out clears the current sign-in on this device. SSH keys and saved drafts stay on this device. Reopen an editor to discard its draft. Running jobs continue.',
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Close'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, 'out'),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (!mounted || busy || starting) return;
    if (action == 'tokens') widget.connectTokens?.call();
    if (action == 'out') {
      revoke();
      widget.logout();
    }
  }
}

Future<String?> _workspacePicker(
  BuildContext context,
  Map<String, String> spaces,
  String current,
  String heading, {
  String note = 'Current workspace',
}) {
  var query = '';
  return showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, update) {
        final matches =
            [
                  if (spaces.containsKey(current)) current,
                  ...spaces.keys.where((id) => id != current),
                ]
                .where(
                  (id) => '${spaces[id]} $id'.toLowerCase().contains(query),
                )
                .toList();
        return AlertDialog(
          title: Text(heading),
          content: SizedBox(
            width: 430,
            height: 400,
            child: Column(
              children: [
                TextField(
                  decoration: const InputDecoration(
                    hintText: 'Find a workspace',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (v) =>
                      update(() => query = v.trim().toLowerCase()),
                ),
                if (matches.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: Text('No matching workspaces'),
                  ),
                Expanded(
                  child: ListView.builder(
                    itemCount: matches.length,
                    itemBuilder: (_, i) {
                      final id = matches[i];
                      return ListTile(
                        selected: id == current,
                        title: Text(spaces[id]!),
                        subtitle: id == current ? Text(note) : Text(id),
                        trailing: Icon(
                          id == current ? Icons.check : Icons.chevron_right,
                        ),
                        onTap: () => Navigator.pop(c, id),
                      );
                    },
                  ),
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
        );
      },
    ),
  );
}
