part of 'main.dart';

const _sections = <int, List<String>>{
  1: ['Active', 'Past', 'Applications', 'Stacks', 'Virtual machines'],
  2: ['Members', 'Groups', 'Subprojects', 'Project settings'],
  4: [
    'Allocations',
    'Usage',
    'Networking',
    'Licenses',
    'AI',
    'Grant applications',
    'Products & pricing',
  ],
  5: ['Files', 'Favorites', 'Shared', 'Synchronization', 'Trash'],
};

extension _WorkspaceNavigation on _HomeState {
  int get section => viewMemory.sections[tab] ?? 0;
  void selectSection(int index) {
    if (busy || starting || section == index) return;
    rememberPage();
    final previous = globalJobs;
    updateHome(() {
      if (tab == 1) submittedId = null;
      viewMemory.sections[tab] = index;
    });
    if (previous != globalJobs) load();
  }

  Widget sectionContent(bool wide, String q, bool admin) {
    final labels = _sections[tab]!;
    final name = labels[section];
    final key = ValueKey((project, tab, name, sectionRevision));
    Widget list(List<Widget> children) => ListView(
      key: PageStorageKey((project, tab, name)),
      padding: EdgeInsets.all(wide ? 22 : 12),
      children: [
        for (final e in errors) Text(e, style: TextStyle(color: amber)),
        ...children,
      ],
    );
    final body = switch (name) {
      'Active' || 'Past' => workspaceJobs(wide, q),
      'Members' => Column(
        children: [
          if (admin && (!workspaceDetail.basic || viewMemory.pendingMembers))
            Subtabs(
              const ['Members', 'Pending invitations'],
              viewMemory.pendingMembers ? 1 : 0,
              (i) => updateHome(() => viewMemory.pendingMembers = i == 1),
              short: const ['Members', 'Invitations'],
            ),
          Expanded(
            child: admin && viewMemory.pendingMembers
                ? projectContent('Invitations')
                : list(membersPage(q)),
          ),
        ],
      ),
      'Allocations' => list(allocationPage(q, admin)),
      'Usage' => _FeatureView(api, project, 'usage-v2', usageReports),
      'Products & pricing' => productsCatalog(),
      'Applications' => _FeatureView(
        api,
        project,
        'custom-applications',
        (enabled) => catalog(enabled && workspaceDetail.full),
      ),
      'Stacks' => stacks(),
      'Virtual machines' => virtualMachines(),
      'AI' => workspaceAi(),
      'Networking' || 'Licenses' => resourceList(name),
      'Grant applications' => grantList(),
      _ => tab == 5 ? _Drives(this) : projectContent(name),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionBar(
          labels,
          section,
          selectSection,
          level: workspaceDetail,
          group: !detail.full && workspaceDetail.full,
        ),
        moreTools(),
        Expanded(
          child: KeyedSubtree(key: key, child: body),
        ),
      ],
    );
  }
}

class _SectionBar extends StatelessWidget {
  const _SectionBar(
    this.labels,
    this.index,
    this.change, {
    this.level = InterfaceDetail.expert,
    this.group = false,
    this.keepAgent = false,
  });
  final InterfaceDetail level;
  final bool group, keepAgent;
  final List<String> labels;
  final int index;
  final ValueChanged<int> change;
  @override
  Widget build(BuildContext context) => Material(
    color: surfaceCard,
    child: LayoutBuilder(
      builder: (context, c) {
        final indices = [
          for (final (i, name) in labels.indexed)
            if (i == index ||
                _visibleAt(name, level) ||
                keepAgent && name == 'Agent access')
              i,
        ];
        if (group) {
          indices.sort((a, b) {
            final byTier = _toolTier(labels[a]).index
                .compareTo(_toolTier(labels[b]).index);
            return byTier != 0 ? byTier : a.compareTo(b);
          });
        }
        return DefaultTabController(
          key: ValueKey((labels, index, level, keepAgent, group)),
          length: indices.length,
          initialIndex: indices.indexOf(index),
          child: TabBar(
            isScrollable: true,
            labelPadding: const EdgeInsets.symmetric(horizontal: 10),
            tabAlignment: TabAlignment.start,
            onTap: (i) => change(indices[i]),
            indicatorColor: blue,
            labelColor: blue,
            unselectedLabelColor: muted,
            tabs: [
              for (final (position, i) in indices.indexed)
                if (group &&
                    position > 0 &&
                    _toolTier(labels[i]) !=
                        _toolTier(labels[indices[position - 1]]))
                  Tab(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const VerticalDivider(indent: 10, endIndent: 10),
                        const SizedBox(width: 4),
                        Tooltip(
                          message: _toolTier(labels[i]).toolLabel,
                          child: Icon(_toolTier(labels[i]).icon, size: 16),
                        ),
                        const SizedBox(width: 5),
                        Text(labels[i]),
                      ],
                    ),
                  )
                else
                  Tab(text: labels[i]),
            ],
          ),
        );
      },
    ),
  );
}

