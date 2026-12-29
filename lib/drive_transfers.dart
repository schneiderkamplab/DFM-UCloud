part of 'main.dart';

// The capability returned by files/upload is a live session. It must not be
// included in the persistent list of pending names, lengths and digests.
class _ChunkCursor {
  final int total;
  int offset = 0;
  bool unconfirmed = false;
  Json? strategy;
  _ChunkCursor(this.total);
}

bool validTransferName(String name, String? root) {
  if (root == null) return _validName(name);
  final parts = name.split('/');
  return parts.first == root &&
      parts.every(
        (s) =>
            _validName(s) &&
            !s.startsWith('.') &&
            !s.contains('\\') &&
            !s.contains(':'),
      );
}

class _UploadBatch {
  final String? root;
  Future<void> addFile(String key, XFile file) async {
    final size = await file.length();
    final digest = await sha256.bind(file.openRead()).first;
    pending.add({'name': key, 'size': size, 'hash': '$digest'});
    files[key] = file;
  }

  final String folder;
  final List<Json> pending;
  final Map<String, XFile> files;
  _ChunkCursor? cursor;
  // A restored manifest cannot prove whether the provider accepted its head.
  // Never store the live upload URL, token or device path to infer that state.
  bool checkDestination = false;
  _UploadBatch(this.folder, this.pending, this.files, {this.root});
  Json get manifest => {'folder': folder, 'pending': pending, 'root': ?root};
}

extension _TransferQueue on _DrivesState {
  _EditorDraft get queueStore => _EditorDraft(api, scope, 'transfer-list');
  Future<_UploadBatch?> pendingQueue() async {
    if (m.queue != null) return m.queue;
    final saved = (await queueStore.read())?['data'];
    if (saved == null) return null;
    final folder = saved['folder'];
    final root = saved['root'];
    if (root != null && (root is! String || !_validName(root))) {
      throw Problem('Cannot read the transfer folder.');
    }
    final pending = rows(saved['pending']).toList();
    if (folder is! String ||
        !_validPath(folder) ||
        pending.isEmpty ||
        pending.map((e) => e['name']).toSet().length != pending.length ||
        pending.any(
          (e) =>
              e['name'] is! String ||
              !validTransferName(e['name'], root) ||
              root == null && e['directory'] == true ||
              e['size'] is! int ||
              e['size'] < 0 ||
              e['hash'] is! String ||
              (e['directory'] == true
                  ? e['hash'] != '' || e['size'] != 0
                  : !RegExp(r'^[a-f0-9]{64}$').hasMatch(e['hash'])),
        )) {
      throw Problem('Cannot read the transfer list.');
    }
    return m.queue ??= (_UploadBatch(folder, pending, {}, root: root)
      ..checkDestination = true);
  }

  String storageReview(String folder, int size) {
    final drive = visibleDrives[folder.split('/').elementAtOrNull(1)];
    final product = drive?['specification']?['product'];
    final balance = home.balances
        .where(
          (b) =>
              b.type == 'STORAGE' &&
              b.provider == product?['provider'] &&
              b.name == product?['category'] &&
              drive?['owner']?['project'] == scope &&
              (scope != null || drive?['owner']?['createdBy'] == api.user),
        )
        .singleOrNull;
    final left = balance?.availableBytes;
    final text = left == null
        ? 'Available storage unknown'
        : '${_driveSize(left)} available at last refresh · ${balance!.name}';
    return '${_driveSize(size)} to upload · $text${left != null && size > left ? "\nThis exceeds the reported storage balance. Some files may fail to upload." : ""}';
  }

