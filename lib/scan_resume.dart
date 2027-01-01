part of 'storage_rescans.dart';

typedef ScanFactory = ScanRequest Function(
  Map<String?, String>, {
  Map<String, String>? target,
  bool members,
});

extension ScanResume on StorageRescans {
  void _showPaused() {
    title = 'Scan paused · ${_paused.first.label}';
    final count = _paused.length;
    final folders = _paused
        .expand((r) => r._progress.values)
        .fold<int>(0, (n, r) => n + r.folderCount);
    detail = transitioning
        ? 'Waiting for outstanding reads…'
        : '$count ${count == 1 ? "request" : "requests"} · $folders folders saved · $completed completed';
    _updated();
  }

  void resume() {
    if (transitioning || _restoring || !paused || _disposed || running) return;
    _pending.addAll(_paused);
    _paused.clear();
    unawaited(_drain(retry: true));
  }

  Future<void> restore(
    ScanJournal journal,
    Map<String?, String> spaces,
    ScanFactory factory,
  ) async {
    if (_disposed || _journal != null) return;
    _journal = journal;
    if (running || title.isNotEmpty) {
      _save();
      return;
    }
    _restoring = true;
    try {
      final data = await journal.load();
      if (_disposed || data == null) return;

      ScanRequest? decode(Json row) {
        final ids = (row['spaces'] as List).cast<String?>();
        final selected = {
          for (final id in ids)
            if (spaces.containsKey(id)) id: spaces[id]!,
        };
        if (selected.isEmpty) return null;
        final path = row['path'] as String?;
        final request = factory(
          selected,
          members: row['members'] as bool,
          target: path == null ? null : {path: row['label'] as String},
        );
        request.mode = row['mode'] == 'full' ? ScanMode.full : ScanMode.refresh;
        request.useJobs = row['jobs'] == true;
        for (final v in row['startedJobs'] as List? ?? const []) {
          request._startedJobs.add((v[0] as String?, v[1] as String));
        }
        request._retry = row['retry'] as bool;
        request._automatic = row['automatic'] == true;
        for (final v in row['plans'] as List? ?? const []) {
          request._plans[(v[0] as String?, v[1] as String)] =
              _RetryPlan.fromJson(v[2] as Json);
        }
        for (final v in row['done'] as List) {
          request._done.add((v[0] as String?, v[1] as String));
        }
        for (final v in row['progress'] as List) {
          if (selected.containsKey(v[0])) {
            request._progress[(v[0] as String?, v[1] as String)] =
                ScanRecovery.fromJson(v[2] as Json);
          }
        }
        return request;
      }

      final waiting = (data['requests'] as List)
          .cast<Json>()
          .map(decode)
          .whereType<ScanRequest>()
          .toList();
      final failed = <(String?, String), _Incomplete>{};
      for (final entry in data['failed'] as List) {
        final request = decode(entry['request'] as Json);
        if (request == null) continue;
        final v = entry['partial'] as List;
        failed[(request.spaces.keys.single, request.target!.key)] = (
          request: request,
          plan: entry["plan"] is Json
              ? _RetryPlan.fromJson(entry["plan"] as Json)
              : _RetryPlan(),
          recovery: ScanRecovery.fromJson(entry['recovery'] as Json),
          partial: (
            bytes: v[0] as int,
            files: v[1] as int,
            folders: v[2] as int,
            trashBytes: v[3] as int?,
          ),
          issues: List<String>.from(entry['issues'] as List),
        );
      }
      if (waiting.isEmpty && failed.isEmpty) return;
      reusedBytes = data['reusedBytes'] as int? ?? 0;
      readBytes = data['readBytes'] as int? ?? 0;
      _reused = data['reused'] as int? ?? 0;
      _listed = data['listed'] as int? ?? 0;
      _cachedTotals = data['cached'] as int? ?? 0;
      completed = data['completed'] as int;
      _files = data['files'] as int;
      _folders = data['folders'] as int;
      _incomplete.addAll(failed);
      retriesPaused = nextRetry != null;
      _paused.insertAll(0, waiting);
      if (!paused) {
        title = 'Scan incomplete';
        detail = '$completed completed · ${_counts(_files, _folders)}';
        _updated();
      }
    } catch (_) {
      if (!_disposed) {
        title = 'Could not restore scan progress';
        detail = 'A fresh scan is available from Drives.';
        _updated();
      }
    } finally {
      _restoring = false;
      if (!_disposed && paused) _showPaused();
    }
  }

  Json? _snapshot() {
    if (!running && !paused && _incomplete.isEmpty) return null;
    Json encode(ScanRequest r) => {
      'spaces': r.spaces.keys.toList(),
      'path': r.target?.key,
      'label': r.target?.value,
      'members': r.members,
      'mode': r.mode.name,
      'jobs': r.useJobs,
      'startedJobs': [
        for (final (id, path) in r._startedJobs) [id, path],
      ],
      'retry': r._retry,
      'automatic': r._automatic,
      'plans': [
        for (final e in r._plans.entries)
          [e.key.$1, e.key.$2, e.value.toJson()],
      ],
      'done': [
        for (final (id, path) in r._done) [id, path],
      ],
      'progress': [
        for (final e in r._progress.entries)
          [e.key.$1, e.key.$2, e.value.including(r._prior[e.key])],
      ],
    };
    return {
      'requests': [
        if (_active case final r?) encode(r),
        ..._pending.map(encode),
        ..._paused.map(encode),
      ],
      'completed': completed,
      'reusedBytes': reusedBytes,
      'readBytes': readBytes,
      'reused': _reused,
      'listed': _listed,
      'cached': _cachedTotals,
      'files': _files,
      'folders': _folders,
      'failed': [
        for (final v in _incomplete.values)
          {
            'request': encode(v.request),
            'plan': v.plan.toJson(),
            'recovery': v.recovery,
            'issues': v.issues,
            'partial': [
              v.partial.bytes,
              v.partial.files,
              v.partial.folders,
              v.partial.trashBytes,
            ],
          },
      ],
    };
  }

  Future<void> checkpoint() async {
    if (_saving != null) await _saving;
    final journal = _journal;
    if (_disposed || journal == null || _restoring) return;
    _dirty = true;
    if (_writing) return _flushed!.future;
    _writing = true;
    _flushed = Completer<void>();
    try {
      while (_dirty && !_disposed) {
        _dirty = false;
        final previous = saveFailed;
        try {
          await journal.save(_snapshot());
          saveFailed = false;
        } catch (_) {
          saveFailed = true;
        }
        if (!_disposed && previous != saveFailed) _updated();
      }
    } finally {
      _writing = false;
      _flushed!.complete();
    }
  }
}
