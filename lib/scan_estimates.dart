import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import 'cloud.dart' show Json;
import 'storage_scan.dart';

typedef SizeEstimate = ({
  int bytes,
  DateTime at,
  StorageScan? scan,
  String root,
});
typedef _Records = Map<String, SizeEstimate>;

String _digest(String input) => sha256.convert(utf8.encode(input)).toString();

/// One per workspace. Disk records contain scoped digests and counts, never
/// account names, file names, raw paths or credentials.
class ScanEstimates {
  final _entries = <String, SizeEstimate>{};
  final _lookup = <String, String>{};
  String? _namespace;
  File? _file;
  Future<void>? _restore;
  Future<bool>? _writing;
  bool _dirty = false;

  Future<void> restore(
    String origin,
    String account,
    String? project, {
    Directory? directory,
  }) => _restore ??= _load(
    _digest(jsonEncode([origin, account, project])),
    directory,
  );

  Future<void> _load(String key, Directory? directory) async {
    if (directory == null && Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    _namespace = key;
    try {
      final support = directory ?? await getApplicationSupportDirectory();
      final file = File('${support.path}/drive-estimates-v1/$key.jsonl');
      _file = file;
      if (await file.exists()) _entries.addAll(await _read(file));
    } catch (_) {
      // An absent or damaged cache must not block opening Drives.
    }
  }

  String _id(String path) =>
      _lookup.putIfAbsent(path, () => _digest('${_namespace ?? ''}:$path'));
  SizeEstimate? operator [](String path) =>
      _entries.isEmpty ? null : _entries[_id(path)];
  void resetLookup() => _lookup.clear();

  void forget(String root) {
    final id = _id(root);
    _entries.removeWhere((path, value) => path == id || value.root == id);
    _dirty = true;
  }

  void accept(String root, Map<String, StorageScan> totals, DateTime at) {
    final source = _id(root);
    for (final entry in totals.entries) {
      final key = _id(entry.key);
      final previous = _entries[key];
      if (previous != null && !at.isAfter(previous.at)) continue;
      _entries[key] = (
        bytes: entry.value.bytes,
        at: at,
        scan: entry.value,
        root: source,
      );
    }
    _lookup.clear();
    _dirty = true;
  }

  /// lastUpdatedAt belongs only to the requested directory. A truncated
  /// treemap can still include its exact recursive aggregate at the root.
  bool reconcile(String path, Json result, {int? reported}) {
    final old = this[path],
        time = result['lastUpdatedAt'],
        entries = result['entries'];
    if (old == null ||
        time is! int ||
        time <= old.at.millisecondsSinceEpoch ||
        time > DateTime.now().millisecondsSinceEpoch ||
        result['indexing'] == true ||
        entries is! List) {
      return false;
    }
    final exact = entries.whereType<Json>().where((row) => row['path'] == path);
    if (exact.length != 1) return false;
    final entry = exact.single;
    final bytes = entry['sizeInBytes'];
    if (entry['type'] != 'DIRECTORY' ||
        bytes is! int ||
        bytes < 0 ||
        (result['complete'] != true && reported != bytes)) {
      return false;
    }
    _entries[_id(path)] = (
      bytes: bytes,
      at: DateTime.fromMillisecondsSinceEpoch(time),
      scan: null,
      root: old.root,
    );
    _dirty = true;
    return true;
  }

  Future<bool> save() {
    if (_namespace == null) return Future.value(true);
    return _writing ??= _flush().whenComplete(() => _writing = null);
  }

  Future<bool> _flush() async {
    final file = _file;
    if (file == null) return false;
    while (_dirty) {
      _dirty = false;
      try {
        await _write(file, _entries);
      } catch (_) {
        _dirty = true;
        return false;
      }
    }
    return true;
  }
}

// Encode off the UI isolate and replace the old snapshot only after the
// complete new file has flushed. Stream records to avoid a giant JSON string.
Future<void> _write(File file, _Records entries) => Isolate.run(() async {
  await file.parent.create(recursive: true);
  final tmp = File('${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
  try {
    final out = tmp.openWrite();
    try {
      var pending = 0;
      for (final entry in entries.entries) {
        final v = entry.value, scan = v.scan;
        out.writeln(
          jsonEncode([
            entry.key,
            v.root,
            v.at.millisecondsSinceEpoch,
            v.bytes,
            if (scan != null) ...[scan.files, scan.folders, scan.trashBytes],
          ]),
        );
        if (++pending % 1024 == 0) await out.flush();
      }
      await out.flush();
    } finally {
      await out.close();
    }
    await tmp.rename(file.path);
  } finally {
    if (await tmp.exists()) await tmp.delete();
  }
});

Future<_Records> _read(File file) => Isolate.run(() async {
  final records = <String, SizeEstimate>{};
  final times = <int, DateTime>{};
  await for (final line
      in file
          .openRead()
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
    final row = jsonDecode(line) as List;
    if (row.length != 4 && row.length != 7) throw const FormatException();
    final int time = row[2], bytes = row[3];
    if (bytes < 0 || time <= 0) throw const FormatException();
    records[row[0] as String] = (
      root: row[1] as String,
      at: times.putIfAbsent(
        time,
        () => DateTime.fromMillisecondsSinceEpoch(time),
      ),
      bytes: bytes,
      scan: row.length == 4
          ? null
          : (
              bytes: bytes,
              files: row[4] as int,
              folders: row[5] as int,
              trashBytes: row[6] as int?,
            ),
    );
  }
  return records;
});
