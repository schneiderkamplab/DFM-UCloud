import 'dart:async';

import 'cloud.dart' show Json, ExpiredSession;
import 'scan_reader.dart';

const defaultScanConcurrency = 4;
const maxScanConcurrency = 16;

enum ScanMode {
  refresh(
    'Refresh size',
    'Reuse recent sizes and resume saved work. Scan missing or expired folders.',
  ),
  full(
    'Full rescan',
    'Read every accessible folder, including hidden files and Trash. This can take time and use mobile data.',
  );

  const ScanMode(this.label, this.description);
  final String label, description;
}

typedef FolderStamp = ({int modified, int? reported, int? files, int? folders});

/// Per-root evidence. Reused subtrees retain their old measurement times.
class ScanRun {
  ScanRun(
    this.mode, {
    this.lookup,
    this.inspect,
    this.fresh,
    this.cutoff,
    this.jobIndex = false,
  });
  final DateTime? cutoff;
  final StorageScan? Function(String)? fresh;
  final bool jobIndex;
  final ScanMode mode;
  final FolderContents? Function(String, FolderStamp)? lookup;
  final Future<Json> Function(String)? inspect;
  final contents = <String, FolderContents>{};
  final stamps = <String, FolderStamp>{};
  final estimated = <String>{};
  final failures = <String>{};
  int reused = 0, listed = 0, reusedBytes = 0, readBytes = 0;
  bool get useCache => mode == ScanMode.refresh;
}

typedef FolderContents = ({
  int bytes,
  int files,
  List<(String, bool)> children,
});

FolderStamp? folderStamp(Json item) {
  final status = item['status'];
  if (status is! Json || status['type'] != 'DIRECTORY') return null;
  final modified = status['modifiedAt'];
  if (modified is! int ||
      modified <= 0 ||
      modified > DateTime.now().millisecondsSinceEpoch) {
    return null;
  }
  int? count(dynamic v) => v is int && v >= 0 ? v : null;
  return (
    modified: modified,
    reported: reportedBytes(item),
    files: count(status['fileCount']),
    folders: count(status['directoryCount']),
  );
}

typedef StorageScan = ({int bytes, int files, int folders, int? trashBytes});

bool validStorageName(String name) =>
    name.isNotEmpty &&
    name != '.' &&
    name != '..' &&
    !name.contains('/') &&
    !name.contains('\u0000');

typedef SavedListing = ({int at, FolderStamp stamp, FolderContents direct});

/// Only direct totals and child folder names, never file lists or cursors.
/// A failed directory starts from page one. Reusing its successful children
/// avoids both double-counting old pages and revisiting complete siblings.
class ScanRecovery {
  ScanRecovery();
  ScanRecovery.fromJson(Json json) {
    for (final row in json['folders'] as List) {
      final listing = _Listing()
        ..at = row.length > 7 ? row[7] as int : 0
        ..bytes = row[1] as int
        ..files = row[2] as int;
      final path = row[0] as String;
      if (row.length > 5 && row[5] is List) {
        final data = row[5] as List;
        listing.reused = (
          bytes: data[0] as int,
          files: data[1] as int,
          folders: data[2] as int,
          trashBytes: data[3] as int?,
        );
      }
      if (row.length > 6 && row[6] is List) {
        final v = row[6] as List;
        listing.stamp = (
          modified: v[0] as int,
          reported: v[1] as int?,
          files: v[2] as int?,
          folders: v[3] as int?,
        );
      }
      for (final child in row[3] as List) {
        final name = child[0] as String;
        if (!validStorageName(name)) throw const FormatException();
        listing.children.add((
          '$path/$name',
          child[1] as bool,
          child.length > 2 && child[2] is int
              ? (
                  modified: child[2] as int,
                  reported: child[3] as int?,
                  files: child.length > 4 ? child[4] as int? : null,
                  folders: child.length > 5 ? child[5] as int? : null,
                )
              : null,
        ));
      }
      _listings[path] = listing;
      if (row[4] == true) _complete.add(path);
    }
    _reading.addAll((json['reading'] as List? ?? const []).cast<String>());
    failedFolders.addAll((json['failed'] as List).cast<String>());
  }

