import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

const refreshIntervals = <int, String>{
  0: 'Manual only',
  30: '30 seconds',
  60: '1 minute',
  120: '2 minutes',
  300: '5 minutes',
  600: '10 minutes',
};

class RefreshPolicy {
  RefreshPolicy(
    this.refresh, {
    required bool demo,
    this.preferences = SharedPreferences.getInstance,
  }) : key = demo ? 'demo.refreshSeconds' : 'workspace.refreshSeconds';
  final Future<SharedPreferences> Function() preferences;
  final void Function() refresh;
  final String key;
  Timer? _timer;
  bool _disposed = false;
  int seconds = 120;
  bool saving = false;
  bool stale(DateTime timestamp) =>
      seconds > 0 && DateTime.now().difference(timestamp).inSeconds >= seconds;

  Future<void> restore(void Function() changed) async {
    int? stored;
    try {
      stored = (await preferences()).getInt(key);
    } catch (_) {
      // A broken preference must not block startup.
    }
    if (_disposed || saving) return;
    if (refreshIntervals.containsKey(stored)) seconds = stored!;
    _schedule();
    changed();
  }

  void _schedule() {
    _timer?.cancel();
    if (seconds > 0) {
      _timer = Timer.periodic(Duration(seconds: seconds), (_) => refresh());
    }
  }

  Future<bool> save(int value) async {
    if (_disposed || saving || !refreshIntervals.containsKey(value)) {
      return false;
    }
    saving = true;
    try {
      if (!await (await preferences()).setInt(key, value) || _disposed) {
        return false;
      }
      seconds = value;
      _schedule();
      return true;
    } catch (_) {
      return false;
    } finally {
      saving = false;
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }
}

/// Background updates leave self-loading editors and detail views alone.
enum Feed { activity, members, allocations }

Set<Feed> workspaceFeeds(int page, int section) => switch ((page, section)) {
  (0, _) => Feed.values.toSet(),
  (1, 0) => {Feed.activity},
  (2, _) => {Feed.members},
  (4, 0) => {Feed.allocations, Feed.members},
  _ => {},
};
