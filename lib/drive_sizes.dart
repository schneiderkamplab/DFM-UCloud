part of 'main.dart';

// For directories sizeInBytes is the directory entry, not its contents.
int? _reportedBytes(Json file) {
  final status = file['status'];
  final value =
      status?[status?['type'] == 'DIRECTORY'
          ? 'sizeIncludingChildrenInBytes'
          : 'sizeInBytes'];
  return value is int && value >= 0 ? value : null;
}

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
  Future<void> loadRoots(int ticket, List<Json> drives) async {
    var index = 0;
    Future<void> worker() async {
      while (active && ticket == scanId && index < drives.length) {
        final drive = drives[index++];
        final id = entryPath(drive);
        if (!_validPath(id)) continue;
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
    if (active && ticket == scanId) finishRoots();
  }

  Future<void> driveMap() async {
    if (!active || path.isNotEmpty) return;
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
        .where((id) => !tiles.any((v) => v.path == id))
        .toList();
    void drill(String id) {
      Navigator.pop(context);
      if (active &&
          path.isEmpty &&
          visibleDrives.containsKey(id.substring(1))) {
        breakdown(id);
      }
    }

    await _details(
      context,
      'Compare drive sizes',
      {
        'Workspace': home.title,
        'Known sizes': '${tiles.length} of ${names.length}',
        'Total of reported sizes': tiles.isEmpty
            ? 'Unknown'
            : _driveSize(tiles.fold<int>(0, (n, t) => n + t.bytes)),
        'Coverage': 'Shared content may appear more than once. Workspace quotas include storage outside this view.',
        for (final a in home.balances.where((v) => v.type == 'STORAGE'))
          '${a.provider} · ${a.name}': a.free
              ? 'Free'
              : a.unknown
              ? 'Quota unavailable'
              : '${Allocation.format(a.usage!)} / ${Allocation.format(a.quota!)} ${a.unit} used · ${Allocation.format(a.quota! - a.usage!)} remaining',
      },
      actions: [
        StorageMap(tiles, drill, _driveSize, names: names),
        for (final tile in tiles)
          ListTile(
            title: Text(names[tile.path]!),
            subtitle: Text(_driveSize(tile.bytes)),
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
  }

  int? bytesFor(Json item) {
    if (path.isEmpty) {
      final total = item['status']?['sizeIncludingChildrenInBytes'];
      return total is int && total >= 0 ? total : calculated[entryPath(item)];
    }
    return _reportedBytes(item) ?? calculated[entryPath(item)];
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

  // Visit only directories missing server totals, including hidden children.
  // Publish a number only after every page in this subtree was accounted for.
  Future<int?> walkSize(String root, int ticket) async {
    final pending = [root];
    int bytes = 0;
    while (pending.isNotEmpty) {
      final dir = pending.removeLast();
      final entries = <String>{}, cursors = <String>{};
      String? next;
      do {
        if (!active || ticket != scanId) return null;
        final page = await _readFolder(
          api,
          scope,
          dir,
          next,
          hidden: true,
          requireComplete: true,
        );
        if (!active || ticket != scanId) return null;
        for (final item in rows(page['items'])) {
          final String id = item['id'];
          if (!entries.add(id)) return null;
          final size = _reportedBytes(item);
          if (size != null) {
            bytes += size;
          } else if (item['status']?['type'] == 'DIRECTORY') {
            pending.add(id);
          } else {
            return null;
          }
        }
        next = page['next'];
        if (next != null && !cursors.add(next)) return null;
      } while (next != null && next.isNotEmpty);
    }
    return bytes;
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
        total = await walkSize(id, ticket);
      } catch (_) {
        total = null;
      }
      if (!active || ticket != scanId) return;
      if (total == null) {
        failed++;
      } else {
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