  Map<String, dynamic> toJson() => {
    'folders': [
      for (final entry in _listings.entries)
        [
          entry.key,
          entry.value.bytes,
          entry.value.files,
          [
            for (final (child, trash, stamp) in entry.value.children)
              [
                child.substring(entry.key.length + 1),
                trash,
                stamp?.modified,
                stamp?.reported,
                stamp?.files,
                stamp?.folders,
              ],
          ],
          _complete.contains(entry.key),
          if (entry.value.reused case final r?)
            [r.bytes, r.files, r.folders, r.trashBytes]
          else
            null,
          if (entry.value.stamp case final s?)
            [s.modified, s.reported, s.files, s.folders]
          else
            null,
          entry.value.at,
        ],
    ],
    'failed': failedFolders.toList(),
    'reading': _reading.toList(),
  };

  // Never promote a partial page or an opaque recursive total to a direct listing.
  Iterable<(String, SavedListing)> get measured sync* {
    for (final e in _listings.entries) {
      final v = e.value, stamp = v.stamp;
      if (stamp != null && v.reused == null && !failedFolders.contains(e.key)) {
        yield (
          e.key,
          (at: v.at, stamp: stamp, direct: v.direct(e.key, v.bytes, v.files)),
        );
      }
    }
  }

  Iterable<String> unfinished(String root) sync* {
    if (!_listings.containsKey(root)) yield root;
    yield* failedFolders;
    for (final path in _reading) {
      if (!_listings.containsKey(path)) yield path;
    }
  }

  final _reading = <String>{};

  int get folderCount => _listings.length;

  // A second interruption can occur before all cached branches are visited.
  ScanRecovery including(ScanRecovery? earlier) => ScanRecovery()
    .._listings.addAll(earlier?._listings ?? {})
    .._listings.addAll(_listings)
    .._complete.addAll(earlier?._complete ?? {})
    .._complete.addAll(_complete)
    .._reading.addAll(earlier?._reading ?? {})
    .._reading.addAll(_reading)
    ..failedFolders.addAll(
      earlier?.failedFolders.where((p) => !_listings.containsKey(p)) ?? {},
    )
    ..failedFolders.addAll(failedFolders);

  final _listings = <String, _Listing>{};
  final failedFolders = <String>{};
  final _complete = <String>{};
  bool wasComplete(String path, DateTime cutoff) =>
      _complete.contains(path) &&
      (_listings[path]?.at ?? 0) >= cutoff.millisecondsSinceEpoch;
}

class _Listing {
  int at = DateTime.now().millisecondsSinceEpoch;
  FolderStamp? stamp;
  int bytes = 0, files = 0;
  StorageScan? reused;
  FolderContents direct(String root, int bytes, int files) => (
    bytes: bytes,
    files: files,
    children: [
      for (final (path, trash, _) in children)
        (path.substring(root.length + 1), trash),
    ],
  );
  final children = <(String, bool, FolderStamp?)>[];
}

class _Folder {
  _Folder(this.path, this.parent, this.trash, [this.stamp, this.probe = false]);
  final bool probe;
  final FolderStamp? stamp;
  bool reused = false, estimated = false;
  final String path;
  final _Folder? parent;
  final bool trash;
  int bytes = 0, files = 0, folders = 1;
  int? trashBytes;
  bool complete = true;
  StorageScan get measurement =>
      (bytes: bytes, files: files, folders: folders, trashBytes: trashBytes);

  void finish() {
    final owner = parent;
    if (owner == null) return;
    if (!complete) owner.complete = false;
    if (estimated) owner.estimated = true;
    owner.bytes += bytes;
    owner.files += files;
    owner.folders += folders;
    final included = trash ? bytes : trashBytes;
    if (included != null) owner.trashBytes = (owner.trashBytes ?? 0) + included;
  }
}

