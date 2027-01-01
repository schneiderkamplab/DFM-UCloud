part of 'main.dart';

const _fileOrders = {
  'Name': 'Name · A to Z',
  'Name descending': 'Name · Z to A',
  'Modified': 'Modified · newest first',
  'Modified ascending': 'Modified · oldest first',
  'Size': 'Size · largest first',
  'Size ascending': 'Size · smallest first',
};

class _DriveMemory {
  final estimates = ScanEstimates();
  final indexChecks = <String, DateTime>{};
  final incompatible = <String>{};
  final ignoredIndexes = <String>{};
  bool ignoreIndexes = false;
  int syncTab = 0;
  String? sort, driveSort;
  String trash = '', upload = '';
  final folders = <String>[''];
  int currentFolder = 0;
  String get path => folders[currentFolder];
  set path(String value) => folders[currentFolder] = value;
  bool? showMembers;
  bool hidden = false, outgoing = false, cancel = false;
  final recent = <String>[];
  _UploadBatch? queue;
}

class _FileClipboard {
  String? project;
  String? account;
  final paths = <String>[];
  bool cut = false;
}

bool _validName(String name) => validStorageName(name);
String? _fileNameError(String value, {String? previous}) => !_validName(value)
    ? 'Use a name without slashes, other than . or ..'
    : value == previous
    ? 'Choose a different name.'
    : null;
bool _validPath(String path) =>
    path.startsWith('/') && path.substring(1).split('/').every(_validName);