  Future<void> queueFiles(String folder, List<XFile> files) async {
    try {
      final existing = await pendingQueue();
      if (!active || !mounted || folder != path) return;
      if (existing != null) {
        await transfers();
        return;
      }
      final sizes = <String, int>{};
      for (final file in files) {
        sizes[file.name] = await file.length();
      }
      if (!active || path != folder || m.queue != null) return;
      final size = sizes.values.fold(0, (a, b) => a + b);
      await run(
        'Upload',
        '$folder\n${storageReview(folder, size)}\n${files.map((f) => f.name).join('\n')}\nExisting files will be kept. Transfers remembers pending names and file checksums until completion.',
        () async {
          if (!active || folder != path || m.queue != null) {
            throw Problem('Destination changed.');
          }
          m.cancel = false;
          final batch = _UploadBatch(folder, [], {});
          try {
            for (final f in files) {
              if (!active) throw Problem('Workspace changed.');
              if (m.cancel) return;
              setProgress('Checking ${f.name}');
              await batch.addFile(f.name, f);
              if (batch.pending.last['size'] != sizes[f.name]) {
                throw Problem('File size changed. Review the upload again.');
              }
            }
            if (!active || folder != path) {
              throw Problem('Destination changed.');
            }
            if (m.cancel) return;
            await queueStore.write(batch.manifest);
            m.queue = batch;
            await sendQueue(batch);
          } finally {
            setProgress('');
          }
        },
      );
    } catch (e) {
      if (mounted) notice(context, message(e));
    }
  }

  Future<void> sendQueue(_UploadBatch batch) async {
    try {
      while (batch.pending.isNotEmpty) {
        if (!active || m.cancel || batch != m.queue) {
          throw Problem('Transfer paused.');
        }
        final entry = batch.pending.first;
        final String name = entry['name'];
        if (m.cancel) return;
        if (entry['directory'] == true) {
          setProgress('Creating $name · ${batch.pending.length} remaining');
          batch.checkDestination = true;
          await api.bulk('files/folder', scope, {
            'id': '${batch.folder}/$name',
            'conflictPolicy': 'REJECT',
          });
        } else {
          final source = batch.files[name];
          if (source == null) {
            throw Problem('Reselect pending files in Transfers.');
          }
          final cursor = batch.cursor ??= _ChunkCursor(entry['size']);
          if (cursor.unconfirmed) {
            throw Problem('Check the destination before retrying.');
          }
          setProgress('Uploading $name · ${batch.pending.length} remaining');
          await _uploadInput(
            api,
            scope,
            '${batch.folder}/$name',
            source,
            cursor: cursor,
            paused: () => !active || m.cancel,
            progress: (n, total) {
              if (active) {
                setProgress('$name · ${_driveSize(n)} of ${_driveSize(total)}');
              }
            },
          );
        }
        batch.checkDestination = false;
        batch.pending.removeAt(0);
        batch.cursor = null;
        batch.files.remove(name);
        if (batch.pending.isEmpty) m.queue = null;
        await queueStore.write(batch.pending.isEmpty ? null : batch.manifest);
      }
      m.queue = null;
    } finally {
      setProgress('');
    }
  }