typedef _LoadRows = Future<List<Json>> Function();
typedef _BuildRow = Widget Function(Json, VoidCallback);

class _Directory extends StatefulWidget {
  final String label;
  final _LoadRows load;
  final _BuildRow row;
  final ValueChanged<String>? onFilter;
  final String Function(Json) search;
  final Widget Function(VoidCallback)? actions;
  final String? empty;
  final Widget? Function(Object)? recovery;
  const _Directory(
    this.label,
    this.load,
    this.search,
    this.row, {
    this.actions,
    this.onFilter,
    this.empty,
    this.recovery,
    super.key,
  });
  @override
  State<_Directory> createState() => _DirectoryState();
}

class _DirectoryState extends State<_Directory> {
  String query = '';
  Future<List<Json>>? data;
  void reload() {
    if (mounted) {
      setState(() {
        data = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Json>>(
    // Attach the listener in the same frame, even when a reload fails immediately.
    future: data ??= Future.sync(widget.load),
    builder: (context, snapshot) {
      final loaded = snapshot.connectionState == ConnectionState.done;
      final items = loaded
          ? (snapshot.data ?? <Json>[])
                .where((v) => widget.search(v).toLowerCase().contains(query))
                .toList()
          : <Json>[];
      return ListView.builder(
        padding: const EdgeInsets.all(14),
        itemCount: items.length + 1,
        itemBuilder: (context, index) {
          if (index > 0) return widget.row(items[index - 1], reload);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.actions != null) widget.actions!(reload),
              if (loaded && snapshot.hasError) ...[
                SettingNotice(message(snapshot.error!)),
                Wrap(
                  spacing: 8,
                  children: [
                    ?widget.recovery?.call(snapshot.error!),
                    OutlinedButton.icon(
                      onPressed: reload,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ] else if (!loaded)
                const LinearProgressIndicator()
              else ...[
                if ((snapshot.data?.length ?? 0) > 4 || query.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TextField(
                      onChanged: (v) {
                        setState(() => query = v.trim().toLowerCase());
                        widget.onFilter?.call(query);
                      },
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: 'Find ${widget.label.toLowerCase()}',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      query.isNotEmpty
                          ? 'No matches'
                          : widget.empty ??
                                'No ${widget.label.toLowerCase()} in this workspace.',
                      style: small,
                    ),
                  ),
              ],
            ],
          );
        },
      );
    },
  );
}

String _specName(Json item) =>
    '${item['specification']?['title'] ?? item['specification']?['name'] ?? item['specification']?['domain'] ?? item['title'] ?? item['name'] ?? item['id'] ?? 'Unnamed'}';
String _provider(Json item) =>
    '${item['specification']?['product']?['provider'] ?? item['specification']?['provider'] ?? ''}';
String _describe(Iterable<Object?> parts) =>
    parts.where((v) => v != null && v.toString().isNotEmpty).join(' · ');
String _dateLabel(dynamic date) => date is int
    ? DateTime.fromMillisecondsSinceEpoch(date)
          .toLocal()
          .toString()
          .split('.')
          .first
    : '';
Widget _entry(
  IconData icon,
  String name,
  String detail, {
  VoidCallback? open,
  Widget? trailing,
}) => Card(
  elevation: 0,
  color: surfaceCard,
  margin: const EdgeInsets.only(bottom: 6),
  shape: RoundedRectangleBorder(
    side: BorderSide(color: line),
    borderRadius: BorderRadius.circular(12),
  ),
  child: ListTile(
    leading: Icon(icon, color: blue, size: 21),
    title: Text(
      name,
      style: strong,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    ),
    subtitle: detail.isEmpty ? null : Text(detail, style: small),
    onTap: open,
    trailing:
        trailing ?? (open == null ? null : const Icon(Icons.chevron_right)),
  ),
);

Future<void> _details(
  BuildContext context,
  String title,
  Map<String, Object?> details, {
  List<Widget> actions = const [],
}) => showDialog<void>(
  context: context,
  builder: (c) => AlertDialog(
    title: Text(title),
    scrollable: true,
    content: SizedBox(
      width: 460,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final e in details.entries)
            if (e.value != null && e.value.toString().isNotEmpty) ...[
              Text(e.key, style: small),
              SelectableText(e.value.toString()),
              const SizedBox(height: 12),
            ],
          ...actions,
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close')),
    ],
  ),
);

Future<String?> _input(
  BuildContext context,
  String title,
  String label, {
  String initial = '',
  String action = 'Continue',
  Widget? introduction,
  int lines = 1,
  bool allowEmpty = false,
  String? Function(String)? validate,
}) async {
  var value = initial;
  String? error;
  return showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, update) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?introduction,
              TextFormField(
                initialValue: initial,
                autofocus: true,
                maxLines: lines,
                decoration: InputDecoration(
                  labelText: label,
                  errorText: error,
                  errorMaxLines: 3,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (v) => update(() {
                  value = v;
                  error = null;
                }),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: !allowEmpty && value.trim().isEmpty
                ? null
                : () {
                    final message = validate?.call(value.trim());
                    if (message != null) {
                      update(() => error = message);
                      return;
                    }
                    Navigator.pop(c, value.trim());
                  },
            child: Text(action),
          ),
        ],
      ),
    ),
  );
}