Future<Json> _readFolder(
  Cloud api,
  String? project,
  String path,
  String? next, {
  bool? hidden,
  bool requireComplete = false,
  int? scanPageSize,
}) async {
  final page = await api.request(
    'files/browse',
    project: project,
    query: {
      'path': path,
      'itemsPerPage': scanPageSize?.toString() ?? '100',
      if (scanPageSize != null) 'sortBy': 'PATH',
      if (scanPageSize != null) 'includeTimestamps': 'true',
      'next': ?next,
      if (hidden != null) ...{
        'filterHiddenFiles': '${!hidden}',
        'includeSizes': 'true',
        if (scanPageSize != null)
          'includeSizesNonBlocking': 'true'
        else ...{
          'includePermissions': 'true',
          'includeTimestamps': 'true',
          'includeSupport': 'true',
        },
      },
    },
  );
  if (scanPageSize != null) return page;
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
  _FileClipboard get clip => home.fileClipboard;
  String? get sourceName => clip.account == api.user
      ? home.accountSpaces[clip.project ?? personalId]
      : null;
  late final scope = home.project, m = home.viewMemory.drives;
  final indexLookups = <(String, int), Future<bool>>{};
  Map<String, Json> visibleDrives = {};
  late final api = home.api, account = api.user;
  late final mode = home.section;
  String get path => mode == 4 ? m.trash : m.path;
  RequestClient? saving;
  @override
  void initState() {
    super.initState();
    home.drivePanel = this;
  }

  @override
  void dispose() {
    if (home.drivePanel == this) home.drivePanel = null;
    saving?.close();
    rootRevision.dispose();
    super.dispose();
  }

  int rev = 0, scanId = 0;
  bool loadingRoots = false;
  String get ordering => (path.isEmpty ? m.driveSort : m.sort) ?? 'Name';
  late final orderPrefix =
      'fileOrder.${sha256.convert(utf8.encode(jsonEncode([api.origin, account, scope])))}';

  Future<void> restoreOrdering() async {
    if (api.demo || m.driveSort != null && m.sort != null) return;
    final memory = m, prefix = orderPrefix;
    try {
      final prefs = await SharedPreferences.getInstance();
      String read(String kind) {
        final stored = prefs.get('$prefix.$kind');
        return stored is String && _fileOrders.containsKey(stored)
            ? stored
            : 'Name';
      }

      memory.driveSort ??= read('drives');
      memory.sort ??= read('files');
    } catch (_) {
      memory.driveSort ??= 'Name';
      memory.sort ??= 'Name';
    }
  }

  Future<void> chooseOrdering(bool drives, String value) async {
    if (!active || drives != path.isEmpty || !_fileOrders.containsKey(value)) {
      return;
    }
    final memory = m;
    setState(() {
      if (drives) {
        memory.driveSort = value;
        if (!value.startsWith('Name') && listed.length > 12) {
          scanning = '';
          final ticket = ++scanId;
          _rootReads.addAll(listed.map(entryPath));
          loadingRoots = true;
          unawaited(loadRoots(ticket, listed.toList()));
        }
      } else {
        memory.sort = value;
      }
      orderFiles();
    });
    if (api.demo) return;
    final key = '$orderPrefix.${drives ? 'drives' : 'files'}';
    try {
      final prefs = await SharedPreferences.getInstance();
      if ((drives ? memory.driveSort : memory.sort) != value) return;
      if (await prefs.setString(key, value)) return;
    } catch (_) {
      // The in-memory choice is still valid for this workspace.
    }
    if (mounted && active) {
      notice(context, 'Sort order applies for this session only.');
    }
  }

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

  final rootRevision = ValueNotifier(0);
  void finishRoots() {
    rootRevision.value++;
    setState(() {
      loadingRoots = false;
      orderFiles();
    });
  }

  List<Json> listed = [];
  // This State belongs to one account and workspace. Never reuse estimates
  // across a visibility change, a mutation or a different folder.
  final calculated = <String, int>{};
  (String, bool)? _sizeScope;
  final _estimated = <String>{};
  final _rootReads = <String>{};
  final _checkedSizes = <String>{};
  final _sizeChecks = <String, int?>{};
  bool _checkingSizes = false;

  List<Json> previewRows = const [];
  bool preservePosition = false;

  void ensureRoot(Json row) {
    final ticket = scanId;
    if (!_rootReads.add(entryPath(row))) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (active && ticket == scanId) {
        unawaited(loadRoots(ticket, [row], single: true));
      }
    });
  }

  String scanning = '';
  int? reviewingFiles;
  int reviewGeneration = 0;
  void reviewProgress(int? count) {
    if (mounted) setState(() => reviewingFiles = count);
  }

  void setStateForSizes(String progress) => setState(() {
    scanning = progress;
    if (progress.isEmpty) orderFiles();
  });
  void invalidateSizes({bool keep = false}) {
    scanId++;
    loadingRoots = false;
    scanning = '';
    listed = [];
    _rootReads.clear();
    _checkedSizes.clear();
    _sizeChecks.clear();
    m.estimates.resetLookup();
    previewRows = const [];
    _estimated.clear();
    if (!keep || _sizeScope != (path, m.hidden)) calculated.clear();
    _sizeScope = (path, m.hidden);
    _estimated.addAll(calculated.keys);
  }

  final selected = <String, bool>{};
  String? selectionAnchor;
  String fileFilter = '';
  bool selectable(Json item) =>
      path.isNotEmpty &&
      item['status']?['icon'] != 'DIRECTORY_TRASH' &&
      (mode == 0 ||
          mode == 4 && editableFile(item) && trashIdentity(item) != null);
  bool editableFile(Json item) => canEditFile(item);
  void filterFiles(String query) {
    final visible = listed
        .where((v) => _specName(v).toLowerCase().contains(query))
        .map(entryPath)
        .toSet();
    setState(() {
      fileFilter = query;
      selected.removeWhere((k, v) => !visible.contains(k));
      if (!visible.contains(selectionAnchor)) selectionAnchor = null;
    });
  }

  bool get active =>
      mounted &&
      scope == home.project &&
      api == home.api &&
      account == api.user &&
      !api.closed;
  void refreshProgress() {
    if (mounted) setState(() {});
  }

  bool refreshListing({bool background = false}) {
    if (!active || mode != 0 && mode != 4) return false;
    if (m.upload.isEmpty &&
        reviewingFiles == null &&
        !home.busy &&
        !reading &&
        !loadingRoots) {
      setState(() {
        preservePosition = background;
        invalidateSizes(keep: background);
        rev++;
      });
    }
    return true;
  }

  bool refreshIfIdle({bool transfer = false}) {
    if (fileFilter.isNotEmpty ||
        selected.isNotEmpty ||
        scanning.isNotEmpty ||
        loadingRoots ||
        saving != null ||
        m.queue != null ||
        reading ||
        m.upload.isNotEmpty ||
        reviewingFiles != null) {
      return false;
    }
    return refreshListing(background: !transfer);
  }

  bool reading = false;
  Future<List<Json>> readListing() async {
    reading = true;
    try {
      return await load(path);
    } finally {
      reading = false;
    }
  }

  void refresh() {
    if (active) {
      setState(() {
        invalidateSizes();
        fileFilter = '';
        selectionAnchor = null;
        selected.clear();
        rev++;
      });
    }
  }

  void newFolderTab(String value) {
    if (!active || mode != 0 || !_validPath(value)) return;
    if (m.folders.contains(value)) {
      m.currentFolder = m.folders.indexOf(value);
    } else {
      m.currentFolder = m.folders.length;
      m.folders.add(value);
    }
    browse(value);
  }

  Widget folderTabs() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final (i, folder) in m.folders.indexed)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Tooltip(
              message: folder.isEmpty ? 'All drives' : folder,
              child: InputChip(
                selected: m.currentFolder == i,
                label: Text(
                  folder.isEmpty
                      ? 'All drives'
                      : visibleDrives[folder.substring(
                              1,
                            )]?['specification']?['title'] ??
                            folder.split('/').last,
                ),
                onSelected: (_) {
                  if (i == m.currentFolder) return;
                  m.currentFolder = i;
                  browse(folder);
                },
                deleteButtonTooltipMessage: 'Close folder tab',
                onDeleted: () {
                  if (m.folders.length < 2) return;
                  m.folders.removeAt(i);
                  if (m.currentFolder > i ||
                      m.currentFolder == m.folders.length) {
                    m.currentFolder--;
                  }
                  browse(m.path);
                },
              ),
            ),
          ),
      ],
    ),
  );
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

  Future<void> upload([List<XFile>? dropped]) async {
    final dest = path;
    final files = dropped ?? await openFiles();
    if (path != dest || dest.isEmpty || mode != 0 || m.upload.isNotEmpty) {
      return;
    }
    if (!mounted || !active || files.isEmpty) return;
    if (files.any((v) => !_validName(v.name)) ||
        files.map((v) => v.name).toSet().length != files.length) {
      notice(context, 'Choose files with distinct valid names.');
      return;
    }
    await queueFiles(dest, files);
  }

  Future<void> create(String kind) async {
    final dest = path;
    final name = await _input(context, kind, 'Name', validate: _fileNameError);
    if (!mounted || name == null || !active) return;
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
      case 'Sensitivity':
        await sensitivity(id);
        return;
      case 'Favorite':
        await toggleFavorite(id);
        return;
      case 'Copy for paste':
      case 'Cut':
        rememberSelection([id], action == 'Cut');
        return;
      case 'Transfer to provider':
        return providerTransfer([id]);
      case 'Copy folder link':
        await copyWorkspaceLink(context, api, Destination.folder, id);
        return;
      case 'Copy path':
        await Clipboard.setData(ClipboardData(text: id));
        return;
      case 'Open with':
      case 'Compress folder':
      case 'Extract archive':
        await chooseFileApp(id, action);
        return;
      case 'Start job':
        await home.startApp(
          folder: folder ? id : null,
          file: folder ? null : id,
        );
        return;
      case 'Save or share':
      case 'Save to device':
      case 'Preview image':
        await localFile(id, image: action == 'Preview image');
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
      case 'Delete permanently':
        await permanent([id]);
        return;
      case 'Empty trash':
        await run(action, 'Permanently delete the contents of $id?', () async {
          await verifyTrashRoot(api, scope, id, () => active);
          if (!active) return;
          await api.bulk('files/emptyTrash', scope, {'id': id});
        });
        return;
      case 'Delete drive':
        final driveId = id.substring(1);
        final shown = visibleDrives[driveId];
        if (shown == null || !_deletableDrive(shown)) return;
        if (!await home.typedResourceCheck('drive', driveId) || !active) return;
        await run(
          action,
          '${_specName(shown)} · $id\nAll files in this drive will be permanently deleted.',
          () async {
            final fresh = await api.request(
              'files/collections/retrieve',
              project: scope,
              query: {'id': driveId, 'includeSupport': 'true'},
            );
            if (!active ||
                fresh['id'] != driveId ||
                fresh['owner'] is! Json ||
                fresh['owner']['project'] != scope ||
                !_deletableDrive(fresh) ||
                _specName(fresh) != _specName(shown)) {
              throw Problem(
                'Drive permissions or details changed. Review it again.',
              );
            }
            await api.removeResource('files/collections', scope, driveId);
          },
        );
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
        final picked = rename ? null : await destination(action, source: id);
        if (!active || !mounted) return;
        final value = rename
            ? await _input(
                context,
                action,
                'Name',
                initial: id.split('/').last,
                validate: (v) =>
                    _fileNameError(v, previous: id.split('/').last),
              )
            : picked?.path;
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
        await reviewFiles(
          action,
          [id],
          target,
          exact: true,
          to: picked?.scope,
          destinationLabel: picked?.label,
        );
    }
  }

  Future<List<Json>> load(String target) async {
    invalidateSizes(keep: preservePosition);
    preservePosition = false;
    final initialScan = scanId;
    if (mode == 0 && !api.demo) {
      await m.estimates.restore(api.origin, account, scope);
      if (!active || initialScan != scanId) return [];
    }
    if (!api.demo && (m.driveSort == null || m.sort == null)) {
      await restoreOrdering();
      if (!active || initialScan != scanId) return [];
    }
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
      if (mode == 0) {
        m.estimates.rememberDrives(listed, project: scope, account: account);
        if (m.estimates.hasMeasurements) unawaited(saveEstimates());
      }
      orderFiles();
      if (mode == 0 && listed.isNotEmpty) {
        final eager = ordering.startsWith('Name')
            ? listed.take(12).toList()
            : listed.toList();
        _rootReads.addAll(eager.map(entryPath));
        loadingRoots = true;
        unawaited(loadRoots(ticket, eager));
      }
      return listed;
    }
    if (mode == 0 && target.lastIndexOf('/') == 0) {
      final current = scanId;
      unawaited(
        loadIndexIfAvailable(target, current).then((changed) {
          if (changed && active && current == scanId && path == target) {
            orderFiles();
            refreshProgress();
          }
        }),
      );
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
      if (previewRows.isEmpty && result.isNotEmpty && page['next'] != null) {
        setState(() => previewRows = result.take(50).toList());
      }
      next = page['next'];
      if (next != null && !seen.add(next)) throw const FormatException();
    } while (next != null && next.isNotEmpty);
    final fresh = {
      for (final row in result)
        if (selectable(row)) entryPath(row): editableFile(row),
    };
    selected.removeWhere((key, _) => !fresh.containsKey(key));
    selected.updateAll((key, _) => fresh[key]!);
    if (!selected.containsKey(selectionAnchor)) selectionAnchor = null;
    previewRows = const [];
    final present = result.map(entryPath).toSet();
    calculated.removeWhere((key, _) => !present.contains(key));
    _estimated.retainAll(present);
    listed = result;
    if (mode == 0 && !api.demo) {
      unawaited(updateFromCache(target));
    }
    orderFiles();
    return result;
  }

  Widget fileRow(Json item, VoidCallback reload) {
    if (path.isEmpty && mode == 0) {
      return LayoutBuilder(
        builder: (_, constraints) =>
            _fileRow(item, reload, compactDrive: constraints.maxWidth < 580),
      );
    }
    return _fileRow(item, reload);
  }

  Widget _fileRow(Json item, VoidCallback reload, {bool compactDrive = false}) {
    final root = path.isEmpty, status = item['status'];
    final sizeLabel = root ? 'Drive size' : 'Folder size';
    final folder = root || status?['type'] == 'DIRECTORY';
    final id = entryPath(item);
    if (root && mode == 0 && ordering.startsWith('Name')) ensureRoot(item);
    final name = root ? _specName(item) : id.split('/').last;
    final trash = status?['icon'] == 'DIRECTORY_TRASH';
    final showDriveSize = root && mode == 0 && !trash && selected.isEmpty;
    final size = bytesFor(item);
    final estimate = folder && mode == 0 ? m.estimates[id] : null;
    final partial = folder && mode == 0 ? m.estimates.partial(id) : null;
    if ((estimate == null && partial == null ? null : providerBytes(item))
        case final int bytes) {
      checkSize(id, bytes);
    }
    final support = status?['resolvedSupport']?['support'];
    final edit = editableFile(item);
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
        if (estimate != null) estimateLabel(estimate),
        if (partial != null)
          'Partial scan · ${_driveSize(partial.bytes)} counted',
        _dateLabel(status?['modifiedAt']),
        if (root && mode == 4) 'Trash',
      ]),
      open: () async {
        final keys = HardwareKeyboard.instance;
        if (selectable(item) &&
            (selected.isNotEmpty ||
                keys.isMetaPressed ||
                keys.isControlPressed ||
                keys.isShiftPressed)) {
          toggle(id, edit);
          return;
        }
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
          if (mode == 0 && !trash && keys.isAltPressed) {
            newFolderTab(id);
          } else {
            browse(id);
          }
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
      leading: compactDrive && showDriveSize
          ? IconButton(
              color: blue,
              tooltip: sizeLabel,
              onPressed: () => indexActions(id, name, item),
              icon: const Icon(Icons.manage_search),
            )
          : null,
      trailing: selected.isNotEmpty && selectable(item)
          ? Checkbox(
              value: selected.containsKey(id),
              onChanged: (_) => toggle(id, edit),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showDriveSize && !compactDrive)
                  OutlinedButton.icon(
                    onPressed: () => indexActions(id, name, item),
                    icon: const Icon(Icons.manage_search),
                    label: Text(sizeLabel),
                  ),
                _actions(
                  [
                    if (!root &&
                        !trash &&
                        mode == 0 &&
                        edit &&
                        item['specification']?['product']?['provider'] ==
                            'ucloud')
                      'Sensitivity',
                    if (selectable(item)) 'Select',
                    'Copy path',
                    if (folder && !trash) 'Copy folder link',
                    if (folder && !trash && mode == 0) 'Open in new tab',
                    if (!root && !trash && mode == 0) ...[
                      'Favorite',
                      'Copy for paste',
                      if (edit) 'Cut',
                    ],
                    if (folder &&
                        !showDriveSize &&
                        ((!trash && mode == 0) ||
                            size != null ||
                            partial != null))
                      sizeLabel,
                    if ((trash || mode != 0) &&
                        folder &&
                        size == null &&
                        scanning.isEmpty)
                      'Calculate size',
                    if (mode == 0 && !trash) ...[
                      'Start job',
                      if (!root) ...[
                        'Open with',
                        if (folder) 'Compress folder',
                        if (!folder &&
                            archiveFormats.values.any(
                              (ext) => id.toLowerCase().endsWith(ext),
                            ))
                          'Extract archive',
                      ],
                    ],
                    if (!folder && !trash && mode == 0)
                      edit ? 'Edit text' : 'Preview text',
                    if (!folder && attachmentKind(id) == 'image')
                      'Preview image',
                    if (!folder)
                      _nativePicker ? 'Save to device' : 'Save or share',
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
                    if (root && mode == 0 && _deletableDrive(item))
                      'Delete drive',
                    if (!root &&
                        folder &&
                        mode == 0 &&
                        edit &&
                        !trash &&
                        support?['files']?['sharesSupported'] == true) ...[
                      'Share folder',
                      'Invitation links',
                    ],
                    if (folder &&
                        mode == 0 &&
                        !trash &&
                        !api.demo &&
                        support?['files']?['openInTerminal'] == true)
                      'Provider terminal',
                    if (folder && mode == 0 && !trash) 'Storage breakdown',
                    if (!root && !trash) ...[
                      'Copy',
                      if (folder && mode == 0) 'Transfer to provider',
                      if (edit) ...[
                        if (mode == 4) ...[
                          'Restore',
                          if (trashIdentity(item) != null) 'Delete permanently',
                        ] else ...[
                          'Rename',
                          'Move',
                          'Move to trash',
                        ],
                      ],
                    ],
                    if (trash && edit) 'Empty trash',
                  ],
                  (a) {
                    if (a == 'Edit text' || a == 'Preview text') {
                      _openDocument(
                        context,
                        api,
                        scope,
                        home.title,
                        id,
                        () => active,
                        writable: edit,
                        refresh: refresh,
                      );
                    } else if (a == sizeLabel) {
                      if (mode == 0 && !trash) {
                        unawaited(indexActions(id, name, item));
                      } else {
                        sizeDetails(name, id, item);
                      }
                    } else if (a == 'Open in new tab') {
                      newFolderTab(id);
                    } else if (a == 'Calculate size') {
                      calculateSizes([id]);
                    } else if (a == 'Select') {
                      toggle(id, edit);
                    } else if (a == 'Group access') {
                      home.resourceAccess('files/collections', item, reload);
                    } else if (a == 'Invitation links') {
                      folderLinks(id);
                    } else if (a == 'Share folder') {
                      shareFolder(item);
                    } else if (a == 'Provider terminal') {
                      _openInteractive(
                        context,
                        api,
                        scope,
                        home.title,
                        () => active,
                        folder: id,
                      );
                    } else if (a == 'Storage breakdown') {
                      treemap(id);
                    } else {
                      operate(a, id, folder: folder);
                    }
                  },
                  level: home.workspaceDetail,
                  group: !home.detail.full && home.workspaceDetail.full,
                ),
              ],
            ),
    );
  }

  void toggle(String id, bool edit) => setState(() {
    if (selected.isNotEmpty &&
        selectionAnchor != null &&
        HardwareKeyboard.instance.isShiftPressed) {
      final visible = listed
          .where(
            (v) =>
                selectable(v) &&
                _specName(v).toLowerCase().contains(fileFilter),
          )
          .toList();
      final start = visible.indexWhere((v) => entryPath(v) == selectionAnchor);
      final end = visible.indexWhere((v) => entryPath(v) == id);
      if (start >= 0 && end >= 0) {
        for (final v in visible.getRange(
          math.min(start, end),
          math.max(start, end) + 1,
        )) {
          selected[entryPath(v)] = editableFile(v);
        }
        return;
      }
    }
    if (selected.remove(id) == null) selected[id] = edit;
    selectionAnchor = selected.containsKey(id) ? id : null;
  });
  void rememberSelection(List<String> ids, bool move) {
    setState(() {
      clip.project = scope;
      clip.account = api.user;
      clip.paths
        ..clear()
        ..addAll(ids);
      clip.cut = move;
      selected.clear();
    });
    notice(context, 'Choose a destination folder, then Paste.');
  }

  Future<void> permanent(List<String> ids) async {
    if (!active || mode != 4 || ids.isEmpty) return;
    final folder = path;
    final items = [
      for (final entry in listed)
        if (ids.contains(entry['id'])) trashIdentity(entry),
    ].whereType<TrashItem>().toList();
    if (items.length != ids.length ||
        items.any((i) => !i.id.startsWith('$folder/'))) {
      notice(context, 'Check the selection and file timestamps.');
      return;
    }
    await runFileBatch(
      'Delete permanently',
      'This cannot be undone. Selected directories include all contents.\n${ids.join("\n")}',
      {
        for (final item in items)
          item.id: () async {
            await removeTrashItem(
              api,
              scope,
              item,
              () => active && path == folder,
            );
            return 'Removal accepted';
          },
      },
    );
  }

  Future<void> batch(String action, {bool paste = false}) async {
    final ids = (paste ? clip.paths : selected.keys).toList();
    if (action == 'Transfer to provider') return providerTransfer(ids);
    if (action == 'Delete permanently') return permanent(ids);
    if (action == 'Cut' || action == 'Copy for paste') {
      rememberSelection(ids, action == 'Cut');
      return;
    }
    if (action == 'Copy paths') {
      await Clipboard.setData(ClipboardData(text: ids.join('\n')));
      return;
    }
    final trash = action == 'Move to trash';
    final picked = trash || paste ? null : await destination(action);
    final dest = paste ? path : picked?.path;
    if (!mounted || !active || !trash && dest == null) return;
    if (!trash &&
        (!_validPath(dest!) ||
            (!paste && dest == path) ||
            ids.any((id) => id == '$dest/${id.split('/').last}') ||
            ids.any((id) => dest == id || dest.startsWith('$id/')))) {
      notice(context, 'Choose a different destination outside the selection.');
      return;
    }
    if (!trash) {
      await reviewFiles(
        action,
        ids,
        dest!,
        paste: paste,
        to: picked?.scope,
        destinationLabel: picked?.label,
      );
      return;
    }
    await runFileBatch(action, ids.join('\n'), {
      for (final id in ids)
        id: () async {
          await api.bulk('files/trash', scope, {'id': id});
          return 'Request accepted';
        },
    });
  }

  Widget toolbar(VoidCallback reload) {
    final sortingDrives = path.isEmpty;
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
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: path.isNotEmpty,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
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
            ],
          ),
        ),
        if (mode == 0 || path.isNotEmpty)
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: PopupMenuButton<String>(
                    tooltip: 'Sort',
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.sort),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              ordering.split(' ').first,
                              style: strong,
                            ),
                          ),
                          Icon(
                            ordering == 'Name' || ordering.endsWith('ascending')
                                ? Icons.arrow_upward
                                : Icons.arrow_downward,
                            size: 18,
                            semanticLabel: _fileOrders[ordering],
                          ),
                        ],
                      ),
                    ),
                    onSelected: (v) => chooseOrdering(sortingDrives, v),
                    itemBuilder: (_) => [
                      for (final entry in _fileOrders.entries)
                        CheckedPopupMenuItem(
                          value: entry.key,
                          checked: ordering == entry.key,
                          child: Text(entry.value),
                        ),
                    ],
                  ),
                ),
              ),
              if (mode == 0 && listed.isNotEmpty)
                IconButton(
                  tooltip: 'Storage treemap',
                  onPressed: path.isEmpty ? driveMap : () => treemap(path),
                  icon: const Icon(Icons.grid_view_rounded),
                ),
              if (mode == 0)
                IconButton(
                  tooltip: 'Transfers',
                  onPressed: home.busy || m.upload.isNotEmpty
                      ? null
                      : transfers,
                  icon: Badge(
                    isLabelVisible: m.queue != null,
                    child: const Icon(Icons.sync_alt),
                  ),
                ),
              MenuAnchor(
                menuChildren: [
                  if (mode == 0)
                    MenuItemButton(
                      onPressed: rescanDrives,
                      leadingIcon: const Icon(Icons.manage_search),
                      child: const Text('Rescan drive sizes'),
                    ),
                  if (mode == 0 && !api.demo)
                    MenuItemButton(
                      onPressed: showDeviceIndexes,
                      leadingIcon: const Icon(Icons.offline_pin_outlined),
                      child: const Text('Downloaded indexes'),
                    ),
                  if (mode == 0)
                    MenuItemButton(
                      onPressed: discardScanData,
                      leadingIcon: const Icon(Icons.delete_sweep_outlined),
                      child: const Text('Discard scan data'),
                    ),
                  if (mode == 0 && path.isEmpty && listed.isNotEmpty)
                    MenuItemButton(
                      onPressed: driveMap,
                      leadingIcon: const Icon(Icons.grid_view),
                      child: const Text('Compare drive sizes'),
                    ),
                  if (mode == 0)
                    MenuItemButton(
                      onPressed: () async {
                        final result = await _input(
                          context,
                          'Go to folder',
                          'UCloud path',
                          initial: path,
                          validate: (v) => _validPath(v)
                              ? null
                              : 'Enter an absolute UCloud path.',
                        );
                        if (result != null) browse(result);
                      },
                      leadingIcon: const Icon(Icons.edit_location_alt_outlined),
                      child: const Text('Go to path'),
                    ),
                  if (path.isNotEmpty) ...[
                    MenuItemButton(
                      onPressed: () => operate('Copy path', path),
                      leadingIcon: const Icon(Icons.copy),
                      child: const Text('Copy path'),
                    ),
                    MenuItemButton(
                      onPressed: () {
                        m.hidden = !m.hidden;
                        refresh();
                      },
                      leadingIcon: const Icon(Icons.visibility_outlined),
                      child: Text(
                        m.hidden ? 'Hide hidden files' : 'Show hidden files',
                      ),
                    ),
                  ],
                ],
                builder: (c, controller, _) => IconButton(
                  tooltip: 'File tools',
                  icon: const Icon(Icons.more_horiz),
                  onPressed: () => controller.isOpen
                      ? controller.close()
                      : controller.open(),
                ),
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
        if (_estimated.isNotEmpty && scanning.isEmpty && !loadingRoots)
          TextButton.icon(
            icon: const Icon(Icons.calculate_outlined),
            label: const Text('Recalculate previous estimates'),
            onPressed: () => calculateSizes(_estimated.toList()),
          ),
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
              if (mode == 0)
                OutlinedButton.icon(
                  onPressed: home.busy || reviewingFiles != null
                      ? null
                      : guidedTransfer,
                  icon: const Icon(Icons.drive_file_move_outline),
                  label: const Text('Guided transfer'),
                ),
              _actions(
                [
                  'Copy paths',
                  if (mode == 4) ...[
                    'Copy to folder',
                    if (selected.values.every((v) => v)) ...[
                      'Restore',
                      'Delete permanently',
                    ],
                  ] else ...[
                    'Copy for paste',
                    if (selected.values.every((v) => v)) 'Cut',
                    if (listed
                            .where(
                              (e) =>
                                  selected.containsKey(e['id']) &&
                                  e['status']?['type'] == 'DIRECTORY',
                            )
                            .length ==
                        selected.length)
                      'Transfer to provider',
                    'Copy to folder',
                    if (selected.values.every((v) => v)) ...[
                      'Move to folder',
                      'Move to trash',
                    ],
                  ],
                ],
                batch,
                level: home.workspaceDetail,
              ),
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
              _action('Find below', Icons.manage_search, findBelow),
              if (clip.paths.isNotEmpty && sourceName != null)
                InputChip(
                  label: Text(
                    'Paste ${clip.paths.length} · ${clip.cut ? "Move" : "Copy"}${clip.project == scope ? "" : " from $sourceName"}',
                  ),
                  onPressed: () => batch(
                    clip.cut ? 'Move to folder' : 'Copy to folder',
                    paste: true,
                  ),
                  onDeleted: () => setState(clip.paths.clear),
                ),
              _actions(
                ['New file', if (_nativePicker) 'Upload folder', 'Start job'],
                (a) => a == 'Upload folder'
                    ? uploadTree()
                    : a == 'New file'
                    ? create(a)
                    : operate(a, path, folder: true),
                level: home.workspaceDetail,
              ),
            ],
          ),
        if (m.upload.isNotEmpty)
          ListTile(
            title: Text(m.upload),
            trailing: TextButton(
              onPressed: () {
                m.cancel = true;
                saving?.close();
              },
              child: Text(
                saving != null
                    ? 'Cancel download'
                    : m.queue != null
                    ? 'Pause'
                    : 'Stop after file',
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => _DropFiles(
    label: mode == 0 && path.isNotEmpty && m.upload.isEmpty && !home.busy
        ? 'Upload to $path'
        : null,
    directory: (source) => uploadTree(source),
    receive: upload,
    child: switch (mode) {
      1 => favorites(),
      2 => shared(),
      3 => syncView(),
      _ => Column(
        children: [
          if (mode == 0 && m.folders.length > 1) folderTabs(),
          Expanded(
            child: _Directory(
              path.isEmpty ? 'Drives' : 'Files',
              readListing,
              (v) => _specName(v),
              fileRow,
              key: ValueKey(rev),
              scrollKey: PageStorageKey((account, scope, mode, path, m.hidden)),
              preview: previewRows,
              initialFilter: fileFilter,
              onFilter: filterFiles,
              actions: toolbar,
            ),
          ),
          if (reviewingFiles != null)
            ListTile(
              title: Text(
                'Checking permissions and names · $reviewingFiles items',
              ),
              trailing: TextButton(
                onPressed: () {
                  reviewGeneration++;
                  reviewProgress(null);
                },
                child: const Text('Cancel'),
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
    },
  );
}
