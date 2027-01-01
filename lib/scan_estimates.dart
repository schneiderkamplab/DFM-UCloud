import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier, mapEquals;
import 'package:path_provider/path_provider.dart';

import 'cloud.dart' show Json;
import 'storage_scan.dart';
import 'index_manifest.dart' show indexFormat;
import 'scan_journal.dart';

part 'scan_snapshot.dart';

typedef SizeEstimate = ({
  int bytes,
  DateTime at,
  StorageScan? scan,
  String root,
  DateTime? verified,
  FolderStamp? stamp,
  bool estimated,
  bool jobIndex,
});
typedef ScanCoverage = ({
  int known,
  int measured,
  int estimated,
  int bytes,
  DateTime? oldest,
  DateTime? newest,
  int incomplete,
  int partialBytes,
  DateTime? partialAt,
});
typedef PartialSize = ({int bytes, DateTime at});
typedef _Records = Map<String, SizeEstimate>;

String _digest(String input) => sha256.convert(utf8.encode(input)).toString();

/// One per workspace. Disk records contain scoped digests and counts, never
/// account names, file names, raw paths or credentials.
class ScanEstimates extends ChangeNotifier {
  final _drives = <String, String>{};
  final _partials = <String, PartialSize>{};
  String _wallet(String provider, String category) =>
      _digest(jsonEncode([_namespace, provider, category]));

  /// Index whole drive roots only. Never infer a wallet from a title or a
  /// matching provider alone, or add subfolders to their parent's total.
  void rememberDrives(
    Iterable<Json> drives, {
    required String? project,
    required String account,
  }) {
    final next = <String, String>{};
    for (final drive in drives) {
      final owner = drive['owner'];
      if (owner is Json &&
          (owner['project'] != project ||
              (project == null && owner['createdBy'] != account))) {
        continue;
      }
      final product = drive['specification']?['product'];
      if (product is! Json || drive['id'] is! String) continue;
      final provider = product['provider'], category = product['category'];
      if (provider is String &&
          provider.isNotEmpty &&
          category is String &&
          category.isNotEmpty) {
        next[_id('/${drive["id"]}')] = _wallet(provider, category);
      }
    }
    if (mapEquals(next, _drives)) return;
    _drives
      ..clear()
      ..addAll(next);
    _dirty = true;
    notifyListeners();
  }

  PartialSize? partial(String path) =>
      _partials.isEmpty ? null : _partials[_id(path)];

  ScanCoverage coverage(String provider, String category) {
    final key = _wallet(provider, category);
    int known = 0,
        measured = 0,
        estimated = 0,
        bytes = 0,
        incomplete = 0,
        partialBytes = 0;
    DateTime? oldest, newest, partialAt;
    for (final entry in _drives.entries) {
      if (entry.value != key) continue;
      known++;
      final result = _entries[entry.key];
      final pending = _partials[entry.key];
      if (pending != null) {
        incomplete++;
        partialBytes += pending.bytes;
        if (partialAt == null || pending.at.isBefore(partialAt)) {
          partialAt = pending.at;
        }
      }
      if (result == null) continue;
      measured++;
      if (result.estimated) estimated++;
      bytes += result.bytes;
      if (oldest == null || result.at.isBefore(oldest)) oldest = result.at;
      if (newest == null || result.at.isAfter(newest)) newest = result.at;
    }
    return (
      known: known,
      measured: measured,
      estimated: estimated,
      bytes: bytes,
      oldest: oldest,
      newest: newest,
      incomplete: incomplete,
      partialBytes: partialBytes,
      partialAt: partialAt,
    );
  }