  Future<bool> verifyPending(_UploadBatch batch) async {
    final item = batch.pending.first;
    final id = '${batch.folder}/${item['name']}';
    final int size = item['size'];
    bool current() =>
        active && m.queue == batch && batch.pending.firstOrNull == item;
    if (!await confirm(
          context,
          'Verify destination?',
          '$id\nRead ${_driveSize(size)} into temporary storage to compare the checksum. A match removes only this entry from the pending list. No files will be uploaded or replaced.',
        ) ||
        !current() ||
        m.upload.isNotEmpty) {
      return false;
    }
    final client = RequestClient();
    saving = client;
    m.cancel = false;
    setProgress('Checking ${item['name']}');
    bool valid() => current() && !m.cancel;
    Future<Json> status() async {
      final result = await api.request(
        'files/retrieve',
        project: scope,
        query: {'id': id, 'includeSizes': 'true', 'includeTimestamps': 'true'},
      );
      if (!valid() ||
          result['id'] != id ||
          result['status']?['type'] != 'FILE' ||
          result['status']?['sizeInBytes'] != size) {
        throw Problem(
          'No matching file at the destination. The upload is still pending.',
        );
      }
      return result['status'];
    }

    try {
      final before = await status();
      var matches = false;
      final watch = Stopwatch()..start();
      await api.withTemporaryDownload(
        scope,
        id,
        client,
        active: valid,
        progress: (received, total) {
          if (!valid() || received > size || total > size) {
            client.close();
            throw Problem('Destination changed. Upload still pending.');
          }
          if (watch.elapsedMilliseconds >= 250) {
            watch.reset();
            setProgress(
              'Verifying ${item['name']} · ${_driveSize(received)} of ${_driveSize(size)}',
            );
          }
        },
        consume: (file) async {
          if (!valid() || await file.length() != size) return;
          final digest = await sha256
              .bind(
                file.openRead().map((chunk) {
                  if (!valid()) throw Problem('Verification cancelled.');
                  return chunk;
                }),
              )
              .first;
          matches = digest.toString() == item['hash'];
        },
      );
      if (!valid()) return false;
      if (!matches) {
        throw Problem('Contents differ. The upload is still pending.');
      }
      final after = await status();
      if (before['modifiedAt'] != after['modifiedAt'] || !valid()) {
        throw Problem('Destination changed. Upload still pending.');
      }
      return true;
    } catch (e) {
      if (mounted && valid()) {
        notice(
          context,
          e is Problem
              ? message(e)
              : 'Could not verify the file. The upload is still pending.',
        );
      }
      return false;
    } finally {
      client.close();
      saving = null;
      setProgress('');
    }
  }

