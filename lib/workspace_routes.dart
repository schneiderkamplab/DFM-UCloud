enum WorkspacePage {
  overview('Overview'),
  jobs('Jobs'),
  project('Project'),
  dashboard('Dashboard'),
  resources('Resources'),
  drives('Drives');

  const WorkspacePage(this.title);
  final String title;
  static WorkspacePage? decode(String id) => switch (id) {
    '0' => overview,
    '1' => jobs,
    '2' => project,
    '3' => dashboard,
    '4' => resources,
    '5' => drives,
    _ => values.where((v) => v.name == id).firstOrNull,
  };
}

enum WorkspaceRoute {
  active(WorkspacePage.jobs, 'Active', 0, 'running queue'),
  past(WorkspacePage.jobs, 'Past', 0, 'history completed'),
  applications(WorkspacePage.jobs, 'Applications', 1, ''),
  stacks(WorkspacePage.jobs, 'Stacks', 2, ''),
  machines(WorkspacePage.jobs, 'Virtual machines', 2, 'vm'),
  members(WorkspacePage.project, 'Members', 0, 'people'),
  groups(WorkspacePage.project, 'Groups', 1, ''),
  subprojects(WorkspacePage.project, 'Subprojects', 1, ''),
  projectSettings(WorkspacePage.project, 'Project settings', 2, ''),
  allocations(WorkspacePage.resources, 'Allocations', 0, ''),
  usage(WorkspacePage.resources, 'Usage', 1, ''),
  networking(WorkspacePage.resources, 'Networking', 2, ''),
  licenses(WorkspacePage.resources, 'Licenses', 2, ''),
  ai(WorkspacePage.resources, 'AI', 1, 'playground'),
  grants(WorkspacePage.resources, 'Grant applications', 0, 'renewal funding'),
  products(WorkspacePage.resources, 'Products & pricing', 2, 'prices'),
  files(WorkspacePage.drives, 'Files', 0, 'folders storage'),
  favorites(WorkspacePage.drives, 'Favorites', 0, ''),
  shared(WorkspacePage.drives, 'Shared', 0, ''),
  sync(WorkspacePage.drives, 'Synchronization', 1, 'sync'),
  trash(WorkspacePage.drives, 'Trash', 0, '');

  const WorkspaceRoute(this.parent, this.title, this.level, this.aliases);
  final WorkspacePage parent;
  final int level;
  final String title, aliases;
  static final byPage = {
    for (final page in WorkspacePage.values)
      if (values.any((r) => r.parent == page))
        page.index: values
            .where((r) => r.parent == page)
            .toList(growable: false),
  };
  int get section => byPage[parent.index]!.indexOf(this);
  static WorkspaceRoute? decode(WorkspacePage page, String id) =>
      values.where((v) => v.parent == page && v.name == id).firstOrNull;
}

typedef PageLocation = (int, int, String);

class WorkspaceNavigation<V> {
  final views = <String?, V>{};
  final previous = <PageLocation>[], next = <PageLocation>[];
  WorkspacePage page = WorkspacePage.dashboard;
  void remember(PageLocation location) {
    if (previous.lastOrNull != location) previous.add(location);
    if (previous.length > 40) previous.removeAt(0);
    next.clear();
  }

  void resetHistory() {
    previous.clear();
    next.clear();
  }

  void retain(Map<String?, String> directory) =>
      views.removeWhere((k, _) => !directory.containsKey(k));
}

class ViewMemory {
  final search = <int, String>{};
  final sections = <int, int>{};
  int tab = 0;
  String encode(int tab) {
    final page = WorkspacePage.values[tab];
    final route = WorkspaceRoute.byPage[tab]?[sections[tab] ?? 0];
    return route == null ? page.name : '${page.name}/${route.name}';
  }

  bool restore(String id) {
    final parts = id.split('/');
    final page = WorkspacePage.decode(parts.first);
    if (page == null || parts.length > 2) return false;
    if (parts.length == 2) {
      final route = WorkspaceRoute.decode(page, parts.last);
      if (route == null) return false;
      sections[page.index] = route.section;
    }
    tab = page.index;
    return true;
  }
}
