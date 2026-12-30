part of 'main.dart';

class _FolderBrowser extends StatefulWidget {
  final Configuration config;
  final bool pickFile, transfer, storageOnly, showMembers, guided;
  final String? sourceProvider;
  final String initial;
  const _FolderBrowser(
    this.config, {
    this.pickFile = false,
    this.transfer = false,
    this.guided = false,
    this.sourceProvider,
    this.showMembers = true,
    this.storageOnly = false,
    this.initial = '',
  });
  @override
  State<_FolderBrowser> createState() => _FolderBrowserState();
}

class _FolderBrowserState extends State<_FolderBrowser> {
  String path = '', filter = '';
  String? next;
  int revision = 0;
  bool loading = false, failed = false, listed = false;
  final seen = <String>{};
  final entries = <String, bool>{};

  StorageSources? get storage => widget.config.storage;
  late String scope = widget.config.project ?? '';
  String get title => storage?.names[scope] ?? widget.config.workspace;
  String? get project => scope == '' ? null : scope;
  String? warning;
  bool writing = false;
  @override
  void initState() {
    super.initState();
    final store = storage;
    if (store == null) return;
    final from = widget.initial.isEmpty ? store.lastPath : widget.initial;
    if (from.isNotEmpty) {
      scope = store.scope(from);
    }
    if (!store.listings.containsKey(scope)) {
      switchTo(scope);
    } else if (from.isNotEmpty &&
        (widget.initial.isEmpty || !widget.pickFile)) {
      open(from);
    } else if (from.isNotEmpty && from.lastIndexOf('/') > 0) {
      open(from.substring(0, from.lastIndexOf('/')));
    }
  }

  Future<void> switchTo(String key) async {
    final ticket = ++revision;
    setState(() {
      scope = key;
      failed = listed = false;
      seen.clear();
      warning = null;
      path = '';
      filter = '';
      next = null;
      entries.clear();
      loading = true;
    });
    try {
      await storage!.read(key, showMembers: widget.showMembers);
    } catch (e) {
      if (ticket == revision) {
        warning = e is Problem
            ? e.text
            : 'Drives unavailable. Check workspace access or sign in again.';
      }
    } finally {
      if (mounted && ticket == revision) setState(() => loading = false);
    }
  }

  Future<void> change() async {
    final store = storage!;
    try {
      await store.directory();
      if (!mounted) return;
      final result = await _workspacePicker(
        context,
        {
          for (final key in [...store.recent, ...store.names.keys])
            if (store.names.containsKey(key)) key: store.names[key]!,
        },
        scope,
        'Browse folders in',
      );
      if (result != null && mounted) await switchTo(result);
    } catch (_) {
      if (mounted) notice(context, 'Cannot list workspaces. Check sign-in.');
    }
  }

  void choose(String value) {
    storage?.choose(scope, value, file: widget.pickFile);
    Navigator.pop(context, value);
  }

