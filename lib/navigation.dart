part of 'main.dart';

extension _Navigation on _HomeState {
  Future<void> switchWorkspace(
    VoidCallback closeMenu, {
    bool keepHub = false,
    bool forJobs = false,
    bool keepSection = false,
  }) async {
    if (panelBusy) return;
    const all = ':all-workspaces:';
    final current = forJobs && allJobs ? all : project ?? '';
    final spaces = <String, String>{
      if (forJobs && workspaceCount > 1) all: 'All workspaces',
      for (final entry in workspaceNames.entries) entry.key ?? '': entry.value,
    };
    final id = await _workspacePicker(
      context,
      spaces,
      current,
      'Switch workspace',
    );
    if (!mounted || id == null || busy || starting) return;
    if (forJobs && id == all) {
      if (!allJobs) {
        updateHome(() {
          allJobs = true;
          selectedJob = null;
          submittedId = null;
        });
        await load();
      }
      return;
    }
    final name = id.isEmpty
        ? (api.personalAvailable ? 'My workspace' : null)
        : projects
              .where((p) => p['id'] == id)
              .firstOrNull?['specification']['title'];
    if (name == null) return;
    closeMenu();
    final previous = hub;
    if (keepSection) {
      final destination = _views.putIfAbsent(
        id.isEmpty ? null : id,
        _WorkspaceView.new,
      );
      destination.sections[tab] = section;
    }
    if (forJobs) {
      final v = _views.putIfAbsent(id.isEmpty ? null : id, _WorkspaceView.new);
      v.sections[1] = section;
      v.search[1] = localSearch.text;
      v.jobs = jobFilter;
      v.history.outcome = viewMemory.history.outcome;
    }
    goSpace(
      id.isEmpty ? null : id,
      name,
      tab == 3
          ? (_views[id.isEmpty ? null : id]?.tab ?? 0)
          : id.isEmpty && tab == 2
          ? 0
          : tab,
    );
    if (keepHub && previous != null) openHub(previous);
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

// Qualify only ambiguous names. Preserve the full ID in the picker.
Map<String?, String> _workspaceNames(List<Json> projects, bool personal) {
  final names = <String?, String>{
    if (personal) null: 'My workspace',
    for (final p in projects) p['id']: p['specification']['title'],
  };
  final counts = <String, int>{};
  for (final name in names.values) {
    counts[name] = (counts[name] ?? 0) + 1;
  }
  return names.map((id, name) {
    if (id == null || counts[name] == 1) return MapEntry(id, name);
    final short = id.length <= 8 ? id : id.substring(0, 8);
    final unique =
        names.keys
            .whereType<String>()
            .where((s) => s.startsWith(short))
            .length ==
        1;
    return MapEntry(id, '$name · ${unique ? short : id}');
  });
}

class _WorkspaceHeading extends StatelessWidget {
  const _WorkspaceHeading(
    this.heading, {
    required this.name,
    required this.change,
    this.sidebar = false,
  });
  final Widget? heading;
  final String name;
  final VoidCallback? change;
  final bool sidebar;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: Tooltip(
      message: 'Switch workspace',
      child: InkWell(
        onTap: change,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: _hitHeight(context, 40)),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: sidebar ? 8 : 0,
              vertical: sidebar ? 8 : 2,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                ?heading,
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        style: sidebar ? strong : small,
                        overflow: TextOverflow.ellipsis,
                        maxLines: sidebar ? 1 : 2,
                      ),
                    ),
                    Icon(Icons.expand_more, size: 17, color: muted),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
