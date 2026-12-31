import 'dart:async';

import 'cloud.dart' show Json, rows;

typedef StorageScan = ({int bytes, int files, int folders, int? trashBytes});

class _Folder {
  _Folder(this.path, this.parent, this.trash);
  final String path;
  final _Folder? parent;
  final bool trash;
  int bytes = 0, files = 0, folders = 1;
  int? trashBytes;

  void finish() {
    final owner = parent;
    if (owner == null) return;
    owner.bytes += bytes;
    owner.files += files;
    owner.folders += folders;
    final included = trash ? bytes : trashBytes;
    if (included != null) owner.trashBytes = (owner.trashBytes ?? 0) + included;
  }
}

/// Reads complete direct-child pages. A full scan ignores recursive metadata,
/// even if a directory is reported as empty. No partial values are published.
Future<Map<String, StorageScan>?> scanStorage(
  String root, {
  required Future<Json> Function(String path, String? cursor) read,
  required bool Function() current,
  required bool full,
  void Function(int files, int folders)? progress,
}) async {
  final pending = [_Folder(root, null, false)];
  // Start parents before children, then accumulate in reverse order. A
  // slow sibling never holds up a worker that can read another subtree.
  final started = <_Folder>[];
  var files = 0, active = 0;
  bool failed = false;
  Completer<void>? waiting;
  void wake() {
    waiting?.complete();
    waiting = null;
  }

  Future<bool> readDirectory(_Folder dir) async {
    final entries = <String>{}, cursors = <String>{};
    started.add(dir);
    String? next;
    do {
      if (failed || !current()) return false;
      final page = await read(dir.path, next);
      if (failed || !current()) return false;
      if (page['items'] is! List) return false;
      for (final item in rows(page['items'])) {
        final String id = item['id'];
        if (!entries.add(id)) return false;
        final status = item['status'];
        if (status is! Json) return false;
        final folder = status['type'] == 'DIRECTORY';
        final size = reportedBytes(item);
        if (folder && (full || size == null)) {
          pending.add(_Folder(id, dir, status['icon'] == 'DIRECTORY_TRASH'));
        } else if (size != null && (!full || status['type'] == 'FILE')) {
          if (!folder) {
            files++;
            dir.files++;
          }
          dir.bytes += size;
        } else {
          return false;
        }
      }
      progress?.call(files, started.length);
      if (pending.isNotEmpty) wake();
      next = page['next'];
      if (next != null && !cursors.add(next)) return false;
    } while (next != null && next.isNotEmpty);
    return true;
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

  await Future.wait(List.generate(full ? 4 : 1, (_) => worker()));
  if (failed || !current() || pending.isNotEmpty) return null;
  final totals = <String, StorageScan>{};
  for (final dir in started.reversed) {
    dir.finish();
    if (full || dir.parent == null) {
      totals[dir.path] = (
        bytes: dir.bytes,
        files: dir.files,
        folders: dir.folders,
        trashBytes: dir.trashBytes,
      );
    }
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
