import 'dart:async';

import 'package:flutter/foundation.dart';

import 'cloud.dart' show Json;
import 'scan_journal.dart';
import 'scan_settings.dart';
import 'scan_reader.dart';
import 'storage_scan.dart';

part 'scan_resume.dart';
part 'scan_retries.dart';

/// Immutable scope and adapters captured at confirmation, not dequeue time.
class ScanRequest {
  ScanRequest({
    required Map<String?, String> spaces,
    this.mode = ScanMode.refresh,
    this.lookup,
    this.inspect,
    this.retain,
    this.recent,
    this.jobScan,
    this.pauseJob,
    this.providerFor,
    required this.target,
    required this.members,
    required this.allowed,
    required this.roots,
    required this.read,
    required this.publish,
  }) : spaces = Map.unmodifiable(spaces),
       _retry = false;

  ScanRequest._resume(
    ScanRequest source,
    String? scope,
    MapEntry<String, String> drive,
  ) : spaces = Map.unmodifiable({scope: source.spaces[scope]!}),
      mode = source.mode,
      lookup = source.lookup,
      inspect = source.inspect,
      retain = source.retain,
      recent = source.recent,
      jobScan = null,
      pauseJob = null,
      providerFor = source.providerFor,
      target = drive,
      members = source.members,
      allowed = source.allowed,
      roots = ((_, _) async => {drive.key: drive.value}),
      read = source.read,
      publish = source.publish,
      _retry = true;
  ScanMode mode;
  bool useJobs = false;
  final _startedJobs = <(String?, String)>{};
  final Future<bool?> Function(
    String?,
    MapEntry<String, String>,
    ScanMode,
    bool Function(),
    void Function(),
  )?
  jobScan;
  final void Function()? pauseJob;
  final FolderContents? Function(String?, String, FolderStamp, DateTime)?
  lookup;
  final Future<Json> Function(String?, String)? inspect;
  final StorageScan? Function(String?, String, DateTime)? recent;
  final Future<int> Function(String?, String, ScanRecovery)? retain;
  final String? Function(String?, String)? providerFor;
  bool _automatic = false;
  final _plans = <ScanTarget, _RetryPlan>{};
  bool _retry;
  final _done = <(String?, String)>{};
  final _prior = <(String?, String), ScanRecovery>{};
  final _progress = <(String?, String), ScanRecovery>{};

  final Map<String?, String> spaces;
  final MapEntry<String, String>? target;
  final bool members;
  final bool Function(String?) allowed;
  final Future<Map<String, String>> Function(String?, bool Function()) roots;
  final Future<Json> Function(String?, String, String?, int) read;
  final Future<bool> Function(
    String?,
    String,
    Map<String, StorageScan>,
    StorageScan?,
    DateTime,
    ScanRun,
  )
  publish;

  String get label =>
      target?.value ??
      (spaces.length > 1 ? 'All connected workspaces' : 'All drives');
  String get description {
    final scope = spaces.length == 1
        ? spaces.values.single
        : '${spaces.length} workspaces';
    if (target != null) return '${mode.label} · $scope · ${target!.key}';
    return '${mode.label} · $scope · ${members ? "Including member drives" : "Excluding member drives"}';
  }

  bool matches(ScanRequest other) =>
      mode == other.mode &&
      useJobs == other.useJobs &&
      target?.key == other.target?.key &&
      members == other.members &&
      setEquals(spaces.keys.toSet(), other.spaces.keys.toSet());
}

typedef _Incomplete = ({
  ScanRequest request,
  ScanRecovery recovery,
  _RetryPlan plan,
  StorageScan partial,
  List<String> issues,
});

