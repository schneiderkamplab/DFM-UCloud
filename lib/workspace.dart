part of 'main.dart';

final _sections = {
  for (final e in WorkspaceRoute.byPage.entries)
    e.key: [for (final route in e.value) route.title],
};

extension _WorkspaceNavigation on _HomeState {
  int get section => viewMemory.sections[tab] ?? 0;
  void selectSection(int index) {
    if (busy || starting || section == index) return;
    rememberPage();
    final previous = globalJobs;
    updateHome(() {
      if (tab == 1) activeJobs.clearSubmission();
      viewMemory.sections[tab] = index;
    });
    rememberLocation();
    if (previous != globalJobs) {
      load();
    } else if (section == 0 && tab != 5) {
      load(quiet: true);
    }
  }

  Widget sectionContent(bool wide, String q, bool admin) {
    final labels = _sections[tab]!;
    final routes = WorkspaceRoute.byPage[tab]!;
    final name = routes[section];
    final key = ValueKey((project, tab, name, sectionRevision));
    Widget list(List<Widget> children) => ListView(
      key: PageStorageKey((project, tab, name)),
      padding: EdgeInsets.all(wide ? 22 : 12),
      children: [if (errors.isNotEmpty) feedNotice(), ...children],
    );
    final body = switch (name) {
      WorkspaceRoute.active || WorkspaceRoute.past => workspaceJobs(wide, q),
      WorkspaceRoute.members => Column(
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
      WorkspaceRoute.allocations => list(allocationPage(q, admin)),
      WorkspaceRoute.usage => _FeatureView(
        api,
        project,
        'usage-v2',
        usageReports,
      ),
      WorkspaceRoute.products => productsCatalog(),
      WorkspaceRoute.applications => _FeatureView(
        api,
        project,
        'custom-applications',
        (enabled) => catalog(enabled && workspaceDetail.full),
      ),
      WorkspaceRoute.stacks => stacks(),
      WorkspaceRoute.machines => virtualMachines(),
      WorkspaceRoute.ai => workspaceAi(),
      WorkspaceRoute.networking || WorkspaceRoute.licenses => resourceList(
        name == WorkspaceRoute.networking ? 'Networking' : 'Licenses',
      ),
      WorkspaceRoute.grants => grantList(),
      WorkspaceRoute.groups => projectContent('Groups'),
      WorkspaceRoute.subprojects => projectContent('Subprojects'),
      WorkspaceRoute.projectSettings => projectContent('Project settings'),
      _ => _Drives(this),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _SectionBar(
                labels,
                section,
                selectSection,
                routes: routes,
                level: detail,
              ),
            ),
            sectionMenu(),
          ],
        ),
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
    this.routes,
    this.hideAgent = false,
  });
  final List<WorkspaceRoute>? routes;
  final InterfaceDetail level;
  final bool hideAgent;
  final List<String> labels;
  final int index;
  final ValueChanged<int> change;
  @override
  Widget build(BuildContext context) => Material(
    color: surfaceCard,
    child: LayoutBuilder(
      builder: (context, c) {
        final indices = [
          for (final i in labels.asMap().keys)
            if (i == index ||
                (routes == null
                    ? !(hideAgent && i == 3)
                    : routes![i].level <= level.index))
              i,
        ];
        return DefaultTabController(
          key: ValueKey((labels, index, level, hideAgent)),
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
            tabs: [for (final i in indices) Tab(text: labels[i])],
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
  final Key? scrollKey;
  final List<Json> preview;
  final _BuildRow row;
  final ValueChanged<String>? onFilter;
  final String Function(Json) search;
  final Widget Function(VoidCallback)? actions;
  final String? empty;
  final String initialFilter;
  final Widget? Function(Object)? recovery;
  const _Directory(
    this.label,
    this.load,
    this.search,
    this.row, {
    this.actions,
    this.onFilter,
    this.empty,
    this.scrollKey,
    this.preview = const [],
    this.initialFilter = '',
    this.recovery,
    super.key,
  });
  @override
  State<_Directory> createState() => _DirectoryState();
}

class _DirectoryState extends State<_Directory> {
  late String query = widget.initialFilter;
  late final filter = TextEditingController(text: widget.initialFilter);
  @override
  void dispose() {
    filter.dispose();
    super.dispose();
  }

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
          : widget.preview;
      return ListView.builder(
        key: widget.scrollKey,
        padding: const EdgeInsets.all(14),
        itemCount: items.length + 1,
        itemBuilder: (context, index) {
          if (index > 0 && !loaded) {
            return ListTile(
              title: Text(
                widget.search(items[index - 1]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            );
          }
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
              ] else if (!loaded) ...[
                const LinearProgressIndicator(),
                if (items.isNotEmpty)
                  const Text('Loading more files · Preview before sorting'),
              ] else ...[
                if ((snapshot.data?.length ?? 0) > 4 || query.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TextField(
                      controller: filter,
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
  Widget? leading,
}) => Card(
  elevation: 0,
  color: surfaceCard,
  margin: const EdgeInsets.only(bottom: 6),
  shape: RoundedRectangleBorder(
    side: BorderSide(color: line),
    borderRadius: BorderRadius.circular(12),
  ),
  child: ListTile(
    contentPadding: leading == null
        ? null
        : const EdgeInsets.symmetric(horizontal: 6),
    horizontalTitleGap: leading == null ? null : 8,
    leading: leading ?? Icon(icon, color: blue, size: 21),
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
    bool Function()? check,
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
            onPressed: () {
              if (check?.call() ?? true) Navigator.pop(c, true);
            },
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
