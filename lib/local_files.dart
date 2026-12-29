part of 'main.dart';

bool get _nativePicker =>
    Platform.isWindows || Platform.isMacOS || Platform.isLinux;

extension _LocalFiles on _DrivesState {
  Future<void> saveFile(String id, String name) async {
    if (m.upload.isNotEmpty) return;
    if (api.demo) {
      notice(context, 'Downloads are unavailable in demo mode.');
      return;
    }
    final where = _nativePicker
        ? await getSaveLocation(suggestedName: name)
        : null;
    if (!active ||
        !mounted ||
        (_nativePicker && where == null) ||
        m.upload.isNotEmpty) {
      return;
    }
    final client = RequestClient();
    final watch = Stopwatch()..start();
    saving = client;
    m.cancel = false;
    setProgress('Downloading $name');
    try {
      await api.withTemporaryDownload(
        scope,
        id,
        client,
        active: () => active && !m.cancel,
        progress: (received, total) {
          if (!active || watch.elapsedMilliseconds < 200) return;
          watch.reset();
          setProgress(
            '$name · ${_driveSize(received)}${total > 0 ? " / ${_driveSize(total)}" : ""}',
          );
        },
        consume: (file) async {
          if (!mounted || !active || m.cancel) return;
          if (where != null) {
            await file.copy(where.path);
            if (mounted) notice(context, 'Saved $name.');
          } else {
            final box = context.findRenderObject() as RenderBox;
            await SharePlus.instance.share(
              ShareParams(
                files: [XFile(file.path, mimeType: lookupMimeType(name))],
                fileNameOverrides: [name],
                sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
              ),
            );
          }
        },
      );
    } catch (_) {
      if (mounted && !m.cancel) {
        notice(
          context,
          'Download interrupted. Check free space and access, then try again.',
        );
      }
    } finally {
      client.close();
      saving = null;
      setProgress('');
    }
  }

  Future<void> localFile(String id, {required bool image}) async {
    try {
      final name = id.split('/').last;
      if (!_validPath(id) || name.contains(r'\') || name.contains(':')) {
        throw const FormatException();
      }
      if (!image) {
        await saveFile(id, name);
        return;
      }
      final content = Uint8List.fromList(
        await api.fileBytes(scope, id, limit: 8388608),
      );
      if (!mounted || !active) return;
      {
        await showDialog(
          context: context,
          builder: (c) => Dialog.fullscreen(
            child: Scaffold(
              appBar: AppBar(title: Text(name)),
              body: InteractiveViewer(
                maxScale: 8,
                child: Center(
                  child: Image.memory(
                    content,
                    cacheWidth: 1800,
                    errorBuilder: (_, _, _) => const Text('Unsupported image.'),
                  ),
                ),
              ),
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        notice(
          context,
          'Unable to open this file locally. For files over 8 MiB use Download.',
        );
      }
    }
  }

  Future<void> uploadTree([String? dropped]) async {
    final folder = path;
    try {
      if (folder.isEmpty || mode != 0 || m.upload.isNotEmpty) return;
      if (await pendingQueue() != null) {
        if (active) await transfers();
        return;
      }
      if (!active || path != folder) return;
      final source = dropped ?? await getDirectoryPath();
      if (source == null || !active) return;
      if (await FileSystemEntity.type(source, followLinks: false) !=
          FileSystemEntityType.directory) {
        throw Problem('Select a folder, not a shortcut.');
      }
      final root = Directory(source);
      final name = root.uri.pathSegments.where((p) => p.isNotEmpty).last;
      if (!_validName(name) || name.startsWith('.')) {
        throw Problem('Choose a visible folder.');
      }
      final tasks = <(String, FileSystemEntity)>[];
      var bytes = 0, skipped = 0;
      Future<void> walk(Directory dir, String dest) async {
        if (!active || tasks.length >= 5000) {
          throw Problem('Choose a smaller folder with fewer than 5,000 items.');
        }
        tasks.add((dest, dir));
        await for (final child in dir.list(followLinks: false)) {
          final part = child.uri.pathSegments.where((p) => p.isNotEmpty).last;
          if (part.startsWith('.') || child is Link || !_validName(part)) {
            skipped++;
            continue;
          }
          if (!active || tasks.length >= 5000) {
            throw Problem(
              'Choose a smaller folder with fewer than 5,000 items.',
            );
          }
          if (child is Directory) {
            await walk(child, '$dest/$part');
          } else if (child is File) {
            bytes += await child.length();
            tasks.add(('$dest/$part', child));
          }
        }
      }

      await walk(root, '$folder/$name');
      if (!active || path != folder) return;
      await run(
        'Upload folder',
        '$folder/$name\n${tasks.length} entries · ${storageReview(folder, bytes)}\n$skipped hidden entries or links skipped. Transfers remembers pending names and checksums. Stops at the first conflict. Completed items remain.',
        () async {
          m.cancel = false;
          final batch = _UploadBatch(folder, [], {}, root: name);
          try {
            for (final (target, entry) in tasks) {
              if (!active ||
                  path != folder ||
                  m.cancel ||
                  await entry.resolveSymbolicLinks() != entry.absolute.path) {
                throw Problem('Source changed or transfer stopped.');
              }
              final key = target.substring(folder.length + 1);
              if (!validTransferName(key, name)) {
                throw Problem('Unsupported file name.');
              }
              setProgress('Checking $key');
              if (entry is Directory) {
                batch.pending.add({
                  'name': key,
                  'directory': true,
                  'size': 0,
                  'hash': '',
                });
              } else {
                final file = XFile(entry.path);
                await batch.addFile(key, file);
              }
            }
            if (!active || m.cancel || path != folder || m.queue != null) {
              return;
            }
            if (batch.pending.fold<int>(0, (n, e) => n + (e['size'] as int)) !=
                bytes) {
              throw Problem('Folder size changed. Review the upload again.');
            }
            await queueStore.write(batch.manifest);
            m.queue = batch;
            await sendQueue(batch);
          } finally {
            setProgress('');
            refresh();
          }
        },
      );
    } catch (e) {
      if (mounted) notice(context, message(e));
    }
  }

  void setProgress(String label) {
    m.upload = label;
    refreshProgress();
  }
}