  Future<void> transfers() async {
    try {
      final batch = await pendingQueue();
      if (!active || !mounted) return;
      if (batch == null) {
        notice(context, 'No pending uploads in this workspace.');
        return;
      }
      final uncertain =
          batch.checkDestination || batch.cursor?.unconfirmed == true;
      final reselect = batch.files.isEmpty || uncertain;
      final action = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: const Text('Pending uploads'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${home.title} · ${batch.folder}', style: strong),
              if (uncertain)
                SettingNotice(
                  'Check ${batch.pending.first['name']} in the destination first. It may already have arrived. Skip it only if it is complete. Retrying never replaces an existing entry.',
                ),
              if (reselect)
                const Text(
                  'Reselect the original files. Names, sizes and checksums must match. Incomplete files restart from the beginning.',
                ),
              for (final e in batch.pending)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(e['name']),
                  subtitle: Text(
                    e['directory'] == true ? 'Folder' : _driveSize(e['size']),
                  ),
                ),
              if (!reselect && batch.cursor != null)
                Text('Resume from ${_driveSize(batch.cursor!.offset)}'),
            ],
          ),
          actions: [
            for (final choice in [
              'Close',
              'View folder',
              'Forget list',
              if (uncertain && batch.pending.first['directory'] != true)
                'Verify destination',
              'Skip first entry',
              if (reselect)
                batch.root == null ? 'Reselect files' : 'Reselect folder'
              else
                'Resume',
            ])
              TextButton(
                onPressed: () => Navigator.pop(c, choice),
                child: Text(choice),
              ),
          ],
        ),
      );
      if (action == null ||
          action == 'Close' ||
          !active ||
          !mounted ||
          m.queue != batch) {
        return;
      }
      if (action == 'View folder') {
        final first = batch.pending.first['name'] as String;
        final parent = first.lastIndexOf('/');
        browse(
          parent < 0
              ? batch.folder
              : '${batch.folder}/${first.substring(0, parent)}',
        );
        return;
      }
      if (action == 'Forget list') {
        if (await confirm(
              context,
              'Forget pending uploads?',
              'Only this device’s list is cleared. Check the destination for any completed or partial files.',
            ) &&
            active &&
            batch == m.queue) {
          await queueStore.write(null);
          m.queue = null;
          refreshProgress();
        }
        return;
      }
      if (action == 'Skip first entry' || action == 'Verify destination') {
        final first = batch.pending.first;
        final verified = action == 'Verify destination';
        if (verified) {
          if (!await verifyPending(batch)) return;
        } else if (!await confirm(
              context,
              'Skip ${first['name']}?',
              'Check that the destination already contains the correct entry. Remaining files may depend on this folder. This removes one entry from the device list only.',
            ) ||
            !active ||
            batch != m.queue) {
          return;
        }
        if (!active || m.queue != batch || first != batch.pending.firstOrNull) {
          return;
        }
        final rest = batch.pending.skip(1).toList();
        await queueStore.write(
          rest.isEmpty ? null : {...batch.manifest, 'pending': rest},
        );
        batch.pending.removeAt(0);
        batch.checkDestination = false;
        batch.files.remove(first['name']);
        batch.cursor = null;
        if (rest.isEmpty) m.queue = null;
        if (verified && active && mounted) {
          notice(
            context,
            'Checksum matches. ${first['name']} removed from pending uploads.',
          );
        }
        refreshProgress();
        return;
      }
      if (reselect) {
        final root = batch.root;
        final directory = root == null ? null : await getDirectoryPath();
        if (root != null &&
            (directory == null ||
                Directory(directory).uri.pathSegments
                        .where((p) => p.isNotEmpty)
                        .lastOrNull !=
                    root)) {
          if (directory == null) return;
          throw Problem('Choose the original folder.');
        }
        final selected = root == null ? await openFiles() : <XFile>[];
        if (root == null && selected.isEmpty || !active) return;
        final matched = <String, XFile>{};
        for (final e in batch.pending) {
          if (e['directory'] == true) continue;
          final String key = e['name'];
          final file = directory == null
              ? selected.where((f) => f.name == key).singleOrNull
              : XFile(
                  [
                    directory,
                    ...key.split('/').skip(1),
                  ].join(Platform.pathSeparator),
                );
          if (directory != null &&
              file != null &&
              await File(file.path).resolveSymbolicLinks() !=
                  File(file.path).absolute.path) {
            throw Problem('Choose a folder without shortcuts.');
          }
          if (file == null ||
              await file.length() != e['size'] ||
              '${await sha256.bind(file.openRead()).first}' != e['hash']) {
            throw Problem(
              'Select the same pending files. Contents or names differ.',
            );
          }
          matched[key] = file;
        }
        if (!active || batch != m.queue) return;
        batch.files
          ..clear()
          ..addAll(matched);
        batch.cursor = null;
      }
      if (!active || batch != m.queue) return;
      await run(
        'Resume uploads',
        '${batch.folder}\n${storageReview(batch.folder, batch.pending.fold<int>(0, (n, e) => n + (e['size'] as int)))}\n${batch.pending.map((v) => v['name']).join('\n')}\nNo existing file will be replaced.',
        () async {
          m.cancel = false;
          final dir = await api.request(
            'files/retrieve',
            project: scope,
            query: {'id': batch.folder, 'includePermissions': 'true'},
          );
          if (!active ||
              dir['id'] != batch.folder ||
              !_edits(dir) ||
              dir['status']?['type'] != 'DIRECTORY') {
            throw Problem('Destination unavailable.');
          }
          for (final e in batch.pending) {
            if (e['directory'] == true) continue;
            final source = batch.files[e['name']]!;
            if (batch.root != null &&
                await File(source.path).resolveSymbolicLinks() !=
                    File(source.path).absolute.path) {
              throw Problem('Source changed.');
            }
            if (!active ||
                '${await sha256.bind(source.openRead()).first}' != e['hash']) {
              throw Problem('File changed. No upload resumed.');
            }
          }
          if (batch != m.queue || !active) {
            throw Problem('Transfer list changed.');
          }
          batch.checkDestination = false;
          await sendQueue(batch);
        },
      );
    } catch (e) {
      if (mounted) notice(context, message(e));
    }
  }
}
