import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Bounded, device-local choices. Never store session URLs or credentials.
class JobChoices {
  final String key, job;
  JobChoices(String account, this.job, String kind)
    : key = 'jobs.$kind.${sha256.convert(utf8.encode(account))}';
  Map<String, dynamic> _read(SharedPreferences store) {
    try {
      final data = jsonDecode(store.getString(key) ?? '{}');
      if (data is Map<String, dynamic>) return data;
    } catch (_) {}
    return {};
  }

  String? load(SharedPreferences store) {
    final value = _read(store)[job];
    return value is String ? value : null;
  }

  Future<void> save(SharedPreferences store, String value) async {
    final data = _read(store)..remove(job);
    data[job] = value;
    while (data.length > 64) {
      data.remove(data.keys.first);
    }
    await store.setString(key, jsonEncode(data));
  }
}