/// One queue per signed-in session. A cancelled request drains outstanding
/// reads before the next request can use the configured reader budget.
class StorageRescans extends ChangeNotifier {
  StorageRescans({required bool demo, this._now = DateTime.now})
    : settings = ScanSettings(demo: demo);
  final DateTime Function() _now;
  final _health = <Object, ScanHealth>{};
  final _delays = <Timer, Completer<void>>{};
  Timer? _retryTimer;
  bool retriesPaused = false;
  final ScanSettings settings;
  ScanJournal? _journal;
  Timer? _timer;
  final _paused = <ScanRequest>[];
  Future<void>? _saving;
  int _kept = 0;
  bool get transitioning => _saving != null || (_draining && _active == null);
  bool get paused => _paused.isNotEmpty;
  bool saveFailed = false;
  bool _restoring = false;
  bool _writing = false;
  bool _dirty = false;
  Completer<void>? _flushed;
  void _updated() => notifyListeners();
  void _save() => unawaited(checkpoint());
  final _pending = <ScanRequest>[];
  ScanRequest? _active;
  ScanRequest? get active => _active;
  int get waitingCount => _pending.length;
  List<ScanRequest> get pending => List.unmodifiable(_pending);
  bool _disposed = false, _draining = false;
  bool get running => _active != null || _pending.isNotEmpty;
  int reusedBytes = 0, readBytes = 0;
  int _reused = 0, _listed = 0, _cachedTotals = 0;
  String _summary([ScanRun? run]) {
    final reuse = _reused + (run?.reused ?? 0);
    final listed = _listed + (run?.listed ?? 0);
    return [
      if (reuse > 0 || listed > 0) '$reuse folders reused · $listed listed',
      if (_cachedTotals > 0) '$_cachedTotals cached',
    ].join(' · ');
  }

  int _files = 0, _folders = 0, _cancelled = 0;
  String title = '', detail = '';
  int completed = 0;
  final _other = <String>[];
  final _incomplete = <(String?, String), _Incomplete>{};
  List<String> get issues => [
    ..._other,
    for (final item in _incomplete.values) ...item.issues,
  ];
  int get failedFolders => _incomplete.values.fold(
    0,
    (n, item) => n + item.recovery.failedFolders.length,
  );

  void retryFailed() {
    if (_disposed || _draining || running || paused || _incomplete.isEmpty) {
      return;
    }
    _retryTimer?.cancel();
    for (final item in _incomplete.values) {
      item.plan.due = null;
      item.plan.round = 0;
      item.request._automatic = false;
      _pending.add(item.request);
    }
    unawaited(_drain(retry: true));
  }

  void _clearResults() {
    _retryTimer?.cancel();
    retriesPaused = false;
    reusedBytes = readBytes = 0;
    _reused = _listed = _cachedTotals = 0;
    completed = _files = _folders = _cancelled = 0;
    _kept = 0;
    _other.clear();
    _incomplete.clear();
  }

  String _counts(int files, int folders) =>
      "$files ${files == 1 ? 'file' : 'files'} · $folders ${folders == 1 ? 'folder' : 'folders'}";

  void dismiss() {
    if (running) return;
    title = '';
    _paused.clear();
    _clearResults();
    _save();
    notifyListeners();
  }

  void remove(ScanRequest request) {
    if (_pending.remove(request)) {
      _save();
      notifyListeners();
    }
  }

  void pause() {
    final request = _active;
    if (request == null || _disposed) return;
    _stopDelays();
    request.pauseJob?.call();
    _paused.addAll([request, ..._pending]);
    _pending.clear();
    _active = null;
    for (final e in request._prior.entries) {
      final live = request._progress[e.key];
      if (live != null) request._progress[e.key] = live.including(e.value);
    }
    request._prior.clear();
    _showPaused();
    _save();
  }

  Future<void> _keep(ScanRequest request) async {
    if (request.retain == null) return;
    for (final e in request._progress.entries) {
      final (scope, path) = e.key;
      if (!request.allowed(scope)) continue;
      try {
        _kept += await request.retain!(
          scope,
          path,
          e.value.including(request._prior[e.key]),
        );
      } catch (_) {
        if (!_disposed) {
          _other.add('Could not save cancelled scan measurements.');
        }
      }
    }
  }

  void cancel() {
    if (_disposed || transitioning || (_active == null && !paused)) return;
    final request = _active ?? _paused.removeAt(0);
    _stopDelays();
    request.pauseJob?.call();
    _active = null;
    _cancelled++;
    _saving = _keep(request).whenComplete(() {
      _saving = null;
      if (_disposed) return;
      if (paused) {
        _showPaused();
      } else if (!_draining) {
        title = 'Scan cancelled';
        detail = '$_kept folder listings kept';
        notifyListeners();
        if (_pending.isNotEmpty) unawaited(_drain(retry: true));
      }
      _save();
    });
    title = 'Scan cancelled';
    detail = 'Keeping completed folder listings…';
    _save();
    notifyListeners();
  }

