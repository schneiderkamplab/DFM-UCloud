part of 'main.dart';

extension _HomeScans on _HomeState {
  void startRescan(
    Map<String?, String> spaces, {
    Map<String, String>? target,
    bool members = false,
  }) {
    final client = api, account = client.user;
    bool allowed(String? id) =>
        mounted &&
        client == api &&
        !client.closed &&
        client.user == account &&
        workspaceNames.containsKey(id);
    unawaited(
      rescans.start(
        spaces: spaces,
        allowed: allowed,
        roots: (id, current) async {
          final store = _views
              .putIfAbsent(id, _WorkspaceView.new)
              .drives
              .estimates;
          if (!client.demo) await store.restore(client.origin, account, id);
          if (!current()) throw StateError('Unavailable');
          if (target != null) return target;
          final storage = StorageSources(client, id, spaces[id]!, false);
          final key = id ?? '';
          await storage.read(
            key,
            details: true,
            showMembers: members || id == null,
          );
          return {
            for (final drive in storage.listings[key]!.values)
              if (id == null || members || !_memberDrive(drive))
                '/${drive["id"]}': _specName(drive),
          };
        },
        read: (id, dir, next) => _readFolder(
          client,
          id,
          dir,
          next,
          hidden: true,
          requireComplete: true,
        ),
        publish: (id, path, totals, time) {
          final store = _views
              .putIfAbsent(id, _WorkspaceView.new)
              .drives
              .estimates;
          store.accept(path, totals, time);
          final panel = drivePanel;
          if (panel != null &&
              panel.active &&
              panel.scope == id &&
              panel.mode == 0) {
            panel.orderFiles();
            panel.refreshProgress();
          }
          return store.save();
        },
      ),
    );
  }

  Widget withScans({required Widget child}) => SafeArea(
    child: Column(
      children: [
        Expanded(child: child),
        ListenableBuilder(
          listenable: rescans,
          builder: (context, _) {
            if (rescans.title.isEmpty) return const SizedBox.shrink();
            final colors = Theme.of(context).colorScheme;
            final issues = rescans.issues.toList();
            return Material(
              color: colors.surfaceContainerHigh,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (rescans.running)
                    const LinearProgressIndicator(
                      minHeight: 3,
                      semanticsLabel: 'Storage scan in progress',
                    ),
                  Padding(
                    padding: const EdgeInsets.only(
                      left: 14,
                      top: 4,
                      bottom: 4,
                      right: 4,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                rescans.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              Text(
                                rescans.detail,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        if (issues.isNotEmpty && !rescans.running)
                          TextButton(
                            onPressed: () => showDialog<void>(
                              context: context,
                              builder: (c) => AlertDialog(
                                title: const Text('Scan issues'),
                                content: SizedBox(
                                  width: 420,
                                  child: ListView.builder(
                                    shrinkWrap: true,
                                    itemCount: issues.length,
                                    itemBuilder: (_, i) =>
                                        ListTile(title: Text(issues[i])),
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(c),
                                    child: const Text('Close'),
                                  ),
                                ],
                              ),
                            ),
                            child: Text('Issues (${issues.length})'),
                          ),
                        if (rescans.running)
                          TextButton(
                            onPressed: rescans.cancel,
                            child: const Text('Cancel scan'),
                          )
                        else
                          IconButton(
                            tooltip: 'Dismiss scan result',
                            onPressed: rescans.dismiss,
                            icon: const Icon(Icons.close),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    ),
  );
}

extension _RescanActions on _DrivesState {
  bool get scanBusy {
    if (!home.rescans.running) return false;
    notice(
      context,
      'A size scan is running. Wait for it to finish or cancel it first.',
    );
    return true;
  }

  Future<void> rescan(String name, String id) async {
    if (scanBusy) return;
    if (await confirm(
          context,
          'Rescan size?',
          'Read every folder in $name, including hidden files and accessible Trash. You can navigate elsewhere while it runs. Large scans may take time and use mobile data.',
        ) &&
        active) {
      home.startRescan({scope: home.title}, target: {id: name});
    }
  }

  Future<void> rescanDrives() async {
    if (scanBusy) return;
    final spaces = Map<String?, String>.of(home.workspaceNames);
    var all = false, members = scope != null && m.showMembers != false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: const Text('Rescan drive sizes'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RadioGroup<bool>(
                groupValue: all,
                onChanged: (value) => update(() => all = value ?? false),
                child: Column(
                  children: [
                    RadioListTile<bool>(
                      contentPadding: EdgeInsets.zero,
                      value: false,
                      title: const Text('This workspace'),
                      subtitle: Text(home.title),
                    ),
                    if (spaces.length > 1)
                      RadioListTile<bool>(
                        contentPadding: EdgeInsets.zero,
                        value: true,
                        title: Text(
                          'All connected workspaces (${spaces.length})',
                        ),
                      ),
                  ],
                ),
              ),
              if (all || scope != null)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: members,
                  onChanged: (v) => update(() => members = v ?? false),
                  title: const Text('Include member drives'),
                ),
              const Text(
                'Reads accessible drives one at a time, including hidden files and Trash. Large scans can take time and use mobile data. Keep the app open. You can navigate or cancel anytime.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Start scan'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true && active) {
      home.startRescan(all ? spaces : {scope: home.title}, members: members);
    }
  }
}