  Future<void> create(String kind) async {
    if (writing ||
        loading ||
        path.isEmpty ||
        storage?.agent != false ||
        widget.config.api.demo) {
      return;
    }
    setState(() => writing = true);
    try {
      String name = '';
      final uploading = kind == 'Upload files';
      final files = uploading ? await openFiles() : <XFile>[];
      if (uploading && files.isEmpty) return;
      if (files.map((f) => f.name).toSet().length != files.length) {
        throw Problem('Choose files with distinct names.');
      }
      if (!mounted) return;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: Text(kind),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Write to $title › $path. This is separate from starting a job. Existing files will not be replaced.',
              ),
              if (uploading)
                Text(files.map((file) => file.name).join('\n'))
              else
                TextField(
                  autofocus: true,
                  onChanged: (v) => name = v.trim(),
                  decoration: const InputDecoration(labelText: 'Name'),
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
              child: Text(uploading ? 'Upload' : 'Create'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      final inputs = <String, XFile?>{
        if (!uploading) name: null,
        for (final file in files) file.name: file,
      };
      for (final name in inputs.keys) {
        if (name.isEmpty ||
            name == '.' ||
            name == '..' ||
            name.contains('/') ||
            name.contains('\u0000')) {
          throw Problem('Choose a valid name.');
        }
      }
      for (final input in inputs.entries) {
        if (!mounted || widget.config.api.closed) return;
        final id = '$path/${input.key}';
        if (kind == 'New folder') {
          await widget.config.api.bulk('files/folder', project, {
            'id': id,
            'conflictPolicy': 'REJECT',
          });
        } else {
          await _uploadInput(widget.config.api, project, id, input.value);
        }
      }
      if (mounted) await open(path);
    } catch (e) {
      if (mounted) {
        notice(context, '${message(e)} Check this folder before retrying.');
      }
    } finally {
      if (mounted) setState(() => writing = false);
    }
  }

  Future<void> shortcut(String kind) async {
    final fav = kind == 'Favorites';
    final ticket = ++revision;
    setState(() => loading = true);
    try {
      final options = await storage!.shortcuts(
        scope,
        favorites: fav,
        files: widget.pickFile,
        providerName: widget.config.product['category']?['provider'],
      );
      if (!mounted || ticket != revision) return;
      final result = await showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
          title: Text('$kind · $title'),
          children: [
            if (options.isEmpty)
              const Padding(
                padding: EdgeInsets.all(14),
                child: Text('No accessible items on the selected provider.'),
              ),
            for (final path in options.keys)
              ListTile(
                leading: Icon(
                  options[path]!
                      ? Icons.folder_outlined
                      : Icons.insert_drive_file_outlined,
                ),
                title: Text(
                  fav
                      ? path
                      : storage!.titles(scope)[path.substring(1)] ?? path,
                ),
                subtitle: fav ? null : Text(path),
                onTap: () => Navigator.pop(c, path),
              ),
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
          ],
        ),
      );
      if (result == null || !mounted || ticket != revision) return;
      if (options[result] == true) {
        await open(result);
      } else {
        choose(result);
      }
    } catch (_) {
      if (mounted) {
        notice(context, '$kind unavailable. Check your workspace permissions.');
      }
    } finally {
      if (mounted && ticket == revision) setState(() => loading = false);
    }
  }

  Future<void> open(String target, {bool more = false}) async {
    final ticket = ++revision;
    setState(() {
      if (!more) {
        path = target;
        listed = false;
        filter = '';
        next = null;
        entries.clear();
        seen.clear();
      }
      loading = target.isNotEmpty;
      failed = false;
    });
    if (target.isEmpty) return;
    try {
      final page = await _readFolder(widget.config.api, project, target, next);
      if (!mounted || ticket != revision) return;
      final String? cursor = page['next'];
      if (cursor != null && cursor.isNotEmpty && seen.contains(cursor)) {
        throw const FormatException();
      }
      final items = <String, bool>{};
      for (final file in rows(page['items'])) {
        final id = file['id'], type = file['status']?['type'];
        if (type == 'DIRECTORY' || (widget.pickFile && type == 'FILE')) {
          items[id] = type == 'DIRECTORY';
        }
      }
      listed = true;
      entries.addAll(items);
      next = cursor == '' ? null : cursor;
      if (next != null) seen.add(next!);
    } catch (_) {
      if (mounted && ticket == revision) failed = true;
    } finally {
      if (mounted && ticket == revision) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final drives = warning != null || (loading && path.isEmpty)
        ? <String, String>{}
        : storage?.titles(scope) ?? config.drives;
    final provider = config.product['category']?['provider'];
    final root = path.isEmpty;
    final options = root
        ? {for (final id in drives.keys) '/$id': true}
        : entries;
    String label(String key) =>
        root ? drives[key.substring(1)]! : key.split('/').last;
    final keys =
        options.keys
            .where((id) => label(id).toLowerCase().contains(filter))
            .toList()
          ..sort((a, b) => label(a).compareTo(label(b)));
    final parts = path.split('/').skip(1).toList();
    void up() => open(path.substring(0, path.lastIndexOf('/')));
    return PopScope(
      canPop: root && !writing,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !root && !writing) up();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(
            onPressed: writing
                ? null
                : () {
                    if (root) {
                      Navigator.pop(context);
                    } else {
                      up();
                    }
                  },
          ),
          actions: [
            IconButton(
              tooltip: 'Cancel',
              onPressed: writing ? null : () => Navigator.pop(context),
              icon: const Icon(Icons.close),
            ),
            if (root && storage?.agent == false)
              PopupMenuButton<String>(
                tooltip: 'Storage shortcuts',
                enabled: !loading,
                icon: const Icon(Icons.star_outline),
                onSelected: shortcut,
                itemBuilder: (_) => [
                  for (final k in [
                    'Favorites',
                    if (project != null) 'Member files',
                  ])
                    PopupMenuItem(value: k, child: Text(k)),
                ],
              ),
            if (!root)
              IconButton(
                tooltip: 'View drives',
                icon: const Icon(Icons.storage),
                onPressed: writing ? null : () => open(''),
              ),
            if (!root &&
                !widget.transfer &&
                !widget.guided &&
                storage?.agent == false &&
                !config.api.demo)
              PopupMenuButton<String>(
                enabled: !writing && !loading,
                onSelected: create,
                itemBuilder: (_) => [
                  for (final k in ['New folder', 'New file', 'Upload files'])
                    PopupMenuItem(value: k, child: Text(k)),
                ],
              ),
          ],
          title: Text(
            widget.transfer
                ? 'Transfer destination'
                : widget.pickFile
                ? 'Choose file'
                : 'Browse folders',
          ),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: CustomScrollView(
                key: ValueKey((scope, path)),
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: panel(
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (widget.guided)
                                _FlowHeading(
                                  1,
                                  _fileSteps,
                                  'From ${config.workspace} · Switch workspaces below and choose a writable folder. Permissions will be checked before review.',
                                )
                              else if (widget.transfer)
                                Text(
                                  'Transfer from · ${config.workspace}',
                                  style: strong,
                                )
                              else if (!widget.storageOnly &&
                                  config.product.isNotEmpty)
                                Text(
                                  'Run and charge to · ${config.workspace}',
                                  style: strong,
                                ),
                              if (storage != null && !storage!.agent)
                                OutlinedButton.icon(
                                  onPressed: writing ? null : change,
                                  icon: const Icon(Icons.swap_horiz),
                                  label: Text('Browse folders in · $title'),
                                )
                              else
                                Text(title, style: strong),
                              if (writing) const LinearProgressIndicator(),
                              if (warning != null)
                                TextButton(
                                  onPressed: () => switchTo(scope),
                                  child: Text('$warning Retry'),
                                ),
                              if (!root)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(Icons.arrow_upward),
                                  title: Text(
                                    [
                                      drives[parts.first] ?? parts.first,
                                      ...parts.skip(1),
                                    ].join(' / '),
                                  ),
                                  subtitle: const Text('Up one level'),
                                  onTap: writing ? null : up,
                                ),
                              TextField(
                                key: ValueKey((scope, path)),
                                decoration: InputDecoration(
                                  prefixIcon: const Icon(Icons.search),
                                  labelText: root
                                      ? 'Filter drives'
                                      : 'Filter loaded items',
                                ),
                                onChanged: (v) =>
                                    setState(() => filter = v.toLowerCase()),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (loading)
                    const SliverToBoxAdapter(child: LinearProgressIndicator()),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    sliver: SliverList.builder(
                      itemCount: keys.length + 1,
                      itemBuilder: (context, j) {
                        if (j == keys.length) {
                          return Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              children: [
                                if (failed) ...[
                                  Text(
                                    listed ? 'Could not load more items.' : 'Could not list this folder. You can also enter its path manually.',
                                  ),
                                  TextButton(
                                    onPressed: () => open(path, more: true),
                                    child: const Text('Retry'),
                                  ),
                                ] else if (!loading) ...[
                                  if (keys.isEmpty && warning == null)
                                    Text(
                                      root
                                          ? 'No matching drives.'
                                          : widget.pickFile
                                          ? 'No matching items.'
                                          : 'No subfolders found.',
                                    ),
                                  if (next != null && !writing)
                                    TextButton(
                                      onPressed: () => open(path, more: true),
                                      child: const Text('Load more'),
                                    ),
                                ],
                              ],
                            ),
                          );
                        }
                        final key = keys[j], folder = options[key]!;
                        final host = root
                            ? storage?.provider(
                                storage?.listings[scope]?[key.substring(1)],
                              )
                            : null;
                        final incompatible = widget.transfer
                            ? host != null &&
                                  host.isNotEmpty &&
                                  host == widget.sourceProvider
                            : provider != null &&
                                  host != null &&
                                  host != provider;
                        return ListTile(
                          leading: Icon(
                            root
                                ? Icons.storage
                                : folder
                                ? Icons.folder_outlined
                                : Icons.insert_drive_file_outlined,
                            color: blue,
                          ),
                          enabled: !writing && !incompatible,
                          title: Text(label(key)),
                          subtitle: root
                              ? Text(
                                  [
                                    'Drive ${key.substring(1)}',
                                    ?host,
                                    if (incompatible)
                                      widget.transfer
                                          ? 'Use Copy on this provider'
                                          : 'Requires $provider',
                                  ].join(' · '),
                                )
                              : null,
                          trailing: folder
                              ? const Icon(Icons.chevron_right)
                              : null,
                          onTap: () => folder ? open(key) : choose(key),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: root || widget.pickFile
            ? null
            : _launchFooter(
                path,
                FilledButton(
                  onPressed: writing || loading || !listed
                      ? null
                      : () => choose(path),
                  child: Text(
                    parts.length == 1 ? 'Use entire drive' : 'Use folder',
                  ),
                ),
              ),
      ),
    );
  }
}

class _MountEditor extends StatefulWidget {
  final Configuration config;
  final Json? existing;
  const _MountEditor(this.config, this.existing);
  @override
  State<_MountEditor> createState() => _MountEditorState();
}

class _MountEditorState extends State<_MountEditor> {
  late Json item = {
    'type': 'file',
    'path': '',
    'readOnly': false,
    ...?widget.existing,
  };
  String? error;
  void save() {
    try {
      JobOptions.checkPath(item, 'mounted folder');
      if (item['mountPath'] == '') item.remove('mountPath');
      Navigator.pop(context, item);
    } on Problem catch (e) {
      setState(() => error = e.text);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.existing == null ? 'Add folder' : 'Edit folder'),
    ),
    body: _launchBody([
      _launchCard(widget.config.workspace, [
        _BrowsePath(widget.config, item, 'Mounted folder'),
        const SizedBox(height: 14),
        _destinationField(item),
        const SizedBox(height: 12),
        _MountAccess(item),
        if (error != null) _launchNote(error!, warning: true),
      ]),
      if (widget.existing != null)
        TextButton.icon(
          onPressed: () => Navigator.pop(context, <String, dynamic>{}),
          icon: const Icon(Icons.remove_circle_outline),
          label: const Text('Remove mount'),
        ),
    ]),
    bottomNavigationBar: _launchFooter(
      'Draft only',
      FilledButton(onPressed: save, child: const Text('Save folder')),
    ),
  );
}

