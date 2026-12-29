part of 'main.dart';

extension _DriveServices on _DrivesState {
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
          open: target is String ? () => browse(target, files: true) : null,
          trailing: out || state == 'PENDING'
              ? _actions(
                  out
                      ? ['Read only', 'Read and write', 'Revoke']
                      : ['Approve', 'Reject'],
                  (action) => run(action, '$path · $person', () async {
                    if (action == 'Revoke') {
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
                      await api.bulk('shares/${action.toLowerCase()}', scope, {
                        'id': id,
                      });
                    }
                  }),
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
                List<Json> next,
              ) async {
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
                        'config': {...config, 'devices': next},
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
                              ),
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
      final entries = rows(result['entries']).toList()
        ..sort((a, b) => (b['sizeInBytes'] as num).compareTo(a['sizeInBytes']));
      final total = entries.fold<num>(0, (sum, e) => sum + e['sizeInBytes']);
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
          for (final v in entries.take(50))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(v['path'], style: strong),
                  Text(
                    '${Allocation.format(v['sizeInBytes'])} bytes',
                    style: small,
                  ),
                  LinearProgressIndicator(
                    value: total == 0 ? 0 : v['sizeInBytes'] / total,
                  ),
                ],
              ),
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
