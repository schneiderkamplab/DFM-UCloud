import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The Linux and Windows storage plugins decode a shared preferences map.
/// Keep the Linux keys in individual Secret Service items and give each
/// Windows key its own DPAPI layer before it reaches that shared map.
class PrivateItems {
  PrivateItems(this._store);
  final FlutterSecureStorage _store;
  static const _channel = MethodChannel('ucloud/private-key');

  // Flutter host tests use an in-memory secure storage fixture.
  static final _native =
      kReleaseMode || !Platform.environment.containsKey('FLUTTER_TEST');
  bool get _linux => _native && Platform.isLinux;
  bool get _windows => _native && Platform.isWindows;

  Future<String?> read(String name) async {
    if (_linux) return _channel.invokeMethod<String>('read', {'key': name});
    final value = await _store.read(key: name);
    if (!_windows || value == null) return value;
    final bytes = (await _channel.invokeMethod<Uint8List>(
      'unprotect',
      base64Decode(value),
    ))!;
    // Flutter owns the read-only response. Decode it directly without making
    // another plaintext byte copy. The Windows handler clears its DPAPI buffer.
    return utf8.decode(bytes);
  }

  Future<void> write(String name, String pem) async {
    if (_linux) {
      await _channel.invokeMethod<void>('write', {'key': name, 'value': pem});
      return;
    }
    var value = pem;
    if (_windows) {
      final bytes = utf8.encode(pem);
      try {
        value = base64Encode(
          (await _channel.invokeMethod<Uint8List>('protect', bytes))!,
        );
      } finally {
        bytes.fillRange(0, bytes.length, 0);
      }
    }
    await _store.write(key: name, value: value);
  }

  Future<void> delete(String name) async {
    if (_linux) {
      await _channel.invokeMethod<void>('delete', {'key': name});
    } else {
      await _store.delete(key: name);
    }
    if (await read(name) != null) throw StateError('SSH key was not removed');
  }
}