class _MountAccess extends StatefulWidget {
  final Json item;
  const _MountAccess(this.item);
  @override
  State<_MountAccess> createState() => _MountAccessState();
}

class _MountAccessState extends State<_MountAccess> {
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      for (final readOnly in [false, true])
        ChoiceChip(
          showCheckmark: false,
          label: Text(readOnly ? 'Read only' : 'Read & write'),
          selected: (widget.item['readOnly'] == true) == readOnly,
          onSelected: (_) => setState(() => widget.item['readOnly'] = readOnly),
        ),
    ],
  );
}

class _BrowsePath extends StatefulWidget {
  final Configuration config;
  final Json item;
  final String label;
  final bool pickFile;
  const _BrowsePath(
    this.config,
    this.item,
    this.label, {
    this.pickFile = false,
  });
  @override
  State<_BrowsePath> createState() => _BrowsePathState();
}

class _BrowsePathState extends State<_BrowsePath> {
  int revision = 0;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.config.drives.isNotEmpty || widget.config.storage != null)
        OutlinedButton.icon(
          icon: const Icon(Icons.folder_open),
          label: Text(widget.pickFile ? 'Browse files' : 'Browse folders'),
          onPressed: () async {
            final path = await Navigator.push<String>(
              context,
              MaterialPageRoute(
                builder: (_) => _FolderBrowser(
                  widget.config,
                  initial: widget.item['path'] ?? '',
                  pickFile: widget.pickFile,
                ),
              ),
            );
            if (mounted && path != null) {
              setState(() {
                widget.item['path'] = path;
                revision++;
              });
            }
          },
        ),
      const SizedBox(height: 10),
      if (widget.pickFile &&
          _validPath(widget.item['path'] ?? '') &&
          widget.config.storage?.agent != true)
        OutlinedButton.icon(
          icon: const Icon(Icons.edit_note),
          label: const Text('Open text editor'),
          onPressed: () async {
            final config = widget.config;
            final String path = widget.item['path'];
            final key = config.storage?.scope(path) ?? config.project ?? '';
            final scope = key.isEmpty ? null : key;
            try {
              final file = await config.api.request(
                'files/retrieve',
                project: scope,
                query: {'id': path},
              );
              if (!context.mounted || file['id'] != path) return;
              await _openDocument(
                context,
                config.api,
                scope,
                config.storage?.label(path) ?? config.workspace,
                path,
                () => mounted && !config.api.closed,
                writable: _edits(file),
              );
            } catch (_) {
              if (context.mounted) notice(context, 'Cannot open this file.');
            }
          },
        ),
      DrivePath(
        widget.item,
        widget.config.storage == null
            ? widget.config.drives
            : {
                ...widget.config.drives,
                for (final e in widget.config.storage!.sources.entries)
                  e.key:
                      '${widget.config.storage!.names[e.value]} › ${widget.config.storage!.titles(e.value)[e.key] ?? e.key}',
              },
        widget.label,
        key: ValueKey(revision),
      ),
    ],
  );
}

Widget _destinationField(Json item) => TextFormField(
  initialValue: item['mountPath'],
  onChanged: (v) => item['mountPath'] = v,
  decoration: const InputDecoration(
    labelText: 'Path inside job (optional)',
    hintText: 'Provider default',
  ),
);
