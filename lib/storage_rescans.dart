import 'package:flutter/foundation.dart';

import 'cloud.dart' show Json;
import 'storage_scan.dart';

/// Session-owned. Each drive is published atomically, even in a batch.
class StorageRescans extends ChangeNotifier {
  int _generation = 0;
  bool running = false;
  String title = '', detail = '';
  int completed = 0;
  final issues = <String>[];

  String _counts(int files, int folders) =>
      "$files ${files == 1 ? 'file' : 'files'} · $folders ${folders == 1 ? 'folder' : 'folders'}";

  void dismiss() {
    if (running) return;
    title = '';
    issues.clear();
    notifyListeners();
  }

  void cancel() {
    if (!running) return;
    _generation++;
    running = false;
    title = 'Scan cancelled';
    detail = '$completed completed · Partial results discarded';
    notifyListeners();
  }

  @override
  void dispose() {
    _generation++;
    running = false;
    super.dispose();
  }

  Future<void> start({
    required Map<String?, String> spaces,
    required bool Function(String?) allowed,
    required Future<Map<String, String>> Function(String?, bool Function())
    roots,
    required Future<Json> Function(String?, String, String?) read,
    required Future<bool> Function(
      String?,
      String,
      Map<String, StorageScan>,
      DateTime,
    )
    publish,
  }) async {
    if (running || spaces.isEmpty) return;
    final run = ++_generation;
    running = true;
    completed = 0;
    issues.clear();
    var files = 0, folders = 0;
    final throttle = Stopwatch()..start();
    for (final (index, space) in spaces.entries.indexed) {
      final scope = space.key;
      bool current() => run == _generation && allowed(scope);
      if (run != _generation) return;
      final label = spaces.length == 1
          ? space.value
          : '${index + 1}/${spaces.length} · ${space.value}';
      title = 'Scanning $label';
      detail = 'Checking drives…';
      notifyListeners();
      Map<String, String> drives;
      try {
        if (!current()) throw StateError('Unavailable');
        drives = await roots(scope, current);
      } catch (_) {
        if (run != _generation) return;
        issues.add('${space.value} · Cannot list drives');
        continue;
      }
      for (final (i, drive) in drives.entries.indexed) {
        if (run != _generation) return;
        if (!current()) {
          issues.add('${space.value} · Access changed');
          break;
        }
        final name = '${space.value} · ${drive.value}';
        title = 'Scanning $label · ${drive.value}';
        final position = drives.length == 1
            ? ''
            : 'Drive ${i + 1}/${drives.length} · ';
        void progress(int f, int d) {
          detail = '$position${_counts(files + f, folders + d)}';
          if (throttle.elapsedMilliseconds >= 200) {
            throttle.reset();
            notifyListeners();
          }
        }

        progress(0, 0);
        notifyListeners();
        try {
          final totals = await scanStorage(
            drive.key,
            full: true,
            current: current,
            read: (dir, next) => read(scope, dir, next),
            progress: progress,
          );
          if (run != _generation) return;
          if (totals == null || !current()) {
            issues.add('$name · Incomplete listing');
            continue;
          }
          final total = totals[drive.key]!;
          // Publish synchronously before waiting for persistence. Cancellation
          // while saving keeps this completed drive and skips the next one.
          final saved = publish(scope, drive.key, totals, DateTime.now());
          completed++;
          files += total.files;
          folders += total.folders;
          if (!await saved && run == _generation) {
            issues.add('$name · Saved in memory only');
          }
        } catch (_) {
          if (run != _generation) return;
          issues.add('$name · Could not read every folder or file size');
        }
      }
    }
    if (run != _generation) return;
    running = false;
    title = issues.isNotEmpty
        ? 'Scan incomplete'
        : completed == 0
        ? 'No matching drives'
        : 'Scan complete';
    detail = '$completed completed · ${_counts(files, folders)}';
    notifyListeners();
  }
}
