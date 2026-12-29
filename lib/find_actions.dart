part of 'main.dart';

Future<void> copyWorkspaceLink(
  BuildContext context,
  Cloud api,
  Destination kind,
  String id,
) async {
  final url = workspaceUrl(api.origin, kind, id);
  if (url == null) {
    notice(context, 'No shareable link available.');
    return;
  }
  try {
    await Clipboard.setData(ClipboardData(text: url));
    if (context.mounted) {
      notice(context, 'Link copied. Access permissions still apply.');
    }
  } catch (_) {
    if (context.mounted) notice(context, 'Could not copy link.');
  }
}

typedef _PageLocation = (int, int, String);

extension _FindActions on _HomeState {
  _PageLocation get location => (tab, section, viewMemory.drives.path);
  void rememberPage() {
    if (traversing) return;
    if (priorPages.lastOrNull != location) priorPages.add(location);
    if (priorPages.length > 40) priorPages.removeAt(0);
    laterPages.clear();
  }

  void traverse(bool forward) {
    final stack = forward ? laterPages : priorPages;
    if (busy || starting || panelBusy || stack.isEmpty) return;
    final dest = stack.removeLast();
    (forward ? priorPages : laterPages).add(location);
    traversing = true;
    try {
      navigate(dest.$1);
      if (_sections.containsKey(dest.$1)) selectSection(dest.$2);
      if (dest.$1 == 5) {
        updateHome(() {
          viewMemory.drives.path = dest.$3;
          sectionRevision++;
        });
      }
    } finally {
      traversing = false;
    }
  }

  Future<void> findRemote(
    Destination kind,
    String query, {
    bool link = false,
  }) async {
    final source = api, scope = project, user = api.user;
    bool current() =>
        mounted &&
        source == api &&
        !source.closed &&
        user == source.user &&
        scope == project &&
        !busy &&
        !starting &&
        !panelBusy;
    try {
      if (kind == Destination.job || kind == Destination.grant) {
        await openNotification(
          kind == Destination.job
              ? {
                  'type': 'JOB',
                  'meta': {
                    'jobIds': [query],
                  },
                }
              : {
                  'type': 'GRANT',
                  'meta': {'appId': query},
                },
        );
        return;
      }
      if (kind == Destination.app) {
        final apps = await catalogMatches(source, scope, query);
        if (!mounted || !current()) return;
        if (apps.isEmpty) throw const FormatException();
        final choice = await showDialog<String>(
          context: context,
          builder: (c) => SimpleDialog(
            title: Text('Applications · $title'),
            children: [
              for (final item in apps)
                if (item['metadata'] case {
                  'name': String name,
                  'version': String version,
                })
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(c, '$name:$version'),
                    child: Text(
                      '${item["metadata"]["title"] ?? name} · $name:$version',
                    ),
                  ),
            ],
          ),
        );
        if (current() && choice != null) await startApp(application: choice);
        return;
      }
      var path = query;
      if (!link) {
        final folder = await _pickStorageFile(
          context,
          StorageSources(source, scope, title, true),
          folder: true,
        );
        if (folder == null || !mounted || !current()) return;
        final item = await Navigator.push<Json>(
          context,
          MaterialPageRoute(
            builder: (_) => _TreeSearch(source, scope, folder, false, query),
          ),
        );
        if (item == null || !current()) return;
        final id = item['id'] as String;
        if (!id.startsWith('$folder/')) throw const FormatException();
        path = item['status']?['type'] == 'DIRECTORY'
            ? id
            : id.substring(0, id.lastIndexOf('/'));
      }
      if (workspaceUrl(source.origin, Destination.folder, path) == null) {
        throw const FormatException();
      }
      final file = await source.request(
        'files/retrieve',
        project: scope,
        query: {'id': path},
      );
      if (!current()) return;
      if (file['id'] != path || file['status']?['type'] != 'DIRECTORY') {
        throw const FormatException();
      }
      if (tab == 5 && section == 0) rememberPage();
      navigate(5);
      selectSection(0);
      updateHome(() {
        viewMemory.drives.path = path;
        sectionRevision++;
      });
    } catch (_) {
      if (mounted && current()) {
        notice(
          context,
          'No accessible match in $title. Check the workspace and your permissions.',
        );
      }
    }
  }
}
