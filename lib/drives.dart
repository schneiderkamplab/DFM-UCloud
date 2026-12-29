part of 'main.dart';

class _DriveMemory {
  int syncTab = 0;
  String path = '', sort = 'Name', trash = '', upload = '';
  bool? showMembers;
  String driveSort = 'Name';
  bool hidden = false, outgoing = false, cancel = false;
  final recent = <String>[];
}

bool _validName(String name) =>
    name.isNotEmpty &&
    name != '.' &&
    name != '..' &&
    !name.contains('/') &&
    !name.contains('\u0000');
bool _validPath(String path) =>
    path.startsWith('/') && path.substring(1).split('/').every(_validName);
Future<Json> _readFolder(
  Cloud api,
  String? project,
  String path,
  String? next, {
  bool? hidden,
  bool requireComplete = false,
}) async {
  final page = await api.request(
    'files/browse',
    project: project,
    query: {
      'path': path,
      'itemsPerPage': '100',
      'next': ?next,
      if (hidden != null) ...{
        'filterHiddenFiles': '${!hidden}',
        'includePermissions': 'true',
        'includeSizes': 'true',
        'includeTimestamps': 'true',
        'includeSupport': 'true',
      },
    },
  );
  final children = rows(page['items']).where((v) {
    final id = v['id'];
    return id is String &&
        id.startsWith('$path/') &&
        _validName(id.substring(path.length + 1));
  }).toList();
  if (requireComplete &&
      (page['items'] is! List || children.length != page['items'].length)) {
    throw const FormatException();
  }
  return {...page, 'items': children};
}

class _Drives extends StatefulWidget {
  final _HomeState home;
  const _Drives(this.home);
  @override
  State<_Drives> createState() => _DrivesState();
}

class _DrivesState extends State<_Drives> {
  _HomeState get home => widget.home;
  late final scope = home.project, m = home.viewMemory.drives;
  Map<String, Json> visibleDrives = {};
  Cloud get api => home.api;
  late final mode = home.section;
  String get path => mode == 4 ? m.trash : m.path;
  int rev = 0, scanId = 0;
  bool loadingRoots = false;
  String get ordering => path.isEmpty ? m.driveSort : m.sort;
  late final memberKey =
      '${home.locationKey}.members.${home.scopeDigest(scope)}';
  void toggleMembers(bool value) {
    m.showMembers = value;
    refresh();
    if (!api.demo) unawaited(saveMembers(value));
  }

