import 'cloud.dart' show Json, Problem;

// Serialized across open composers for the same provider and account.
// Only references and timestamps belong here. No chat or file contents.
class UploadReceipts {
  final String key;
  final Future<Json?> Function() read;
  final Future<void> Function(Json?) write;
  final DateTime Function() now;
  UploadReceipts(this.key, this.read, this.write, {this.now = DateTime.now});

  static final _writes = <String, Future<void>>{};
  static final _active = <String, Set<String>>{};
  final _owned = <String>{};
  bool _closed = false;

  Future<Set<String>> _change({
    String? add,
    Set<String> remove = const {},
    bool sending = false,
    bool preflight = false,
  }) {
    final result = (_writes[key] ?? Future<void>.value()).then((_) async {
      final record = await read();
      final entries = Map<String, int>.from(record?['data']?['pending'] ?? {});
      final busy = _active[key] ?? <String>{};
      if (remove.any((id) => busy.contains(id) && !_owned.contains(id))) {
        throw StateError('Upload still active in another conversation');
      }
      if (sending &&
          (_closed ||
              !remove.every(
                (id) => entries.containsKey(id) && _owned.contains(id),
              ))) {
        throw StateError('Upload changed');
      }
      if (preflight) {
        if (entries.length >= 64) {
          throw Problem(
            'Review unfinished uploads before adding another file.',
          );
        }
        // Verify a write before creating a remote upload.
        await write({'pending': entries});
      }
      if (sending &&
          remove.any(
            (id) =>
                now().millisecondsSinceEpoch - entries[id]! >=
                const Duration(hours: 1).inMilliseconds,
          )) {
        throw Problem(
          'An attachment may have expired. Remove it and attach it again before sending.',
        );
      }
      if (add != null) {
        if (entries.containsKey(add) || busy.contains(add)) {
          throw StateError('Check unfinished uploads');
        }
        entries[add] = now().millisecondsSinceEpoch;
      }
      entries.removeWhere((key, _) => remove.contains(key));
      if (add != null || remove.isNotEmpty) {
        await write(entries.isEmpty ? null : {'pending': entries});
      }
      if (add != null && !_closed) {
        _owned.add(add);
        (_active[key] ??= <String>{}).add(add);
      }
      _owned.removeAll(remove);
      busy.removeAll(remove);
      if (busy.isEmpty && add == null) _active.remove(key);
      return entries.keys.where((id) => !busy.contains(id)).toSet();
    });
    final done = result.then<void>((_) {}, onError: (Object _) {});
    _writes[key] = done;
    done.then((_) {
      if (_writes[key] == done) _writes.remove(key);
    });
    return result;
  }

  Future<void> prepare() async {
    try {
      await _change(preflight: true);
    } on Problem {
      rethrow;
    } catch (_) {
      throw Problem(
        'Cannot save a cleanup reference. Check secure storage on this device. No upload started.',
      );
    }
  }

  Future<void> register(String id) async {
    await _change(add: id);
  }

  Future<void> release(Set<String> ids, {bool sending = false}) async {
    await _change(remove: ids, sending: sending);
  }

  Future<Set<String>> recover() => _change();
  void close() {
    _closed = true;
    final busy = _active[key];
    busy?.removeAll(_owned);
    if (busy?.isEmpty == true) _active.remove(key);
    _owned.clear();
  }
}