extension _WorkspaceReview on _HomeState {
  Future<bool> reviewed(
    String action,
    String detail,
    Future<void> Function() send, {
    String? scopeLabel,
    bool showSuccess = true,
    Widget? options,
  }) async {
    final scope = project, account = api.user;
    if (busy || !mounted || api.closed) return false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('$action?'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(scopeLabel ?? title, style: strong),
            const SizedBox(height: 10),
            Text(detail),
            ?options,
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(action),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        busy ||
        project != scope ||
        account != api.user ||
        api.closed) {
      return false;
    }
    updateHome(() => busy = true);
    try {
      await send();
      if (mounted && showSuccess) notice(context, '$action · Request accepted');
      return true;
    } catch (e) {
      if (mounted) {
        notice(
          context,
          '${message(e)} Check the current state before retrying.',
        );
      }
      return false;
    } finally {
      if (mounted) updateHome(() => busy = false);
    }
  }
}

Widget _actions(
  List<String> labels,
  void Function(String) action, {
  InterfaceDetail level = InterfaceDetail.expert,
  bool group = false,
}) => PopupMenuButton<String>(
  tooltip: 'Actions',
  onSelected: action,
  itemBuilder: (context) {
    final visible = labels.where((label) => _visibleAt(label, level));
    PopupMenuItem<String> item(String label) =>
        PopupMenuItem(value: label, child: Text(label));
    if (!group) return visible.map(item).toList();
    return [
      for (final tier in InterfaceDetail.values)
        if (visible.any((label) => _toolTier(label) == tier)) ...[
          if (!tier.basic) ...[
            const PopupMenuDivider(),
            PopupMenuItem<String>(
              enabled: false,
              height: 30,
              child: Text(
                tier.toolLabel,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
          ],
          for (final label in visible)
            if (_toolTier(label) == tier) item(label),
        ],
    ];
  },
);
Widget _action(String name, IconData icon, VoidCallback? onTap) => Align(
  alignment: Alignment.centerLeft,
  child: Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: FilledButton.tonalIcon(
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: Text(name),
    ),
  ),
);
