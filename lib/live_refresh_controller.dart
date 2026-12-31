import 'dart:async';

import 'cloud.dart' show Json;
import 'live_changes.dart';

/// Retains invalidations only. The view decides when it is safe to apply them.
class LiveRefreshController {
  LiveRefreshController({
    required this.enabled,
    required this.blocked,
    required this.apply,
  });
  final bool Function() enabled, blocked;
  final Future<void> Function(LiveChanges) apply;
  LiveChanges _changes = LiveChanges();
  Timer? _timer, _discovery;
  bool _disposed = false, _applying = false;
  bool get _active => !_disposed && enabled();

  void projects() {
    if (!_active) return;
    _changes.directory = true;
    _schedule();
  }

  void notification(Json event) {
    if (_active && _changes.notification(event)) _schedule();
  }

  void task(Json event, String user) {
    if (!_active ||
        taskReference(event, user)?['status']['state'] != 'SUCCESS') {
      return;
    }
    final meta = event['meta'];
    if (meta is! Json) return;
    final scope = meta['workspaceProject'];
    if (scope != null && scope is! String) return;
    if (meta['jobId'] case final String id) {
      _changes.jobIds.add(id);
    } else {
      _changes.transfers.add(scope as String?);
    }
    _schedule();
  }

  void deferDiscovery(void Function() allow) {
    if (!_active) return;
    _discovery ??= Timer(const Duration(seconds: 10), () {
      _discovery = null;
      if (!_active) return;
      allow();
      _changes.allJobs = true;
      _schedule();
    });
  }

  void _schedule() {
    _timer ??= Timer(const Duration(milliseconds: 650), _flush);
  }

  Future<void> _flush() async {
    _timer = null;
    if (!_active) {
      reset();
      return;
    }
    if (_applying || blocked()) {
      _timer = Timer(const Duration(seconds: 3), _flush);
      return;
    }
    final batch = _changes;
    _changes = LiveChanges();
    _applying = true;
    try {
      await apply(batch);
    } finally {
      _applying = false;
    }
  }

  void reset() {
    _timer?.cancel();
    _discovery?.cancel();
    _timer = null;
    _discovery = null;
    _changes = LiveChanges();
  }

  void dispose() {
    _disposed = true;
    reset();
  }
}

Json? taskReference(Json task, String user) {
  final id = task['taskId'], time = task['modifiedAt'], status = task['status'];
  if (id is! int ||
      time is! int ||
      task['createdBy'] != user ||
      status is! Json) {
    return null;
  }
  final state = status['state'];
  if (!const {
    'IN_QUEUE',
    'RUNNING',
    'SUSPENDED',
    'CANCELLED',
    'SUCCESS',
    'FAILURE',
  }.contains(state)) {
    return null;
  }
  return {
    'taskId': id,
    'modifiedAt': time,
    'status': {'state': state},
  };
}