  // Only non-leaves need a child index. Store its names encrypted inside
  // the same atomic snapshot as the hashed totals.
  final _retained = <String, SavedListing>{};
  final _branches = <String, FolderContents>{};
  late final ScanJournal _protection;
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
    _protection = ScanJournal('folder-tree-v1', key, directory: directory);
    try {
      final support = directory ?? await getApplicationSupportDirectory();
      final file = File('${support.path}/drive-estimates-v1/$key.jsonl');
      _file = file;
      if (await file.exists()) {
        final loaded = await _read(file);
        _entries.addAll(loaded.entries);
        _invalidated.addAll(loaded.invalidated);
        _drives.addAll(loaded.drives);
        _partials.addAll(loaded.partials);
        if (loaded.tree case final encoded?) {
          try {
            final tree = await _decodeBranches(_protection, encoded);
            _branches.addAll(tree.branches);
            _retained.addAll(tree.retained);
          } catch (_) {
            // Keep totals visible. Rebuild unavailable indexes by listing.
          }
        }
        notifyListeners();
      }
    } catch (_) {
      // An absent or damaged cache must not block opening Drives.
    }
  }

  String _id(String path) =>
      _lookup.putIfAbsent(path, () => _digest('${_namespace ?? ''}:$path'));
  SizeEstimate? operator [](String path) =>
      _entries.isEmpty ? null : _entries[_id(path)];
  bool get hasMeasurements => _entries.isNotEmpty || _partials.isNotEmpty;
  void resetLookup() => _lookup.clear();

  bool fresh(String path, DateTime cutoff) {
    final entry = this[path];
    return entry != null &&
        !entry.at.isBefore(cutoff) &&
        !entry.at.isAfter(DateTime.now()) &&
        partial(path) == null &&
        !_invalidated.contains(_id(path));
  }

  final _invalidated = <String>{};

  FolderContents? reuse(String path, FolderStamp current, {DateTime? cutoff}) {
    final saved = _retained[_id(path)];
    if (saved != null) {
      return saved.stamp == current &&
              saved.at >= (cutoff?.millisecondsSinceEpoch ?? 0)
          ? saved.direct
          : null;
    }
    if (cutoff != null && !fresh(path, cutoff)) return null;
    final entry = this[path];
    if (entry == null || entry.stamp != current || partial(path) != null) {
      return null;
    }
    final scan = entry.scan;
    if (scan == null) return null;
    if (scan.folders == 1) {
      return (bytes: scan.bytes, files: scan.files, children: const []);
    }
    return _branches[_id(path)];
  }

  int retain(String root, ScanRecovery recovery) {
    for (final path in recovery.unfinished(root)) {
      final key = _id(path);
      _invalidate(key);
    }
    var count = 0;
    for (final (path, saved) in recovery.measured) {
      _retained[_id(path)] = saved;
      count++;
    }
    _lookup.clear();
    _dirty = true;
    return count;
  }

  void discardMeasurements() {
    _entries.clear();
    _branches.clear();
    _invalidated.clear();
    _retained.clear();
    _partials.clear();
    _lookup.clear();
    _dirty = true;
    notifyListeners();
  }

  /// Invalidate the affected directory and its ancestors. Preserve measured
  /// totals for display until a later scan replaces them.
  void changed(String path) {
    while (path.isNotEmpty) {
      final key = _id(path);
      _invalidate(key);
      final i = path.lastIndexOf('/');
      if (i <= 0) break;
      path = path.substring(0, i);
    }
  }

  void _invalidate(String key) {
    if (_entries.containsKey(key) && _invalidated.add(key)) _dirty = true;
    if (_retained.remove(key) != null) _dirty = true;
    final v = _entries[key];
    if (v != null && v.stamp != null) {
      _entries[key] = (
        bytes: v.bytes,
        at: v.at,
        scan: v.scan,
        root: v.root,
        verified: v.verified,
        jobIndex: v.jobIndex,
        stamp: null,
        estimated: v.estimated,
      );
      _dirty = true;
    }
  }

  void forget(String root) {
    changed(root);
    final id = _id(root);
    _partials.remove(id);
    _entries.removeWhere((path, value) => path == id || value.root == id);
    _branches.removeWhere((key, _) => !_entries.containsKey(key));
    _dirty = true;
    notifyListeners();
  }

  void accept(
    String root,
    Map<String, StorageScan> totals,
    DateTime at, {
    StorageScan? partial,
    ScanRun? run,
  }) {
    if (partial != null || run == null) changed(root);
    for (final path in run?.failures ?? const <String>{}) {
      changed(path);
    }
    final source = _id(root);
    if (partial != null && (_entries[source]?.at.isBefore(at) ?? true)) {
      final last = _partials[source];
      if (last == null || at.isAfter(last.at)) {
        _partials[source] = (bytes: partial.bytes, at: at);
      }
    }
    for (final entry in totals.entries) {
      final key = _id(entry.key);
      final previous = _entries[key];
      if (previous != null && !at.isAfter(previous.at)) continue;
      if (_partials[key]?.at.isAfter(at) != true) _partials.remove(key);
      _invalidated.remove(key);
      _retained.remove(key);
      _branches.remove(key);
      if (run?.contents[entry.key] case final contents?) {
        _branches[key] = contents;
      }
      final estimated = run?.estimated.contains(entry.key) ?? false;
      _entries[key] = (
        estimated: estimated,
        jobIndex: run?.jobIndex ?? false,
        verified: estimated ? previous?.verified : at,
        stamp: run?.stamps[entry.key],
        bytes: entry.value.bytes,
        at: at,
        scan: entry.value,
        root: source,
      );
    }
    if (totals.containsKey(root) && partial == null && run != null) {
      _updateParents(root, at);
    }
    _lookup.clear();
    _dirty = true;
    notifyListeners();
  }

  // Rebuild only parents with all children accounted for. A missing sibling
  // or unknown membership must never be treated as zero bytes.
  void _updateParents(String path, DateTime at) {
    while (path.lastIndexOf('/') > 0) {
      final split = path.lastIndexOf('/');
      final name = path.substring(split + 1);
      path = path.substring(0, split);
      final key = _id(path), old = _entries[key], direct = _branches[key];
      if (old == null ||
          !old.at.isBefore(at) ||
          direct == null ||
          partial(path) != null ||
          !direct.children.any((child) => child.$1 == name)) {
        return;
      }
      var bytes = direct.bytes, files = direct.files, folders = 1;
      int? trash;
      for (final (child, bin) in direct.children) {
        final id = '$path/$child';
        final scan = this[id]?.scan;
        if (scan == null || partial(id) != null) return;
        bytes += scan.bytes;
        files += scan.files;
        folders += scan.folders;
        final amount = bin ? scan.bytes : scan.trashBytes;
        if (amount != null) trash = (trash ?? 0) + amount;
      }
      _entries[key] = (
        bytes: bytes,
        at: at,
        root: old.root,
        stamp: old.stamp,
        verified: old.verified,
        jobIndex: false,
        estimated: true,
        scan: (bytes: bytes, files: files, folders: folders, trashBytes: trash),
      );
    }
  }

  /// lastUpdatedAt belongs only to the requested directory. A truncated
  /// treemap can still include its exact recursive aggregate at the root.
  bool reconcile(
    String path,
    Json result, {
    int? reported,
    bool initial = false,
  }) {
    final old = this[path],
        time = result['lastUpdatedAt'],
        entries = result['entries'];
    final pending = partial(path)?.at;
    final baseline = old == null || pending != null && pending.isAfter(old.at)
        ? pending
        : old.at;
    if ((!initial && baseline == null) ||
        time is! int ||
        time <= (baseline?.millisecondsSinceEpoch ?? 0) ||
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
    changed(path);
    _invalidated.remove(_id(path));
    _branches.remove(_id(path));
    _entries[_id(path)] = (
      estimated: false,
      verified: old?.verified,
      jobIndex: false,
      stamp: null,
      bytes: bytes,
      at: DateTime.fromMillisecondsSinceEpoch(time),
      scan: null,
      root: old?.root ?? _id(path),
    );
    if ((_partials[_id(path)]?.at.millisecondsSinceEpoch ?? 0) <= time) {
      _partials.remove(_id(path));
    }
    _dirty = true;
    notifyListeners();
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
        final entries = Map.of(_entries),
            drives = Map.of(_drives),
            partials = Map.of(_partials),
            invalidated = Set.of(_invalidated);
        String? encoded;
        if (_branches.isNotEmpty || _retained.isNotEmpty) {
          try {
            encoded = await _encodeBranches(_protection, _branches, _retained);
          } catch (_) {
            // No secure store. Keep the hashed totals without any names.
            await _write(file, entries, drives, partials, invalidated, null);
            rethrow;
          }
        }
        await _write(file, entries, drives, partials, invalidated, encoded);
      } catch (_) {
        _dirty = true;
        return false;
      }
    }
    return true;
  }
}