  void discardRetries(String? scope) {
    _incomplete.removeWhere((key, _) => key.$1 == scope);
    if (_incomplete.isEmpty && !running && !paused) {
      dismiss();
    } else {
      _save();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _stopDelays();
    _retryTimer?.cancel();
    _timer?.cancel();
    if ((running || _dirty) && _journal != null) {
      unawaited(_journal!.save(_snapshot()).catchError((Object _) {}));
    }
    _disposed = true;
    settings.dispose();
    _active = null;
    _pending.clear();
    _clearResults();
    super.dispose();
  }

  bool enqueue(ScanRequest request) {
    if (_disposed ||
        request.spaces.isEmpty ||
        _paused.any(request.matches) ||
        _active?.matches(request) == true ||
        _pending.any(request.matches)) {
      return false;
    }
    if (paused || _restoring) {
      _paused.add(request);
      _showPaused();
      if (!_restoring) _save();
      return true;
    }
    _pending.add(request);
    if (_draining || _saving != null) {
      _save();
      if (title.isEmpty) title = "Finishing cancelled reads…";
      notifyListeners();
    } else {
      unawaited(_drain());
    }
    return true;
  }

  Future<void> _drain({bool retry = false}) async {
    _retryTimer?.cancel();
    _draining = true;
    if (!retry && _incomplete.isEmpty) _clearResults();
    if (_journal != null) {
      _timer = Timer.periodic(const Duration(seconds: 5), (_) => _save());
    }
    while (_pending.isNotEmpty && !_disposed) {
      final request = _pending.removeAt(0);
      _active = request;
      _save();
      try {
        await _scan(request);
      } catch (_) {
        if (_active == request) {
          _other.add('${request.label} · Could not finish scan');
        }
      } finally {
        await _saving;
        _active = null;
      }
    }
    _timer?.cancel();
    _draining = false;
    _scheduleRetries();
    _save();
    if (_disposed || title.isEmpty) return;
    if (paused) {
      _showPaused();
      return;
    }
    title = issues.isNotEmpty
        ? 'Scan incomplete'
        : _cancelled > 0
        ? (completed == 0 ? 'Scan cancelled' : 'Queue finished')
        : completed == 0
        ? 'No matching drives'
        : 'Scan complete';
    detail = [
      '$completed completed',
      if (_folders > 0 || _files > 0 || _cachedTotals == 0)
        _counts(_files, _folders),
      if (_cancelled > 0) '$_cancelled cancelled',
      if (_kept > 0) '$_kept folder listings kept',
      if (_summary().isNotEmpty) _summary(),
    ].join(' · ');
    notifyListeners();
  }

  Future<void> _scan(ScanRequest request) async {
    final ScanRequest(:spaces, :allowed, :roots, :read, :publish) = request;
    title = 'Preparing ${request.label}…';
    detail = '';
    notifyListeners();
    await settings.ready;
    if (_active != request) return;
    final limit = settings[ScanSetting.concurrency];
    final concurrency = request._retry ? (limit + 1) ~/ 2 : limit;
    final pageSize = settings[ScanSetting.pageSize];
    final throttle = Stopwatch()..start();
    for (final (index, space) in spaces.entries.indexed) {
      final scope = space.key;
      bool current() => _active == request && allowed(scope);
      if (_active != request) return;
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
      } catch (error) {
        if (_active != request) return;
        _other.add('${space.value} · Cannot list drives · ${scanError(error)}');
        continue;
      }
      for (final (i, drive) in drives.entries.indexed) {
        if (_active != request) return;
        if (!current()) {
          _other.add('${space.value} · Access changed');
          break;
        }
        final name = '${space.value} · ${drive.value}';
        final key = (scope, drive.key);
        if (request._done.contains(key)) continue;
        final old = _incomplete[key];
        if (request._retry && old == null) continue;
        final cutoff = DateTime.now().subtract(
          Duration(minutes: settings[ScanSetting.maxAge]),
        );
        if (request.mode == ScanMode.refresh &&
            !request._retry &&
            !request._progress.containsKey(key) &&
            request.recent?.call(scope, drive.key, cutoff) != null) {
          completed++;
          _cachedTotals++;
          request._done.add(key);
          _save();
          continue;
        }
        if (request.useJobs &&
            request.jobScan != null &&
            !request._progress.containsKey(key)) {
          try {
            final result = await request.jobScan!(
              scope,
              drive,
              request._startedJobs.contains(key)
                  ? ScanMode.refresh
                  : request.mode,
              current,
              () {
                request._startedJobs.add(key);
                _save();
              },
            );
            if (!current()) return;
            if (result != null) {
              if (result) {
                completed++;
              } else {
                _other.add('$name · Job scan skipped or interrupted');
              }
              request._done.add(key);
              _save();
              continue;
            }
          } catch (_) {
            if (!current()) return;
            _other.add(
              '$name · Unable to check job access. Retry on this device.',
            );
            continue;
          }
        }
        final run = ScanRun(
          request.mode,
          cutoff: cutoff,
          fresh: (path) => request.recent?.call(scope, path, cutoff),
          inspect: request.inspect == null
              ? null
              : (path) => request.inspect!(scope, path),
          lookup: (path, mark) =>
              request.lookup?.call(scope, path, mark, cutoff),
        );
        title = request._retry
            ? 'Retrying $name'
            : 'Scanning $label · ${drive.value}';
        final position = drives.length == 1
            ? ''
            : 'Drive ${i + 1}/${drives.length} · ';
        void progress(int f, int d) {
          if (_active != request) return;
          detail =
              '$position${_counts(_files - (old?.partial.files ?? 0) + f, _folders - (old?.partial.folders ?? 0) + d)}';
          if (_summary(run).isNotEmpty) detail += ' · ${_summary(run)}';
          if (throttle.elapsedMilliseconds >= 200) {
            throttle.reset();
            notifyListeners();
          }
        }

        progress(0, 0);
        notifyListeners();
        try {
          StorageScan? partial;
          ScanRecovery? recovery;
          final last =
              request._progress[key] ?? (request._retry ? old?.recovery : null);
          if (last != null) request._prior[key] = last;
          final live = ScanRecovery();
          request._progress[key] = live;
          void saveProgress() {
            if (_active == request && live.folderCount == 1) _save();
          }

          final skipped = <String>[];
          final reasons = <String, String>{};
          final plan = request._plans.putIfAbsent(
            key,
            () => request._retry && old != null ? old.plan : _RetryPlan(),
          );
          final pages = ScanPages(pageSize, plan.sizes);
          final provider =
              request.providerFor?.call(scope, drive.key) ??
              (scope, drive.key.split('/')[1]);
          final health = _health.putIfAbsent(provider, ScanHealth.new);
          if (request._automatic) health.recoverSlowly();

          final totals = await scanStorage(
            drive.key,
            full: true,
            run: run,
            current: current,
            concurrency: concurrency,
            health: health,
            pages: pages,
            now: _now,
            pause: _delay,
            excluded: request._automatic ? plan.excluded : const {},
            onFolderFailure: (dir, reason) => reasons[dir] = reason,
            read: (dir, next) => read(scope, dir, next, pages.size(dir)),
            progress: progress,
            resume: last,
            checkpoint: live,
            onFirstListing: saveProgress,
            onRecovery: (value) => recovery = value,
            onRetry: (message) {
              if (!current()) return;
              detail = message;
              notifyListeners();
            },
            onIssue: (path, reason) => skipped.add('$name · $reason\n$path'),
            onPartial: (total) => partial = total,
          );
          if (_active != request) return;
          if (totals == null || !current()) {
            _other.add('$name · Incomplete listing');
            continue;
          }
          final total = totals[drive.key] ?? partial!;

          // Untouched siblings keep their original measurement timestamps.
          if (request._retry && old != null) {
            totals.removeWhere(
              (path, _) => old.recovery.wasComplete(path, cutoff),
            );
          }
          // Publish synchronously before waiting for persistence. Cancellation
          // while saving keeps this completed drive and skips the next one.
          final saved = publish(
            scope,
            drive.key,
            totals,
            partial,
            DateTime.now(),
            run,
          );
          if (old != null) {
            _incomplete.remove(key);
            _files -= old.partial.files;
            _folders -= old.partial.folders;
          }
          if (partial == null) {
            completed++;
          } else {
            plan.finish(_now(), pages, reasons);
            _incomplete[key] = (
              plan: plan,
              request: ScanRequest._resume(request, scope, drive),
              partial: total,
              recovery: recovery!,
              issues: skipped,
            );
          }
          request._plans.remove(key);
          request._progress.remove(key);
          request._prior.remove(key);
          request._done.add(key);
          reusedBytes += run.reusedBytes;
          readBytes += run.readBytes;
          _reused += run.reused;
          _listed += run.listed;
          _files += total.files;
          _folders += total.folders;
          if (!await saved && _active == request) {
            _other.add('$name · Saved in memory only');
          }
          _save();
        } catch (error) {
          if (_active != request) return;
          _other.add('$name · ${scanError(error)}');
        }
      }
    }
  }
}
