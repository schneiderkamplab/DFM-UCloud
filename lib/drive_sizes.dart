part of 'main.dart';

String _driveSize(int bytes) {
  const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB', 'PiB', 'EiB'];
  var value = bytes.toDouble(), unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${Allocation.format(value)} ${units[unit]}';
}

// The collection endpoint represents member drives this way, including
// the signed-in member's own preferred drive even in SHOW_ONLY_MINE mode.
bool _memberDrive(Json d) =>
    d['status']?['preferredDrive'] == true ||
    _specName(d).startsWith('Member Files: ');

extension _FolderSizes on _DrivesState {
  String entryPath(Json item) => path.isEmpty ? '/${item['id']}' : item['id'];
  Future<void> loadRoots(
    int ticket,
    List<Json> drives, {
    bool single = false,
  }) async {
    var index = 0;
    Future<void> worker() async {
      while (active && ticket == scanId && index < drives.length) {
        final drive = drives[index++];
        final id = entryPath(drive);
        if (!_validPath(id)) continue;
        if (mode == 0) await loadIndexIfAvailable(id, ticket);
        if (!active || ticket != scanId) return;
        try {
          final root = await api.request(
            'files/retrieve',
            project: scope,
            query: {
              'id': id,
              'includeSizes': 'true',
              'includeTimestamps': 'true',
            },
          );
          if (!active || ticket != scanId) return;
          final status = root['status'];
          if (root['id'] != id ||
              status is! Json ||
              (status['type'] != null && status['type'] != 'DIRECTORY')) {
            continue;
          }
          drive['status'] = {
            ...?drive['status'] as Json?,
            'sizeIncludingChildrenInBytes':
                status['sizeIncludingChildrenInBytes'],
            'modifiedAt': status['modifiedAt'],
          };
        } catch (_) {
          /* Keep other drives available if one provider cannot report a total. */
        }
      }
    }

    await Future.wait(
      List.generate(math.min(4, drives.length), (_) => worker()),
    );
    if (active && ticket == scanId) {
      if (single) {
        orderFiles();
        rootRevision.value++;
        refreshProgress();
      } else {
        finishRoots();
      }
    }
  }

