import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'cloud.dart' show Json, rows;

/// The index is the commit point. New records have immutable references so a
/// failed index write never overwrites a previously committed conversation.
class TranscriptStore {
  TranscriptStore(this.storage, this.key);
  final FlutterSecureStorage storage;
  final String key;
  final _known = <String>{};
  String _path(String id) => '$key.thread.$id';
  Future<Json?> load() async {
    final raw = await storage.read(key: key);
    if (raw == null) return null;
    final index = jsonDecode(raw) as Json;
    if (index['format'] != 2) return index;
    final records = rows(index['chats']);
    for (final row in records) {
      final id = row['ref'] as String;
      if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(id)) {
        throw const FormatException();
      }
      final text = await storage.read(key: _path(id));
      if (text == null) throw const FormatException();
      _known.add(id);
      row['lines'] = jsonDecode(text);
    }
    return index;
  }

  Future<void> save(List<Json>? records, int? selected) async {
    final next = <String>{};
    final index = <Json>[];
    final created = <String>{};
    try {
      for (final record in records ?? const <Json>[]) {
        final encoded = record['encoded'] as String?;
        final id = record['ref'] as String;
        if (next.add(id) && !_known.contains(id)) {
          if (encoded == null) throw const FormatException();
          await storage.write(key: _path(id), value: encoded);
          created.add(id);
        }
        index.add({
          'name': ?record['name'],
          'updated': record['updated'],
          'ref': id,
        });
      }
      if (records == null) {
        await storage.delete(key: key);
      } else {
        await storage.write(
          key: key,
          value: jsonEncode({
            'format': 2,
            'chats': index,
            'selected': selected,
          }),
        );
      }
    } catch (_) {
      for (final id in created) {
        await storage.delete(key: _path(id));
      }
      rethrow;
    }
    _known.addAll(next);
    for (final id in _known.difference(next)) {
      await storage.delete(key: _path(id));
      _known.remove(id);
    }
  }

  static Json record(Json data) {
    final encoded = jsonEncode(data['lines']);
    return {
      'updated': data['updated'],
      'name': ?data['name'],
      'ref': sha256.convert(utf8.encode(encoded)).toString(),
      'encoded': encoded,
    };
  }
}
