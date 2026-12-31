part of 'main.dart';

bool _deletableDrive(Json item) =>
    _administers(item) &&
    item['specification']?['product']?['id'] != null &&
    item['specification']['product']['id'] != 'share' &&
    item['status']?['resolvedSupport']?['support']?['collection']?['usersCanDelete'] ==
        true;

const archiveFormats = {
  'ZIP': '.zip',
  'GZIP': '.tar.gz',
  'XZ': '.tar.xz',
  '7Z': '.7z',
};

extension _DriveServices on _DrivesState {
  Future<void> chooseFileApp(String path, String action) async {
    try {
      final compress = action == 'Compress folder',
          extract = action == 'Extract archive';
      final choices = <String, String>{};
      if (compress) {
        for (final e in archiveFormats.entries) {
          choices[e.key] = '${path.split("/").last}${e.value}';
        }
      } else if (extract) {
        choices['unarchiver'] = 'Extract in parent folder';
      } else {
        String? next;
        final seen = <String>{};
        do {
          final page = await api.request(
            'hpc/apps/openWith',
            project: scope,
            body: {
              'files': [path],
              'itemsPerPage': 50,
              'next': ?next,
            },
          );
          if (!active) return;
          for (final item in rows(page['items'])) {
            final meta = item['metadata'];
            if (meta?['name'] is String && meta?['version'] is String) {
              choices['${meta['name']}:${meta['version']}'] =
                  '${meta["title"] ?? meta["name"]} · ${meta["version"]}';
            }
          }
          next = page['next'];
        } while (next != null && next.isNotEmpty && seen.add(next));
      }
      if (!mounted || !active) return;
      if (choices.isEmpty) {
        notice(
          context,
          'No compatible applications found. Use Start job to select one manually.',
        );
        return;
      }
      final app = await showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
          title: Text(action),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                '${home.title}\n$path\n\nReview the machine, time and writable parent folder in New job. Existing outputs depend on the selected application.',
              ),
            ),
            for (final e in choices.entries)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, e.key),
                child: Text(e.value),
              ),
          ],
        ),
      );
      if (app == null || !active) return;
      await home.startApp(
        application: compress ? 'archiver' : app,
        file: path,
        openWith: true,
        archiveFormat: compress ? app : null,
      );
    } catch (e) {
      if (mounted && active) notice(context, message(e));
    }
  }

  Future<({String path, String? scope, String label})?> destination(
    String action, {
    String? source,
  }) async {
    final manual = await showDialog<bool>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('$action to'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Choose folder'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Enter path'),
          ),
        ],
      ),
    );
    if (manual == null || !mounted || !active) return null;
    if (manual) {
      final value = await _input(
        context,
        action,
        source == null ? 'Destination folder' : 'Full destination path',
        initial: source ?? path,
      );

      return value == null
          ? null
          : (path: value, scope: scope, label: home.title);
    }
    try {
      final store = StorageSources(api, scope, home.title, false);
      final folder = await _pickStorageFile(
        context,
        store,
        folder: true,
        showMembers: m.showMembers ?? true,
      );
      if (!active || folder == null) return null;
      final key = store.scope(folder);
      return (
        path: source == null ? folder : '$folder/${source.split("/").last}',
        scope: key.isEmpty ? null : key,
        label: store.label(folder),
      );
    } catch (e) {
      if (mounted && active) notice(context, message(e));
      return null;
    }
  }

  Future<void> folderLinks(String path) async {
    const route = 'shares/links';
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (screen) => Scaffold(
          appBar: AppBar(title: const Text('Folder invitation links')),
          body: SafeArea(
            child: _Directory(
              'links',
              () async {
                if (!active) {
                  throw Problem('Reopen the folder in its workspace.');
                }
                return api.list(
                  '$route/browse',
                  project: scope,
                  query: {'path': path},
                );
              },
              (item) => (item['permissions'] as List).join(' '),
              (item, reload) {
                final token = item['token'], expiration = item['expires'];
                if (token is! String || token.isEmpty || expiration is! int) {
                  return const Text('Link unavailable');
                }
                final expiry = DateTime.fromMillisecondsSinceEpoch(expiration);
                final write = (item['permissions'] as List).contains('EDIT');
                final live = expiry.isAfter(DateTime.now());
                Future<void> change(bool revoke) async {
                  if (!active) return;
                  final done = await home.reviewed(
                    revoke
                        ? 'Revoke invitation'
                        : write
                        ? 'Make read only'
                        : 'Allow editing',
                    '$path\nExpires $expiry\nThis affects future invitations. Check existing shares separately.',
                    () async {
                      if (!active) throw Problem('Reopen the workspace.');
                      await api.request(
                        revoke ? '$route/delete' : '$route/update',
                        project: scope,
                        body: {
                          'path': path,
                          'token': token,
                          if (!revoke)
                            'permissions': ['READ', if (!write) 'EDIT'],
                        },
                      );
                    },
                  );
                  if (done && screen.mounted && active) reload();
                }

                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          write ? 'Read and write' : 'Read only',
                          style: strong,
                        ),
                        Text('${live ? "Expires" : "Expired"} $expiry'),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (live)
                              OutlinedButton.icon(
                                icon: const Icon(Icons.copy),
                                label: const Text('Copy link'),
                                onPressed: () async {
                                  if (!active ||
                                      !expiry.isAfter(DateTime.now())) {
                                    return;
                                  }
                                  await Clipboard.setData(
                                    ClipboardData(
                                      text:
                                          '${api.origin}/app/shares/invite/${Uri.encodeComponent(token)}',
                                    ),
                                  );
                                  if (screen.mounted) {
                                    notice(screen, 'Invitation link copied');
                                  }
                                },
                              ),
                            if (live)
                              OutlinedButton(
                                onPressed: () => change(false),
                                child: Text(
                                  write ? 'Make read only' : 'Allow editing',
                                ),
                              ),
                            OutlinedButton(
                              onPressed: () => change(true),
                              child: const Text('Revoke'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
              actions: (reload) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(home.title, style: strong),
                  Text(path),
                  FilledButton.icon(
                    icon: const Icon(Icons.add_link),
                    label: const Text('Create invitation'),
                    onPressed: () async {
                      if (!active) return;
                      final done = await home.reviewed(
                        'Create invitation link',
                        '$path\nAnyone with the link can accept this invitation until it expires.',
                        () async {
                          if (!active) throw Problem('Reopen the workspace.');
                          await api.request(
                            route,
                            project: scope,
                            body: {'path': path},
                          );
                        },
                      );
                      if (done && screen.mounted && active) reload();
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> toggleFavorite(String path) async {
    try {
      final existing = (await api.list(
        'files/metadata/browse',
        project: scope,
        query: const {'filterActive': 'true', 'filterTemplate': 'Favorite'},
      )).where((v) => v['path'] == path).firstOrNull;
      if (!active) return;
      if (existing != null) {
        final id = existing['metadata']?['id'];
        if (id is! String || id.isEmpty) throw Problem('Favorite unavailable.');
        await run(
          'Remove favorite',
          path,
          () => api.removeResource('files/metadata', scope, id),
        );
        return;
      }
      final templates = await api.list(
        'files/metadataTemplates/browse',
        project: scope,
        query: const {'filterName': 'favorite'},
      );
      final template = templates
          .where(
            (v) => '${v["specification"]?["name"]}'.toLowerCase() == 'favorite',
          )
          .single;
      await run('Add favorite', path, () async {
        await api.bulk('files/metadata', scope, {
          'fileId': path,
          'metadata': {
            'document': {'favorite': true},
            'version': '1.0.0',
            'changeLog': 'Add favorite',
            'templateId': template['id'],
          },
        });
      });
    } catch (e) {
      if (mounted && active) notice(context, message(e));
    }
  }

  Future<void> findBelow() async {
    final folder = path, hidden = m.hidden;
    final query = await _input(
      context,
      'Search subfolders',
      'Filename contains',
    );
    if (!mounted || query == null || !active || folder != path) return;
    final result = await Navigator.push<Json>(
      context,
      MaterialPageRoute(
        builder: (_) => _TreeSearch(api, scope, folder, hidden, query),
      ),
    );
    if (!active || result == null) return;
    final String id = result['id'];
    browse(
      result['status']?['type'] == 'DIRECTORY'
          ? id
          : id.substring(0, id.lastIndexOf('/')),
    );
  }

  Widget favorites() => _Directory(
    'Favorites',
    () => api.list(
      'files/metadata/browse',
      project: scope,
      query: const {'filterActive': 'true', 'filterTemplate': 'Favorite'},
    ),
    (v) => v['path'] ?? '',
    (v, reload) {
      final String id = v['path'] ?? '';
      return _entry(
        Icons.star_outline,
        id.split('/').last,
        id,
        trailing: IconButton(
          tooltip: 'Remove favorite',
          icon: const Icon(Icons.star),
          onPressed: () => toggleFavorite(id),
        ),
        open: () async {
          try {
            final file = await api.request(
              'files/retrieve',
              project: scope,
              query: {'id': id},
            );
            if (file['id'] != id) throw Problem('Favorite unavailable.');
            browse(
              file['status']?['type'] == 'DIRECTORY'
                  ? id
                  : id.substring(0, id.lastIndexOf('/')),
              files: true,
            );
          } catch (e) {
            if (mounted && active) notice(context, message(e));
          }
        },
      );
    },
  );
  Widget shared() {
    final out = m.outgoing;
    return _Directory(
      out ? 'Outgoing shares' : 'Incoming shares',
      () async {
        if (!out) {
          return api.list(
            'shares/browse',
            project: scope,
            query: const {'filterIngoing': 'true'},
          );
        }
        return [
          for (final group in await api.list(
            'shares/browseOutgoing',
            project: scope,
          ))
            for (final preview in rows(group['sharePreview']))
              {
                'specification': {
                  ...preview,
                  'sourceFilePath': group['sourceFilePath'],
                },
                'id': preview['shareId'],
                'status': {'state': preview['state']},
              },
        ];
      },
      (v) =>
          '${v['specification']?['sourceFilePath']} ${v['specification']?['sharedWith']}',
      (item, reload) {
        final spec = item['specification'],
            state = item['status']?['state'],
            id = item['id'],
            target = item['status']?['shareAvailableAt'];
        final path = spec['sourceFilePath'] ?? 'Shared folder';
        final person = out ? spec['sharedWith'] : item['owner']?['createdBy'];
        return _entry(
          Icons.folder_shared_outlined,
          path,
          _describe([person, state, spec['permissions']?.join(', ')]),
          open: out && _validPath(path)
              ? () => browse(path, files: true)
              : target is String && _validPath(target)
              ? () => browse(target, files: true)
              : null,
          trailing:
              out || state == 'PENDING' || incomingShare(item, api.user) != null
              ? _actions(
                  out
                      ? ['Read only', 'Read and write', 'Revoke']
                      : state == 'PENDING'
                      ? ['Approve', 'Reject']
                      : ['Leave share'],
                  (action) => run(
                    action,
                    action == 'Leave share'
                        ? '$path · $person\nYou will lose access through this share. The owner keeps the source folder.'
                        : '$path · $person',
                    () async {
                      if (action == 'Leave share') {
                        await leaveShare(api, scope, item, () => active);
                      } else if (action == 'Revoke') {
                        await api.removeResource('shares', scope, id);
                      } else if (out) {
                        await api.bulk('shares/permissions', scope, {
                          'id': id,
                          'permissions': [
                            'READ',
                            if (action == 'Read and write') 'EDIT',
                          ],
                        });
                      } else {
                        await api.bulk(
                          'shares/${action.toLowerCase()}',
                          scope,
                          {'id': id},
                        );
                      }
                    },
                  ),
                )
              : null,
        );
      },
      key: ValueKey((out, rev)),
      actions: (_) =>
          Subtabs(const ['Shared with me', 'Shared by me'], out ? 1 : 0, (i) {
            m.outgoing = i == 1;
            refresh();
          }),
    );
  }

  Widget syncView() {
    if (scope != null) {
      return const Center(
        child: Text('Switch to My workspace to manage synchronization.'),
      );
    }
    return _Directory(
      'Synchronization providers',
      () async {
        final products =
            (await api.request('jobs/retrieveProducts'))['productsByProvider']
                as Map? ??
            {};
        return [
          for (final e in products.entries)
            if (rows(e.value).any((v) => v['product']?['name'] == 'syncthing'))
              {'name': e.key},
        ];
      },
      _specName,
      (item, reload) {
        final provider = _specName(item);
        final query = {'provider': provider, 'productId': 'syncthing'};
        return _entry(
          Icons.sync,
          provider,
          'Syncthing · Devices and folders',
          open: () async {
            try {
              final reply = await api.request(
                'iapps/syncthing/retrieve',
                query: query,
              );
              if (!mounted || !active) return;
              final Json config = reply['config'];
              final devices = rows(config['devices']),
                  folders = rows(config['folders']);
              Future<void> update(
                String action,
                String detail,
                List<Json> next, {
                List<Json>? synced,
              }) async {
                await run(
                  action,
                  '$provider · $detail\nThis may start the synchronization service and consume resources.',
                  () async {
                    if (reply['etag'] is! String) {
                      throw Problem('Reload synchronization settings.');
                    }
                    await api.request(
                      'iapps/syncthing/update',
                      body: {
                        ...query,
                        'expectedETag': reply['etag'],
                        'config': {
                          ...config,
                          'devices': next,
                          'folders': ?synced,
                        },
                      },
                    );
                  },
                );
              }

              await showDialog<void>(
                context: context,
                builder: (dialog) => StatefulBuilder(
                  builder: (_, change) => AlertDialog(
                    title: Text(provider),
                    scrollable: true,
                    content: SizedBox(
                      width: 510,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ExpansionTile(
                            title: const Text('Server & recovery'),
                            children: [
                              const Text(
                                'Add a local device ID and a folder on this provider. Accept the server and folder invitations on each device.',
                              ),
                              _action(
                                'Server status and ID',
                                Icons.dns_outlined,
                                () => syncStatus(provider),
                              ),
                              if (home.workspaceDetail.full &&
                                  reply['etag'] is String &&
                                  (reply['etag'] as String).isNotEmpty)
                                _action(
                                  'Reset synchronization',
                                  Icons.restart_alt,
                                  () async {
                                    Navigator.pop(dialog);
                                    await run(
                                      'Reset synchronization',
                                      '$provider · My workspace\nRemove all ${devices.length} device associations and ${folders.length} folder registrations. Files are retained. Setup must be repeated and running the service may incur charges.',
                                      () async {
                                        final fresh = await api.request(
                                          'iapps/syncthing/retrieve',
                                          query: query,
                                        );
                                        if (!active ||
                                            scope != null ||
                                            !api.personalAvailable ||
                                            fresh['etag'] != reply['etag']) {
                                          throw Problem(
                                            'Configuration changed. Reopen synchronization.',
                                          );
                                        }
                                        await api.request(
                                          'iapps/syncthing/reset',
                                          body: {
                                            ...query,
                                            'expectedETag': reply['etag'],
                                          },
                                        );
                                      },
                                    );
                                  },
                                ),
                            ],
                          ),
                          Subtabs(
                            const ['Devices', 'Folders'],
                            m.syncTab,
                            (i) => change(() => m.syncTab = i),
                            counts: ['${devices.length}', '${folders.length}'],
                          ),
                          if (m.syncTab == 1) ...[
                            if (folders.isEmpty)
                              const Text('No synchronized folders.'),
                            for (final f in folders)
                              ListTile(
                                leading: const Icon(Icons.folder_outlined),
                                title: SelectableText(
                                  f['ucloudPath'] ?? 'Path unavailable',
                                ),
                                trailing: IconButton(
                                  tooltip: 'Stop syncing',
                                  icon: const Icon(Icons.sync_disabled),
                                  onPressed: () async {
                                    Navigator.pop(dialog);
                                    await update(
                                      'Stop syncing',
                                      '${f["ucloudPath"]}\nFiles will not be deleted.',
                                      devices,
                                      synced: folders
                                          .where((v) => v != f)
                                          .toList(),
                                    );
                                  },
                                ),
                              ),
                            _action('Choose folder', Icons.folder_open, () async {
                              Navigator.pop(dialog);
                              final storage = StorageSources(
                                api,
                                null,
                                home.title,
                                true,
                              );
                              try {
                                await storage.read('', details: true);
                                if (!mounted || !active) return;
                                final eligible =
                                    Map<String, Json>.from(
                                      storage.listings[''] ?? {},
                                    )..removeWhere(
                                      (_, d) => storage.provider(d) != provider,
                                    );
                                final folder = await Navigator.push<String>(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => _FolderBrowser(
                                      Configuration(
                                        JobOptions(),
                                        {},
                                        api: api,
                                        project: null,
                                        workspace: home.title,
                                        drives: {
                                          for (final e in eligible.entries)
                                            e.key: e
                                                .value['specification']['title'],
                                        },
                                      ),
                                    ),
                                  ),
                                );
                                if (!mounted || !active || folder == null) {
                                  return;
                                }
                                if (!eligible.containsKey(
                                      folder.split('/').elementAtOrNull(1),
                                    ) ||
                                    folders.any(
                                      (v) => v['ucloudPath'] == folder,
                                    )) {
                                  notice(
                                    context,
                                    'Choose a different folder on $provider.',
                                  );
                                  return;
                                }
                                await update(
                                  'Synchronize folder',
                                  '$folder\nShares changes with configured devices.',
                                  devices,
                                  synced: [
                                    ...folders,
                                    {'id': _folderId(), 'ucloudPath': folder},
                                  ],
                                );
                              } catch (e) {
                                if (mounted) notice(context, message(e));
                              }
                            }),
                          ] else ...[
                            if (devices.isEmpty)
                              const Text('No connected devices.'),
                            for (final device in devices)
                              _entry(
                                Icons.devices,
                                device['label'],
                                device['deviceId'],
                                trailing: IconButton(
                                  tooltip: 'Remove device',
                                  icon: const Icon(Icons.remove_circle_outline),
                                  onPressed: () {
                                    Navigator.pop(dialog);
                                    update(
                                      'Remove device',
                                      device['label'],
                                      devices
                                          .where((d) => d != device)
                                          .toList(),
                                    );
                                  },
                                ),
                              ),
                            _action('Add device', Icons.add, () async {
                              Navigator.pop(dialog);
                              final id = await _input(
                                context,
                                'Add device',
                                'Syncthing device ID',
                              );
                              if (!mounted || !active || id == null) return;
                              final name = await _input(
                                context,
                                'Add device',
                                'Device name',
                              );
                              if (name != null) {
                                await update('Add device', '$name · $id', [
                                  ...devices,
                                  {'deviceId': id, 'label': name},
                                ]);
                              }
                            }),
                          ],
                        ],
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialog),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
              );
            } catch (e) {
              if (mounted && active) notice(context, message(e));
            }
          },
        );
      },
    );
  }
}

extension _FileActions on _DrivesState {
  Future<void> shareFolder(Json item) async {
    final path = item['id'], product = item['specification']?['product'];
    if (product == null) return;
    final who = await _input(context, 'Share folder', 'UCloud username');
    if (who == null || !mounted || !active) return;
    final write = await showDialog<bool>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('Access for $who'),
        children: [
          for (final v in [false, true])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, v),
              child: Text(v ? 'Read and write' : 'Read only'),
            ),
        ],
      ),
    );
    if (write == null) return;
    await run(
      'Share folder',
      '$path\n$who · ${write ? "Read and write" : "Read only"}',
      () async {
        await api.bulk('shares', scope, {
          'sharedWith': who,
          'sourceFilePath': path,
          'permissions': ['READ', if (write) 'EDIT'],
          'product': product,
          'conflictPolicy': 'RENAME',
        });
      },
    );
  }

  Future<void> breakdown(String id) async {
    try {
      final result = await api.request(
        'files/visualize',
        project: scope,
        body: {'path': id},
      );
      if (!mounted || !active) return;
      if (m.estimates.reconcile(id, result)) {
        orderFiles();
        refreshProgress();
        unawaited(saveEstimates());
      }
      final all = rows(result['entries']).toList();
      final entries = storageChildren(id, all);
      final total =
          all.where((v) => v['path'] == id).firstOrNull?['sizeInBytes']
              as int? ??
          entries.fold<int>(0, (sum, e) => sum + e.bytes);
      await _details(
        context,
        'Storage breakdown',
        {
          'Folder': id,
          'Contents': _describe([
            '${result['fileCount']} files',
            '${result['directoryCount']} folders',
            if (result['complete'] != true) 'Partial results',
          ]),
          'Last updated': _dateLabel(result['lastUpdatedAt']),
        },
        actions: [
          Text(_driveSize(total), style: strong),
          if (result['indexing'] == true)
            const Text('Indexing in progress. Reopen to refresh.'),
          StorageMap(entries, breakdown, _driveSize),
          for (final v in entries.take(50))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(v.path.split('/').last),
              subtitle: Text(
                _describe([
                  _driveSize(v.bytes),
                  if (total > 0)
                    '${(100 * v.bytes / total).toStringAsFixed(1)}%',
                ]),
              ),
              trailing: v.directory ? const Icon(Icons.chevron_right) : null,
              onTap: v.directory ? () => breakdown(v.path) : null,
            ),
          if (entries.length > 50)
            const Text('Showing the 50 largest entries.'),
        ],
      );
    } catch (e) {
      if (mounted && active) notice(context, message(e));
    }
  }
}

String _folderId() {
  final random = math.Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = bytes[6] & 15 | 64;
  bytes[8] = bytes[8] & 63 | 128;
  return [
    for (final (i, n) in bytes.indexed)
      '${[4, 6, 8, 10].contains(i) ? "-" : ""}${n.toRadixString(16).padLeft(2, "0")}',
  ].join();
}