  Future<void> driveMap() async {
    if (!active || path.isNotEmpty) return;
    final ticket = rev;
    Future<List<Allocation>?> fetchQuota() async {
      try {
        final rows = await api.list(
          'accounting/v2/browseWallets',
          project: scope,
        );
        return rows
            .map(Allocation.from)
            .where((a) => a.type == 'STORAGE')
            .toList();
      } catch (_) {
        return null;
      }
    }

    final quota = fetchQuota();
    if (!api.demo && !loadingRoots) {
      final roots = List<Json>.of(listed);
      for (final item in roots) {
        final id = entryPath(item);
        m.indexChecks.remove(id);
        _checkedSizes.remove(id);
      }
      unawaited(loadRoots(scanId, roots, single: true));
    }
    void drill(String id) {
      if (active &&
          path.isEmpty &&
          visibleDrives.containsKey(id.substring(1))) {
        treemap(id);
      }
    }

    await _details(
      context,
      'Compare drive sizes',
      {
        'Workspace': home.title,
        'Coverage': 'Shared content may appear more than once. Workspace quotas include storage outside this view.',
      },
      actions: [
        FutureBuilder<List<Allocation>?>(
          future: quota,
          builder: (context, snapshot) {
            if (!active || ticket != rev) return const SizedBox.shrink();
            if (snapshot.connectionState == ConnectionState.done &&
                !snapshot.hasData) {
              return const Text(
                'UCloud storage quota unavailable. Reopen to retry.',
              );
            }
            if (!snapshot.hasData) return const LinearProgressIndicator();
            if (snapshot.data!.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Workspace quota · UCloud accounting', style: strong),
                for (final a in snapshot.data!) ...[
                  Text('${a.provider} · ${a.name}', style: strong),
                  if (a.free)
                    const Text('Free')
                  else
                    _StorageMetrics(a, m.estimates, rescanDrives),
                ],
                Text(
                  'Accounting can lag behind file changes. Rescans do not change your quota.',
                  style: small,
                ),
              ],
            );
          },
        ),
        ListenableBuilder(
          listenable: Listenable.merge([m.estimates, rootRevision]),
          builder: (_, _) {
            if (!active || path.isNotEmpty || ticket != rev) {
              return const Text('Drives changed. Reopen the map.');
            }
            final names = {
              for (final d in listed)
                entryPath(d): '${d['specification']?['title'] ?? d['id']}',
            };
            final tiles = <StorageTile>[
              for (final d in listed)
                if (bytesFor(d) case final n?)
                  (path: entryPath(d), bytes: n, directory: true),
            ]..sort((a, b) => b.bytes.compareTo(a.bytes));
            final missing = names.keys
                .toSet()
                .difference(tiles.map((v) => v.path).toSet())
                .toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Known sizes', style: small),
                Text('${tiles.length} of ${names.length}'),
                Text('Total of displayed sizes', style: small),
                Text(
                  tiles.isEmpty
                      ? 'Unknown'
                      : _driveSize(tiles.fold<int>(0, (n, t) => n + t.bytes)),
                ),
                if (tiles.any((t) => m.estimates.partial(t.path) != null))
                  const Text('Incomplete scans use the last complete sizes.'),
                if (tiles.any((t) => t.bytes > 0)) ...[
                  Text('Storage treemap', style: strong),
                  const Text(
                    'Select a drive to explore its contents. Only known sizes are shown.',
                  ),
                  StorageMap(tiles, drill, _driveSize, names: names),
                ],
                for (final tile in tiles)
                  ListTile(
                    title: Text(names[tile.path]!),
                    subtitle: Text(
                      _describe([
                        _driveSize(tile.bytes),
                        if (m.estimates[tile.path] case final e?)
                          estimateLabel(e),
                      ]),
                    ),
                    onTap: () => drill(tile.path),
                  ),
                if (missing.isNotEmpty && scanning.isEmpty && !loadingRoots)
                  _action(
                    'Calculate missing sizes (${missing.length})',
                    Icons.calculate,
                    () async {
                      Navigator.pop(context);
                      await calculateSizes(missing);
                      if (active && path.isEmpty) await driveMap();
                    },
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  String estimateLabel(SizeEstimate estimate) =>
      '${estimate.jobIndex
          ? (estimate.estimated ? 'Job index estimate' : 'Job index')
          : estimate.scan == null
          ? "UCloud scan"
          : estimate.estimated
          ? "Cached estimate"
          : "Scanned"} ${_dateLabel(estimate.at.millisecondsSinceEpoch)}';

  Future<void> saveEstimates() async {
    if (!await m.estimates.save() && mounted && active) {
      notice(
        context,
        'Could not save sizes on this device. Changes apply to this session only.',
      );
    }
  }

  // Verify only visible folders with a provider index. Never request a
  // visualization of every descendant when opening a large scanned drive.
  void checkSize(String id, int? bytes) {
    if (!_checkedSizes.add(id)) return;
    _sizeChecks[id] = bytes;
    if (_checkingSizes) return;
    _checkingSizes = true;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(checkSizes()),
    );
  }

  Future<void> checkSizes() async {
    var changed = false;
    try {
      while (active && _sizeChecks.isNotEmpty) {
        final id = _sizeChecks.keys.first;
        final reported = _sizeChecks.remove(id);
        final revision = rev;
        try {
          final result = await api.request(
            'files/visualize',
            project: scope,
            body: {'path': id},
          );
          if (!active || revision != rev) continue;
          if (m.estimates.reconcile(id, result, reported: reported)) {
            changed = true;
            orderFiles();
            refreshProgress();
          }
        } catch (_) {
          // A provider without scan timestamps cannot supersede a manual scan.
        }
      }
    } finally {
      _checkingSizes = false;
      if (changed) unawaited(saveEstimates());
    }
  }

  int? providerBytes(Json item) {
    if (path.isNotEmpty) return reportedBytes(item);
    final total = item['status']?['sizeIncludingChildrenInBytes'];
    return total is int && total >= 0 ? total : null;
  }

  int? bytesFor(Json item) {
    final id = entryPath(item);
    final folder = path.isEmpty || item['status']?['type'] == 'DIRECTORY';
    return (mode == 0 && folder ? m.estimates[id]?.bytes : null) ??
        providerBytes(item) ??
        calculated[id];
  }

  Future<void> sizeDetails(String name, String id, Json item) async {
    await _details(
      context,
      path.isEmpty ? 'Drive size' : 'Folder size',
      sizeInfo(name, id, item),
    );
  }

  Map<String, String> sizeInfo(String name, String id, Json item) {
    final estimate = mode == 0 ? m.estimates[id] : null;
    final provider = providerBytes(item);
    final size = bytesFor(item);
    final partial = mode == 0 ? m.estimates.partial(id) : null;
    return {
      path.isEmpty ? 'Drive' : 'Folder': name,
      'Path': id,
      if (partial != null)
        'Partial scan':
            '${_driveSize(partial.bytes)} counted · ${_dateLabel(partial.at.millisecondsSinceEpoch)} · Some entries could not be read',
      if (size != null)
        'Including subfolders': '${_driveSize(size)} · $size bytes',
      if (size != null)
        'Source': estimate != null
            ? estimateLabel(estimate)
            : provider != null
            ? 'Reported by UCloud'
            : 'Calculated from the listing',
      if (estimate != null)
        'Last full verification': estimate.verified == null
            ? 'Not available'
            : _dateLabel(estimate.verified!.millisecondsSinceEpoch),
      if (estimate?.estimated == true) 'Cached measurements': 'Includes saved measurements. Use Full rescan to check for in-place file changes.',
      if (estimate?.scan case final scan?) ...{
        'Scanned': '${scan.files} files · ${scan.folders} folders',
        if (scan.trashBytes case final trash?) ...{
          'In Trash': _driveSize(trash),
          'Outside Trash': _driveSize(estimate!.bytes - trash),
        },
        'UCloud reported': provider == null
            ? 'Unavailable'
            : _driveSize(provider),
        'Estimate': 'Includes hidden files. Files may change during or after the scan. Workspace accounting is separate.',
      } else
        'Freshness': 'UCloud folder totals can lag behind changes. Use Full rescan to count files directly.',
    };
  }

  void orderFiles() {
    listed.sort((a, b) {
      if (ordering.startsWith('Size')) {
        final x = bytesFor(a), y = bytesFor(b);
        if ((x == null) != (y == null)) return x == null ? 1 : -1;
        if (x != null && y != null && x != y) {
          return ordering == 'Size' ? y.compareTo(x) : x.compareTo(y);
        }
      } else if (ordering.startsWith('Modified')) {
        final x = a['status']?['modifiedAt'], y = b['status']?['modifiedAt'];
        if ((x is num) != (y is num)) return x is num ? -1 : 1;
        if (x is num && y is num && x != y) {
          return ordering == 'Modified' ? y.compareTo(x) : x.compareTo(y);
        }
      }
      final String left = path.isEmpty ? _specName(a) : a['id'],
          right = path.isEmpty ? _specName(b) : b['id'];
      final byName = left.toLowerCase().compareTo(right.toLowerCase());
      final result = byName == 0 ? left.compareTo(right) : byName;
      return ordering == 'Name descending' ? -result : result;
    });
  }

  Future<void> calculateSizes(List<String> ids) async {
    if (scanning.isNotEmpty || !active) return;
    final ticket = ++scanId;
    int failed = 0;
    for (final (index, id) in ids.indexed) {
      if (!active || ticket != scanId) return;
      setStateForSizes(
        'Calculating ${index + 1}/${ids.length} · ${id.split('/').last}',
      );
      int? total;
      try {
        total = (await scanStorage(
          id,
          full: false,
          current: () => active && ticket == scanId,
          read: (dir, next) => _readFolder(
            api,
            scope,
            dir,
            next,
            hidden: true,
            requireComplete: true,
          ),
        ))?[id]?.bytes;
      } catch (_) {
        total = null;
      }
      if (!active || ticket != scanId) return;
      if (total == null) {
        failed++;
      } else {
        _estimated.remove(id);
        calculated[id] = total;
      }
    }
    if (!mounted || !active || ticket != scanId) return;
    setStateForSizes('');
    if (failed > 0) {
      notice(
        context,
        'Could not verify every file in $failed folder(s). Incomplete totals are hidden.',
      );
    }
  }
}