/// Reads complete direct-child pages. A full scan ignores recursive metadata,
/// even if a directory is reported as empty. With [onIssue], keep reading
/// siblings after a failure. Only complete subtrees enter the returned map.
Future<Map<String, StorageScan>?> scanStorage(
  String root, {
  required Future<Json> Function(String path, String? cursor) read,
  required bool Function() current,
  required bool full,
  int concurrency = defaultScanConcurrency,
  void Function(int files, int folders)? progress,
  void Function(String path, String reason)? onIssue,
  void Function(StorageScan partial)? onPartial,
  ScanRun? run,
  ScanRecovery? resume,
  ScanRecovery? checkpoint,
  void Function()? onFirstListing,
  void Function(ScanRecovery)? onRecovery,
  void Function(String)? onRetry,
  ScanHealth? health,
  ScanPages? pages,
  void Function(String, String)? onFolderFailure,
  Map<String, String> excluded = const {},
  DateTime Function() now = DateTime.now,
  Future<void> Function(Duration) pause = Future<void>.delayed,
}) async {
  RangeError.checkValueInInterval(
    concurrency,
    1,
    maxScanConcurrency,
    "concurrency",
  );
  final pending = [_Folder(root, null, false)];
  // Start parents before children, then accumulate in reverse order. A
  // slow sibling never holds up a worker that can read another subtree.
  final started = <_Folder>[];
  var files = 0, active = 0;
  bool failed = false;
  final reader = ScanReader(
    concurrency,
    () => !failed && current(),
    read,
    pause,
    onRetry,
    health: health,
    pages: pages,
    now: now,
  );
  final recovery = full && onRecovery != null
      ? (checkpoint ?? ScanRecovery())
      : null;
  Completer<void>? waiting;
  void wake() {
    waiting?.complete();
    waiting = null;
  }

  Future<bool> readDirectory(_Folder dir) async {
    final entries = <String>{}, cursors = <String>{};
    started.add(dir);
    void skip(String reason, [String? path]) {
      recovery?.failedFolders.add(dir.path);
      run?.failures.add(dir.path);
      dir.complete = false;
      onFolderFailure?.call(dir.path, reason);
      onIssue?.call(path ?? dir.path, reason);
    }

    if (excluded[dir.path] case final reason?) {
      skip(reason);
      return true;
    }
    final saved = full ? resume?._listings[dir.path] : null;
    final cached =
        saved != null && saved.at >= (run?.cutoff?.millisecondsSinceEpoch ?? 0)
        ? saved
        : null;
    if (cached == null &&
        resume == null &&
        run?.useCache == true &&
        dir.parent != null) {
      final recent = run!.fresh?.call(dir.path);
      if (recent != null) {
        dir.reused = dir.estimated = true;
        dir.bytes = recent.bytes;
        dir.files = recent.files;
        dir.folders = recent.folders;
        dir.trashBytes = recent.trashBytes;
        files += recent.files;
        run.reused++;
        run.reusedBytes += recent.bytes;
        progress?.call(files, started.length);
        return true;
      }
    }
    var stamp = cached?.stamp ?? dir.stamp;
    // A cached parent has no fresh listing to provide its children's stamps.
    // Probe each child independently, including a separately selected subtree.
    if (cached == null &&
        stamp == null &&
        run?.inspect != null &&
        (dir.parent == null || dir.probe)) {
      try {
        final item = await run!.inspect!(dir.path);
        if (item['id'] == dir.path) stamp = folderStamp(item);
      } on ExpiredSession {
        rethrow;
      } on Exception {
        // Fall back to a real listing when metadata is unavailable.
      }
      if (!current()) return false;
    }
    if (stamp != null) run?.stamps[dir.path] = stamp;
    final direct =
        resume == null && run?.useCache == true && stamp != null && !dir.trash
        ? run?.lookup?.call(dir.path, stamp)
        : null;
    final reused =
        cached?.reused ??
        (direct == null
            ? null
            : (
                bytes: direct.bytes,
                files: direct.files,
                folders: 1,
                trashBytes: null,
              ));
    if (reused != null) {
      final listing = cached ?? (_Listing()..reused = reused);
      if (direct != null) {
        for (final (name, trash) in direct.children) {
          listing.children.add(('${dir.path}/$name', trash, null));
        }
      }
      recovery?._listings[dir.path] = listing;
      dir.estimated = true;
      dir.reused = listing.children.isEmpty;
      dir.bytes = reused.bytes;
      dir.files = reused.files;
      dir.folders = reused.folders;
      dir.trashBytes = reused.trashBytes;
      files += reused.files;
      if (cached == null) {
        run?.reused++;
        run?.reusedBytes += reused.bytes;
      }
      for (final (path, trash, _) in listing.children) {
        pending.add(_Folder(path, dir, trash, null, true));
      }
      if (!dir.reused) {
        run?.contents[dir.path] = listing.direct(
          dir.path,
          reused.bytes,
          reused.files,
        );
      }
      progress?.call(files, started.length);
      return true;
    }
    if (cached != null) {
      recovery?._listings[dir.path] = cached;
      if (cached.children.isNotEmpty) {
        run?.contents[dir.path] = cached.direct(
          dir.path,
          cached.bytes,
          cached.files,
        );
      }
      dir.bytes = cached.bytes;
      dir.files = cached.files;
      files += dir.files;
      for (final (path, trash, mark) in cached.children) {
        pending.add(_Folder(path, dir, trash, mark));
      }
      progress?.call(files, started.length);
      return true;
    }
    recovery?._reading.add(dir.path);
    run?.listed++;
    final listing = recovery == null && run == null ? null : _Listing();
    String? next;
    do {
      if (failed || !current()) return false;
      Json? page;
      try {
        page = full
            ? await reader.page(
                dir.path,
                next,
                (reason) => skip(
                  '$reason · Page ${cursors.length + 1} · ${entries.length} entries read',
                ),
              )
            : await read(dir.path, next);
        if (page == null) break;
      } on ExpiredSession {
        rethrow;
      } on Exception catch (error) {
        if (onIssue == null) rethrow;
        skip(scanError(error));
        break;
      }
      if (failed || !current()) return false;
      final items = page['items'];
      if (items is! List) {
        skip('No folder listing');
        break;
      }
      for (final item in items) {
        final id = item is Json ? item['id'] : null;
        if (id is! String || !id.startsWith('${dir.path}/')) {
          skip('Invalid entry');
          continue;
        }
        final name = id.substring(dir.path.length + 1);
        if (!validStorageName(name)) {
          skip('Invalid entry');
          continue;
        }
        if (!entries.add(id)) {
          skip('Duplicate entry', id);
          continue;
        }
        final status = item['status'];
        if (status is! Json) {
          skip('Missing metadata', id);
          continue;
        }
        final folder = status['type'] == 'DIRECTORY';
        final size = reportedBytes(item);
        if (folder && (full || size == null)) {
          final trash = status['icon'] == 'DIRECTORY_TRASH';
          final mark = folderStamp(item);
          pending.add(_Folder(id, dir, trash, mark));
          listing?.children.add((id, trash, mark));
        } else if (size != null && (!full || status['type'] == 'FILE')) {
          if (!folder) {
            files++;
            dir.files++;
          }
          dir.bytes += size;
          run?.readBytes += size;
        } else {
          skip(
            size == null ? 'Size unavailable' : 'Unsupported entry type',
            id,
          );
        }
      }
      progress?.call(files, started.length);
      if (pending.isNotEmpty) wake();
      final cursor = page['next'];
      if (cursor != null && (cursor is! String || !cursors.add(cursor))) {
        skip('Incomplete pagination');
        break;
      }
      next = cursor;
    } while (next != null && next.isNotEmpty);
    if (dir.complete && listing != null) {
      recovery?._reading.remove(dir.path);
      listing.stamp = stamp;
      listing.bytes = dir.bytes;
      listing.files = dir.files;
      if (listing.children.isNotEmpty) {
        run?.contents[dir.path] = listing.direct(
          dir.path,
          dir.bytes,
          dir.files,
        );
      }
      recovery?._listings[dir.path] = listing;
      if (recovery?.folderCount == 1) onFirstListing?.call();
    }
    return dir.complete || onIssue != null;
  }

  Future<void> worker() async {
    while (!failed && current()) {
      if (pending.isEmpty) {
        if (active == 0) return;
        await (waiting ??= Completer<void>()).future;
        continue;
      }
      active++;
      try {
        if (!await readDirectory(pending.removeLast())) failed = true;
      } catch (_) {
        failed = true;
        rethrow;
      } finally {
        active--;
        if (failed || active == 0 || pending.isNotEmpty) wake();
      }
    }
  }

  await Future.wait(List.generate(full ? concurrency : 1, (_) => worker()));
  if (failed || !current() || pending.isNotEmpty) return null;
  final totals = <String, StorageScan>{};
  for (final dir in started.reversed) {
    dir.finish();
    if (dir.complete && (full || dir.parent == null)) {
      recovery?._complete.add(dir.path);
      if (dir.estimated) run?.estimated.add(dir.path);
      if (!dir.reused || dir.parent == null) totals[dir.path] = dir.measurement;
    } else if (dir.parent == null) {
      onPartial?.call(dir.measurement);
    }
  }
  if (recovery != null && recovery.failedFolders.isNotEmpty) {
    onRecovery!(recovery);
  }
  return totals;
}

// For directories sizeInBytes is the directory entry, not its contents.
int? reportedBytes(Json file) {
  final status = file['status'];
  final value =
      status?[status?['type'] == 'DIRECTORY'
          ? 'sizeIncludingChildrenInBytes'
          : 'sizeInBytes'];
  return value is int && value >= 0 ? value : null;
}
