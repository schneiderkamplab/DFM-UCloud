import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'storage_scan.dart';

enum ScanSetting {
  maxAge('Maximum index age (minutes)', [
    1,
    5,
    10,
    15,
    30,
    60,
    90,
    120,
    240,
    480,
    720,
    1440,
    2880,
    10080,
  ], 60),
  preferDevice('Preferred scan location', [0, 1], 0),
  concurrency('Concurrent folder reads', [
    1,
    2,
    3,
    4,
    6,
    8,
    12,
    maxScanConcurrency,
  ], defaultScanConcurrency),
  pageSize('Entries per page', [50, 100, 250, 500, 1000], 1000),
  jobWorkers('Job-side indexing threads', [
    1,
    2,
    4,
    8,
    12,
    16,
    24,
    32,
    48,
    64,
    96,
    128,
    192,
    256,
  ], 16);

  const ScanSetting(this.label, this.options, this.standard);
  final String label;
  final List<int> options;
  final int standard;
}

/// Device preferences, isolated from preview sessions.
class ScanSettings extends ChangeNotifier {
  ScanSettings({required bool demo})
    : _prefix = demo ? 'demo.scan' : 'storage.scan' {
    ready = _restore();
  }
  final String _prefix;
  late final Future<void> ready;
  final _values = <ScanSetting, int>{};
  bool _closed = false;
  bool saving = false;
  int operator [](ScanSetting setting) => _values[setting] ?? setting.standard;
  String _key(ScanSetting setting) => '$_prefix.${setting.name}';

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_closed) return;
      for (final setting in ScanSetting.values) {
        final value = prefs.get(_key(setting));
        if (value is int && setting.options.contains(value)) {
          _values[setting] = value;
        }
      }
    } catch (_) {
      // Unavailable device preferences must not block scans.
    }
    if (!_closed) notifyListeners();
  }

  Future<bool> save(ScanSetting setting, int value) async {
    if (_closed || saving || !setting.options.contains(value)) return false;
    saving = true;
    notifyListeners();
    try {
      await ready;
      if (_closed) return false;
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setInt(_key(setting), value) || _closed) return false;
      _values[setting] = value;
      return true;
    } catch (_) {
      return false;
    } finally {
      saving = false;
      if (!_closed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