  Future<void> saveMembers(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (m.showMembers == value) await prefs.setBool(memberKey, value);
    } catch (_) {
      if (mounted) {
        notice(context, 'Member filter applies for this session only.');
      }
    }
  }

  void finishRoots() {
    setState(() {
      loadingRoots = false;
      orderFiles();
    });
  }

  List<Json> listed = [];
  final calculated = <String, int>{};
  String scanning = '';
  void setStateForSizes(String progress) => setState(() {
    scanning = progress;
    if (progress.isEmpty) orderFiles();
  });
  void invalidateSizes() {
    scanId++;
    loadingRoots = false;
    scanning = '';
    listed = [];
    calculated.clear();
  }

  final selected = <String, bool>{};
  bool get active => mounted && scope == home.project && !api.closed;
  void refresh() {
    if (active) {
      setState(() {
        invalidateSizes();
        rev++;
      });
    }
  }

  void browse(String value, {bool files = false}) {
    if (!mounted || !active) return;
    if (value.isNotEmpty && !_validPath(value)) {
      notice(context, 'Enter an absolute UCloud path.');
      return;
    }
    selected.clear();
    if (mode == 4 && !files) {
      m.trash = value;
    } else {
      m.path = value;
      if (value.isNotEmpty) {
        m.recent
          ..remove(value)
          ..insert(0, value);
        if (m.recent.length > 8) m.recent.removeLast();
      }
      if (mode != 0) home.selectSection(0);
    }
    refresh();
  }

  Future<void> run(
    String label,
    String details,
    Future<void> Function() task,
  ) async {
    if (!mounted || !active) return;
    if (await home.reviewed(label, details, task)) refresh();
  }

  Future<void> upload() async {
    final dest = path;
    final files = await openFiles();
    if (!mounted || !active || files.isEmpty) return;
    if (files.any((v) => !_validName(v.name)) ||
        files.map((v) => v.name).toSet().length != files.length) {
      notice(context, 'Choose files with distinct valid names.');
      return;
    }
    await run(
      'Upload',
      '$dest\n${files.map((v) => v.name).join('\n')}\nExisting files will be kept.',
      () async {
        m.cancel = false;
        try {
          for (final (i, f) in files.indexed) {
            if (!mounted || !active || m.cancel) {
              throw Problem('Upload stopped. $i of ${files.length} completed.');
            }
            setState(
              () => m.upload = 'Uploading ${i + 1}/${files.length} · ${f.name}',
            );
            await _uploadInput(api, scope, '$dest/${f.name}', f);
          }
        } finally {
          m.upload = '';
          if (mounted) setState(() {});
        }
      },
    );
  }

  Future<void> create(String kind) async {
    final dest = path;
    final name = await _input(context, kind, 'Name');
    if (!mounted || name == null || !active) return;
    if (!_validName(name)) {
      notice(context, 'Choose a valid name.');
      return;
    }
    final id = '$dest/$name';
    await run(kind, id, () async {
      if (kind == 'New folder') {
        await api.bulk('files/folder', scope, {
          'id': id,
          'conflictPolicy': 'REJECT',
        });
      } else {
        await _uploadInput(api, scope, id, null);
      }
    });
  }

  Future<void> operate(String action, String id, {bool folder = false}) async {
    switch (action) {
      case 'Copy path':
        await Clipboard.setData(ClipboardData(text: id));
        return;
      case 'Start job':
        await home.startApp(
          folder: folder ? id : null,
          file: folder ? null : id,
        );
        return;
      case 'Download':
        await run(action, 'Open the download in your browser?\n$id', () async {
          final reply = await api.bulk('files/download', scope, {'id': id});
          final url = Uri.tryParse(reply['endpoint'] ?? '');
          if (url == null ||
              url.scheme != 'https' ||
              url.host.isEmpty ||
              url.userInfo.isNotEmpty ||
              api.demo) {
            throw Problem('Download unavailable.');
          }
          await openWeb(url.toString());
        });
        return;
      case 'Move to trash':
        await run(action, id, () async {
          await api.bulk('files/trash', scope, {'id': id});
        });
        return;
      case 'Empty trash':
        await run(action, 'Permanently delete the contents of $id?', () async {
          final item = await api.request(
            'files/retrieve',
            project: scope,
            query: {'id': id},
          );
          if (item['status']?['icon'] != 'DIRECTORY_TRASH' ||
              item['id'] != id) {
            throw Problem('Unable to verify trash.');
          }
          await api.bulk('files/emptyTrash', scope, {'id': id});
        });
        return;
      case 'Rename drive':
        final value = await _input(context, action, 'Drive name');
        if (value != null) {
          await run(action, '$id → $value', () async {
            await api.bulk('files/collections/rename', scope, {
              'id': id.substring(1),
              'newTitle': value,
            });
          });
        }
        return;
      case 'Rename':
      case 'Move':
      case 'Copy':
      case 'Restore':
        final rename = action == 'Rename';
        final value = await _input(
          context,
          action,
          rename ? 'Name' : 'Full destination path',
          initial: rename ? id.split('/').last : id,
        );
        if (!mounted || !active || value == null) return;
        final target = rename
            ? '${id.substring(0, id.lastIndexOf('/'))}/$value'
            : value;
        if (!_validPath(target) ||
            rename && !_validName(value) ||
            id == target ||
            target.startsWith('$id/') ||
            target.split('/').length < 3) {
          notice(context, 'Choose a different destination inside a drive.');
          return;
        }
        await run(
          action,
          '$id\n→ $target\nExisting files will be kept.',
          () async {
            await api.bulk(
              action == 'Copy' ? 'files/copy' : 'files/move',
              scope,
              {'oldId': id, 'newId': target, 'conflictPolicy': 'REJECT'},
            );
          },
        );
    }
  }

  Future<List<Json>> load(String target) async {
    invalidateSizes();
    if (target.isEmpty) {
      final ticket = scanId;
      if (scope != null && m.showMembers == null && !api.demo) {
        try {
          final prefs = await SharedPreferences.getInstance();
          m.showMembers ??= prefs.getBool(memberKey) ?? true;
        } catch (_) {
          m.showMembers ??= true;
        }
      }
      if (!active || ticket != scanId) return [];
      final show = scope == null || m.showMembers != false;
      final storage = StorageSources(api, scope, home.title, false);
      await storage.read(scope ?? '', details: true, showMembers: show);
      if (!active || ticket != scanId) return [];
      visibleDrives = {
        for (final d in storage.listings[scope ?? '']!.values)
          if (show || !_memberDrive(d)) d['id']: Json.of(d),
      };
      listed = visibleDrives.values.toList();
      orderFiles();
      if (mode == 0 && listed.isNotEmpty) {
        loadingRoots = true;
        unawaited(loadRoots(ticket, listed.toList()));
      }
      return listed;
    }
    final result = <Json>[], seen = <String>{};
    final ticket = rev;
    String? next;
    do {
      final page = await _readFolder(
        api,
        scope,
        target,
        next,
        hidden: m.hidden,
      );
      if (!mounted || !active || ticket != rev) return [];
      result.addAll(rows(page['items']));
      next = page['next'];
      if (next != null && !seen.add(next)) throw const FormatException();
    } while (next != null && next.isNotEmpty);
    listed = result;
    orderFiles();
    return result;
  }

  Widget fileRow(Json item, VoidCallback reload) {
    final root = path.isEmpty, status = item['status'];
    final sizeLabel = root ? 'Drive size' : 'Folder size';
    final folder = root || status?['type'] == 'DIRECTORY';
    final id = entryPath(item);
    final name = root ? _specName(item) : id.split('/').last;
    final trash = status?['icon'] == 'DIRECTORY_TRASH';
    final size = bytesFor(item);
    final support = status?['resolvedSupport']?['support'];
    final edit = _edits(item) && support?['files']?['isReadOnly'] != true;
    return _entry(
      root
          ? Icons.storage
          : folder
          ? Icons.folder_outlined
          : Icons.insert_drive_file_outlined,
      name,
      _describe([
        _provider(item),
        if (size != null)
          '${_driveSize(size)}${folder ? ' total' : ''}'
        else if (root && loadingRoots)
          'Checking size…'
        else if (folder && (!root || mode == 0))
          'Size unavailable',
        _dateLabel(status?['modifiedAt']),
        if (root && mode == 4) 'Trash',
      ]),
      open: () async {
        if (root && mode == 4) {
          try {
            final v = await api.request(
              'files/retrieve',
              project: scope,
              query: {'id': '$id/Trash'},
            );
            if (v['status']?['icon'] != 'DIRECTORY_TRASH') {
              throw Problem('This drive does not have a trash folder.');
            }
            browse('$id/Trash');
          } catch (e) {
            if (mounted && active) notice(context, message(e));
          }
        } else if (folder) {
          browse(id);
        } else {
          await _details(context, name, {
            'Path': id,
            'Size': size,
            'Modified': _dateLabel(status?['modifiedAt']),
            'Owner': item['owner']?['createdBy'],
            'Permissions': item['permissions']?['myself']?.join(', '),
          });
        }
      },
      trailing: selected.isNotEmpty && !trash
          ? Checkbox(
              value: selected.containsKey(id),
              onChanged: (_) => toggle(id, edit),
            )
          : _actions(
              [
                if (!root && !trash && mode == 0) 'Select',
                'Copy path',
                if (folder && size != null) sizeLabel,
                if ((!root || mode == 0) &&
                    !loadingRoots &&
                    folder &&
                    size == null &&
                    scanning.isEmpty)
                  'Calculate size',
                if (mode == 0 && !trash) 'Start job',
                if (!folder) 'Download',
                if (root &&
                    mode == 0 &&
                    scope != null &&
                    _administers(item) &&
                    support?['collection']?['aclModifiable'] == true)
                  'Group access',
                if (root &&
                    edit &&
                    mode == 0 &&
                    support?['collection']?['usersCanRename'] == true)
                  'Rename drive',
                if (!root &&
                    folder &&
                    mode == 0 &&
                    edit &&
                    !trash &&
                    support?['files']?['sharesSupported'] == true)
                  'Share folder',
                if (folder && mode == 0 && !trash) 'Storage breakdown',
                if (!root && !trash) ...[
                  'Copy',
                  if (edit) ...[
                    if (mode == 4)
                      'Restore'
                    else ...[
                      'Rename',
                      'Move',
                      'Move to trash',
                    ],
                  ],
                ],
                if (trash && edit) 'Empty trash',
              ],
              (a) {
                if (a == sizeLabel && size != null) {
                  _details(context, sizeLabel, {
                    (root ? 'Drive' : 'Folder'): id,
                    'Including subfolders': '${_driveSize(size)} · $size bytes',
                    'Source': calculated.containsKey(id)
                        ? 'Calculated from the listing'
                        : 'Reported by UCloud',
                  });
                } else if (a == 'Calculate size') {
                  calculateSizes([id]);
                } else if (a == 'Select') {
                  toggle(id, edit);
                } else if (a == 'Group access') {
                  home.resourceAccess('files/collections', item, reload);
                } else if (a == 'Share folder') {
                  shareFolder(item);
                } else if (a == 'Storage breakdown') {
                  breakdown(id);
                } else {
                  operate(a, id, folder: folder);
                }
              },
            ),
    );
  }

  void toggle(String id, bool edit) => setState(() {
    if (selected.remove(id) == null) selected[id] = edit;
  });
  Future<void> batch(String action) async {
    final ids = selected.keys.toList();
    if (action == 'Copy paths') {
      await Clipboard.setData(ClipboardData(text: ids.join('\n')));
      return;
    }
    final trash = action == 'Move to trash';
    final dest = trash
        ? null
        : await _input(context, action, 'Destination folder', initial: path);
    if (!mounted || !active || !trash && dest == null) return;
    if (!trash &&
        (!_validPath(dest!) ||
            dest == path ||
            ids.any((id) => dest == id || dest.startsWith('$id/')))) {
      notice(context, 'Choose a different destination outside the selection.');
      return;
    }
    final done = <String>[];
    await run(
      action,
      [...ids, if (!trash) '→ $dest · Keep existing files'].join('\n'),
      () async {
        for (final id in ids) {
          if (!active) throw Problem('Transfer stopped.');
          try {
            await api.bulk(
              trash
                  ? 'files/trash'
                  : action == 'Copy to folder'
                  ? 'files/copy'
                  : 'files/move',
              scope,
              trash
                  ? {'id': id}
                  : {
                      'oldId': id,
                      'newId': '$dest/${id.split('/').last}',
                      'conflictPolicy': 'REJECT',
                    },
            );
            done.add(id);
            selected.remove(id);
          } catch (e) {
            throw Problem(
              '${done.length} of ${ids.length} confirmed. Stopped at $id. ${message(e)}',
            );
          }
        }
      },
    );
    if (done.isNotEmpty) refresh();
  }

  Widget toolbar(VoidCallback reload) {
    final parts = path.split('/');
    final recent = m.recent.where(
      (p) =>
          m.showMembers != false ||
          visibleDrives.containsKey(p.split('/').elementAtOrNull(1)),
    );
    final missing = [
      for (final entry in listed)
        if ((path.isEmpty || entry['status']?['type'] == 'DIRECTORY') &&
            bytesFor(entry) == null)
          entryPath(entry),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              onPressed: () => browse(''),
              icon: const Icon(Icons.storage),
              label: Text(mode == 4 ? 'Trash by drive' : 'All drives'),
            ),
            for (int i = 1; i < parts.length; i++)
              TextButton.icon(
                onPressed: () => browse(parts.take(i + 1).join('/')),
                icon: const Icon(Icons.chevron_right),
                label: Text(
                  i == 1
                      ? (visibleDrives[parts[i]]?['specification']?['title'] ??
                            parts[i])
                      : parts[i],
                ),
              ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: refresh,
              icon: const Icon(Icons.refresh),
            ),
            if (mode == 0)
              IconButton(
                tooltip: 'Go to path',
                onPressed: () async {
                  final result = await _input(
                    context,
                    'Go to folder',
                    'UCloud path',
                    initial: path,
                  );
                  if (result != null) browse(result);
                },
                icon: const Icon(Icons.edit_location_alt_outlined),
              ),
            if (path.isNotEmpty) ...[
              IconButton(
                tooltip: 'Copy path',
                onPressed: () => operate('Copy path', path),
                icon: const Icon(Icons.copy),
              ),
              IconButton(
                tooltip: 'Show hidden files',
                isSelected: m.hidden,
                onPressed: () {
                  m.hidden = !m.hidden;
                  refresh();
                },
                icon: const Icon(Icons.visibility_outlined),
              ),
            ],
            if (path.isNotEmpty || mode == 0)
              PopupMenuButton<String>(
                tooltip: 'Sort',
                icon: const Icon(Icons.sort),
                onSelected: (v) {
                  setState(() {
                    if (path.isEmpty) {
                      m.driveSort = v;
                    } else {
                      m.sort = v;
                    }
                    orderFiles();
                  });
                },
                itemBuilder: (_) => [
                  for (final v in [
                    'Name',
                    'Modified',
                    'Size',
                    'Size ascending',
                  ])
                    CheckedPopupMenuItem(
                      value: v,
                      checked: ordering == v,
                      child: Text(switch (v) {
                        'Size' => 'Size · largest first',
                        'Size ascending' => 'Size · smallest first',
                        _ => v,
                      }),
                    ),
                ],
              ),
          ],
        ),
        if (scope != null && path.isEmpty)
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show member files'),
            value: m.showMembers ?? true,
            onChanged: toggleMembers,
          ),
        if (mode == 0 && path.isEmpty) ...[
          _action(
            'Create drive',
            Icons.add,
            () => home.createResource('files/collections', reload),
          ),
          if (recent.isNotEmpty)
            ExpansionTile(
              title: const Text('Recent folders'),
              children: [
                for (final v in recent)
                  ListTile(title: Text(v), onTap: () => browse(v)),
              ],
            ),
        ],
        if (scanning.isEmpty &&
            !loadingRoots &&
            (path.isNotEmpty || mode == 0) &&
            ordering.startsWith('Size') &&
            missing.isNotEmpty)
          _action(
            'Calculate missing sizes (${missing.length})',
            Icons.calculate_outlined,
            () => calculateSizes(missing),
          ),
        if (selected.isNotEmpty)
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('${selected.length} selected', style: strong),
              _actions([
                'Copy paths',
                'Copy to folder',
                if (selected.values.every((v) => v)) ...[
                  'Move to folder',
                  'Move to trash',
                ],
              ], batch),
              TextButton(
                onPressed: () => setState(selected.clear),
                child: const Text('Clear selection'),
              ),
            ],
          )
        else if (mode == 0 && path.isNotEmpty)
          Wrap(
            spacing: 6,
            children: [
              _action(
                'New folder',
                Icons.create_new_folder_outlined,
                () => create('New folder'),
              ),
              _action('Upload', Icons.upload, upload),
              _actions(
                ['New file', 'Start job'],
                (a) => a == 'New file'
                    ? create(a)
                    : operate(a, path, folder: true),
              ),
            ],
          ),
        if (m.upload.isNotEmpty)
          ListTile(
            title: Text(m.upload),
            trailing: TextButton(
              onPressed: () => m.cancel = true,
              child: const Text('Stop after file'),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => switch (mode) {
    1 => favorites(),
    2 => shared(),
    3 => syncView(),
    _ => Column(
      children: [
        Expanded(
          child: _Directory(
            path.isEmpty ? 'Drives' : 'Files',
            () => load(path),
            (v) => _specName(v),
            fileRow,
            key: ValueKey(rev),
            actions: toolbar,
          ),
        ),
        if (scanning.isNotEmpty)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(scanning, style: small),
            trailing: TextButton(
              onPressed: () {
                scanId++;
                setStateForSizes('');
              },
              child: const Text('Cancel'),
            ),
          ),
      ],
    ),
  };
}
