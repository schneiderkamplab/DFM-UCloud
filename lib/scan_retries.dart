part of 'storage_rescans.dart';

typedef ScanTarget = (String?, String);

/// Only transient failures get automatic retries. Keep permanent failures
/// visible until the user explicitly retries them after resolving access.
class _RetryPlan {
  static const delays = [30, 120, 600];
  int round = 0;
  DateTime? due;
  final sizes = <String, int>{};
  final excluded = <String, String>{};
  bool transient = false;

  void finish(DateTime now, ScanPages pages, Map<String, String> failures) {
    transient = pages.transient.isNotEmpty;
    excluded
      ..clear()
      ..addEntries(
        failures.entries.where((e) => !pages.transient.contains(e.key)),
      );
    sizes.removeWhere((path, _) => !pages.transient.contains(path));
    due = transient && round < delays.length
        ? now.add(Duration(seconds: delays[round]))
        : null;
  }

  Json toJson() => {
    'round': round,
    'due': due?.millisecondsSinceEpoch,
    'sizes': sizes,
    'excluded': excluded,
    'transient': transient,
  };

  _RetryPlan();
  _RetryPlan.fromJson(Json data) {
    round = data['round'] as int;
    if (data['due'] case final int time) {
      due = DateTime.fromMillisecondsSinceEpoch(time);
    }
    sizes.addAll(Map<String, int>.from(data['sizes']));
    excluded.addAll(Map<String, String>.from(data['excluded']));
    transient = data['transient'] == true;
  }
}

extension ScanRetries on StorageRescans {
  DateTime? get nextRetry {
    DateTime? first;
    for (final item in _incomplete.values) {
      final due = item.plan.due;
      if (due != null && (first == null || due.isBefore(first))) first = due;
    }
    return first;
  }

  Map<ScanTarget, String> get fallbackTargets => {
    for (final e in _incomplete.entries)
      if (e.value.plan.transient && e.value.request.allowed(e.key.$1))
        e.key: e.value.request.label,
  };

  void _stopDelays() {
    for (final entry in _delays.entries) {
      entry.key.cancel();
      entry.value.complete();
    }
    _delays.clear();
  }

  Future<void> _delay(Duration time) {
    final done = Completer<void>();
    late final Timer timer;
    timer = Timer(time, () {
      _delays.remove(timer);
      done.complete();
    });
    _delays[timer] = done;
    return done.future;
  }

  void setRetryPaused(bool paused) {
    retriesPaused = paused;
    _scheduleRetries();
    _updated();
  }

  void _scheduleRetries() {
    _retryTimer?.cancel();
    final due = nextRetry;
    if (due == null ||
        _disposed ||
        paused ||
        running ||
        _draining ||
        retriesPaused ||
        _saving != null) {
      return;
    }
    _retryTimer = Timer(due.difference(_now()), () {
      if (_disposed || paused || running || retriesPaused || _draining) return;
      for (final entry in _incomplete.entries) {
        final item = entry.value, plan = item.plan;
        if (plan.due == null || plan.due!.isAfter(_now())) continue;
        plan.due = null;
        if (!item.request.allowed(entry.key.$1)) continue;
        plan.round++;
        item.request._automatic = true;
        _pending.add(item.request);
      }
      if (_pending.isNotEmpty) {
        unawaited(_drain(retry: true));
      } else {
        _scheduleRetries();
        _save();
      }
    });
  }

  void jobUnavailable([String? reason]) {
    if (_disposed || running || paused || _incomplete.isEmpty) return;
    detail = reason ?? 'The job or mount is no longer available. Device retry is still available.';
    _updated();
  }

  /// A confirmed job lookup replaces only the matching failed scope.
  void resolvedByJob(ScanTarget target) {
    final old = _incomplete.remove(target);
    if (old == null || _disposed) return;
    _files -= old.partial.files;
    _folders -= old.partial.folders;
    completed++;
    title = issues.isEmpty ? 'Scan complete' : 'Scan incomplete';
    detail = '$completed completed · Job index loaded';
    _scheduleRetries();
    _save();
    _updated();
  }
}
