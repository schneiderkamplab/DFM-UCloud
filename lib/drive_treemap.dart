part of 'main.dart';

extension _DriveTreemap on _DrivesState {
  // Read only one level at a time. Opening a map never launches a scan.
  Future<void> treemap(
    String id, {
    Map<Route<dynamic>, String> trail = const {},
  }) async {
    if (!active || mode != 0 || !_validPath(id)) return;
    final ticket = rev;
    final hidden = m.hidden;
    final rowsHere = <Json>[];
    final seen = <String>{};
    String? next;
    Json? provider;
    var cacheOnly = false;
    final fallback = <String, int>{};
    final generation = scanId;
    bool current() => active && ticket == rev;
    Future<void> observations(BuildContext dialog) async {
      if (api.demo) return;
      if (id.lastIndexOf('/') == 0) {
        m.indexChecks.remove(id);
        final changed = await loadIndexIfAvailable(id, generation);
        if (changed && dialog.mounted && current()) {
          orderFiles();
          refreshProgress();
        }
        if (!dialog.mounted || !current()) return;
      }
      try {
        final data = await api.request(
          'files/visualize',
          project: scope,
          body: {'path': id},
        );
        if (!dialog.mounted || !current()) return;
        provider = data;
        if (m.estimates.reconcile(id, data, initial: true)) {
          orderFiles();
          refreshProgress();
          unawaited(saveEstimates());
        }
        for (final v in storageChildren(id, rows(data['entries']).toList())) {
          fallback[v.path] = v.bytes;
        }
      } catch (_) {
        // Providers may not support visualization. A listing is still useful.
      }
    }

    Future<void> load(BuildContext dialog) async {
      do {
        final page = await _readFolder(
          api,
          scope,
          id,
          next,
          hidden: hidden,
          requireComplete: true,
        );
        if (!dialog.mounted || !active || ticket != rev) return;
        rowsHere.addAll(rows(page['items']));
        next = page['next'];
        if (next != null && !seen.add(next!)) throw const FormatException();
      } while (next != null && next!.isNotEmpty);
    }

    Future<void> refresh(BuildContext c) async {
      final cached = cachedFolder(id, generation);
      try {
        await Future.wait([load(c), observations(c)]);
        await cached;
      } catch (_) {
        final sizes = await cached;
        if (sizes == null) rethrow;
        rowsHere.clear();
        for (final key in sizes.totals.keys) {
          if (key != id && (hidden || !key.split('/').last.startsWith('.'))) {
            rowsHere.add({
              'id': key,
              'status': {'type': 'DIRECTORY'},
            });
          }
        }
        cacheOnly = true;
      }
      if (!c.mounted || !current() || api.demo) return;
      // Child timestamps belong to their own observations, never to the parent.
      // Bound the extra timestamp checks to the largest displayed candidates.
      final candidates =
          rowsHere
              .where(
                (row) =>
                    row['status']?['type'] == 'DIRECTORY' &&
                    m.estimates[row['id']] != null,
              )
              .toList()
            ..sort(
              (a, b) => m.estimates[b['id']]!.bytes.compareTo(
                m.estimates[a['id']]!.bytes,
              ),
            );
      for (final row in candidates.take(12)) {
        final key = row['id'] as String;
        _checkedSizes.remove(key);
        checkSize(key, reportedBytes(row));
      }
    }

    Future<void>? pending;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Storage treemap'),
        scrollable: true,
        content: SizedBox(
          width: 660,
          child: FutureBuilder<void>(
            future: pending ??= refresh(c),
            builder: (_, state) {
              if (!active || ticket != rev) {
                return const Text('Folder changed. Reopen the map.');
              }
              if (state.hasError) return Text(message(state.error!));
              if (state.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              return ListenableBuilder(
                listenable: m.estimates,
                builder: (_, _) {
                  if (!active || ticket != rev) {
                    return const Text('Folder changed. Reopen the map.');
                  }
                  final tiles = <StorageTile>[];
                  var missing = 0, incomplete = 0, total = 0;
                  final paths = <String>{}, unknown = <String, bool>{};
                  for (final item in rowsHere) {
                    final child = item['id'] as String;
                    if (!paths.add(child)) continue;
                    final folder = item['status']?['type'] == 'DIRECTORY';
                    if (folder && m.estimates.partial(child) != null) {
                      incomplete++;
                    }
                    final size =
                        (folder ? m.estimates[child]?.bytes : null) ??
                        reportedBytes(item) ??
                        (path == id ? calculated[child] : null) ??
                        fallback[child];
                    if (size == null) {
                      missing++;
                      unknown[child] = folder;
                      continue;
                    }
                    total += size;
                    tiles.add((path: child, bytes: size, directory: folder));
                  }
                  tiles.sort((a, b) => b.bytes.compareTo(a.bytes));
                  final drive = id.split('/')[1];
                  final name =
                      visibleDrives[drive]?['specification']?['title'] ?? drive;
                  final caption = trail.isEmpty
                      ? '$name${id.substring(drive.length + 1)}'
                      : id.split('/').last;
                  void openChild(String path) {
                    final route = ModalRoute.of(c);
                    if (route != null && route.isCurrent && current()) {
                      unawaited(
                        treemap(path, trail: {...trail, route: caption}),
                      );
                    }
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final ancestor in trail.entries) ...[
                            OutlinedButton(
                              onPressed: () =>
                                  Navigator.of(c)
                                      .popUntil((r) => r == ancestor.key),
                              child: Text(ancestor.value),
                            ),
                            const Icon(Icons.chevron_right),
                          ],
                          Text(caption, style: strong),
                        ],
                      ),
                      Text(
                        tiles.isEmpty && missing > 0
                            ? 'Size unknown · all $missing entries excluded'
                            : '${_driveSize(total)} · ${tiles.length} of ${paths.length} entries with known sizes',
                      ),
                      if (m.estimates[id] case final latest?)
                        Text(
                          'Folder total · ${_driveSize(latest.bytes)} · ${estimateLabel(latest)}',
                        ),
                      if (m.estimates.partial(id) != null)
                        const Text(
                          'Incomplete scan · totals may be from an earlier scan.',
                        ),
                      if (provider?['indexing'] == true)
                        const Text('UCloud is updating its storage report.'),
                      if (provider?['fileCount'] case final int count)
                        Text(
                          'UCloud report · $count files · ${provider?["directoryCount"] ?? "?"} folders${provider?["complete"] == true ? "" : " · partial"}',
                        ),
                      if (cacheOnly)
                        const Text(
                          'Cached folders only. Live file listing unavailable.',
                        ),
                      if (!hidden)
                        const Text('Hidden items excluded at this level.'),
                      if (missing > 0)
                        Text(
                          '$missing unknown sizes excluded. Refresh the folder size to fill gaps.',
                        ),
                      if (incomplete > 0)
                        Text(
                          '$incomplete incomplete scans. Previous complete sizes may be shown.',
                        ),
                      if (total > 0) ...[
                        const SizedBox(height: 12),
                        StorageMap(tiles, openChild, _driveSize, height: 300),
                        const Text(
                          'Area shows share of known bytes. Select a folder to explore.',
                        ),
                      ] else if (missing == 0)
                        const Text('No space used by visible entries.'),
                      StorageEntries(
                        entries: tiles,
                        unknown: unknown,
                        open: openChild,
                        describe: (tile) => _describe([
                          _driveSize(tile.bytes),
                          if (total > 0)
                            '${(100 * tile.bytes / total).toStringAsFixed(1)}%',
                          if (tile.directory)
                            if (m.estimates[tile.path] case final e?)
                              estimateLabel(e),
                        ]),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
