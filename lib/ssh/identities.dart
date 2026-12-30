import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:synchronized/synchronized.dart';

import '../apple_transport.dart';
import '../cloud.dart';
import 'connection.dart';
import 'portable_keys.dart';
import 'private_items.dart';

const sshStore = FlutterSecureStorage(
  mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  aOptions: AndroidOptions(resetOnError: false),
  iOptions: IOSOptions(
    accessibility: KeychainAccessibility.unlocked_this_device,
  ),
);

Future<String?> keyOperation(
  String method, [
  Map<String, String> args = const {},
]) async {
  final call = AppleCall();
  try {
    return await call.send(method, args) as String?;
  } finally {
    call.close(cancel: false);
  }
}

class DeviceKey {
  final String public;
  DeviceKey._(this.public);
  String get fingerprint =>
      hostFingerprint(base64Decode(public.split(' ').last));
  String get label =>
      '${public.split(' ').first} · ${fingerprint.substring(7, 19)}';
  static Future<DeviceKey> inspect(String pem) async {
    String? value;
    try {
      if (utf8.encode(pem).length <= 16384) {
        value = appleTransport
            ? await keyOperation('publicKey', {'pem': pem})
            : await portablePublic(pem);
      }
    } catch (_) {
      // Parser errors may contain private key material.
    }
    if (value == null ||
        !RegExp(
          r'^(ssh-rsa|ssh-ed25519|ecdsa-sha2-nistp(256|384|521)) [A-Za-z0-9+/]+=*$',
        ).hasMatch(value)) {
      throw Problem(
        'Choose an OpenSSH or PEM private key (RSA-4096, Ed25519 or NIST ECDSA).',
      );
    }
    return DeviceKey._(value);
  }

  Future<void> register(Cloud api, String account, String? project) async {
    if (api.closed || api.demo || api.user != account || account.isEmpty) {
      throw ExpiredSession();
    }
    final result = await api.bulk('ssh', project, {
      'title': 'DFM UCloud ${fingerprint.substring(7, 19)}',
      'key': public,
    });
    if (result['id'] is! String || result['id'].isEmpty) {
      throw const FormatException();
    }
  }
}

/// The index contains only public keys. Serialize across screens so two
/// instances can't publish competing indexes for the same account.
class KeyRing {
  static final _lock = Lock();
  final String slot;
  final FlutterSecureStorage _store;
  late final _items = PrivateItems(_store);
  KeyRing(String account, {FlutterSecureStorage storage = sshStore})
    : slot = 'ssh.device.${sha256.convert(utf8.encode(account))}',
      _store = storage;

  String get _index => '$slot.index';
  String _item(String public) =>
      '$slot.key.${sha256.convert(utf8.encode(public))}';

  Future<void> _publish(List<String> keys, {String? removing}) async {
    final value = jsonEncode({'keys': keys, 'removing': ?removing});
    await _store.write(key: _index, value: value);
    if (await _store.read(key: _index) != value) {
      throw Problem(
        'Could not verify the saved SSH key. Check secure storage.',
      );
    }
  }

  Future<List<String>> _load() async {
    // When interrupted, retry from the intact original even if a partially
    // written index exists. No mutations are accepted until cleanup succeeds.
    final legacy = await _store.containsKey(key: slot);
    final raw = legacy ? null : await _store.read(key: _index);
    if (raw != null) {
      final index = jsonDecode(raw) as Map;
      final keys = List<String>.from(index['keys'] as List);
      final removing = index['removing'] as String?;
      if (removing != null) {
        if (keys.contains(removing)) throw const FormatException();
        await _items.delete(_item(removing));
        await _publish(keys);
      }
      return keys;
    }

    if (!legacy) return [];
    final original = await _store.read(key: slot);
    if (original == null) throw const FormatException();
    final entries = Map<String, String>.from(jsonDecode(original) as Map);
    // Keep the entire old ring intact until every pair and the new index
    // have been verified. Replaying a partial copy is idempotent.
    for (final entry in entries.entries) {
      await _save(entry.key, entry.value);
    }
    final keys = entries.keys.toList();
    await _publish(keys);
    await _store.delete(key: slot);
    if (await _store.containsKey(key: slot)) {
      throw StateError('Migration incomplete');
    }
    return keys;
  }

  Future<void> _save(String public, String pem) async {
    if ((await DeviceKey.inspect(pem)).public != public) {
      throw const FormatException();
    }
    final name = _item(public);
    await _items.write(name, pem);
    if (await _items.read(name) != pem) {
      throw Problem(
        'Could not verify the saved SSH key. Check secure storage.',
      );
    }
  }

  Future<List<DeviceKey>> list() =>
      _lock.synchronized(() async => (await _load()).map(DeviceKey._).toList());

  Future<String?> read(DeviceKey key) => _lock.synchronized(() async {
    if (!(await _load()).contains(key.public)) return null;
    return _items.read(_item(key.public));
  });

  Future<void> put(DeviceKey key, String? pem) => _lock.synchronized(() async {
    final keys = await _load();
    if (pem == null) {
      if (!keys.remove(key.public)) return;
      await _publish(keys, removing: key.public);
      await _items.delete(_item(key.public));
      await _publish(keys);
    } else {
      await _save(key.public, pem);
      if (!keys.contains(key.public)) await _publish([...keys, key.public]);
    }
  });
}

/// A pasted key remembered for a particular address stays scoped to that
/// address. It must not be added to the account-wide key picker.
class HostIdentity {
  HostIdentity(String hostId, {FlutterSecureStorage storage = sshStore})
    : _legacy = 'ssh.identity.$hostId',
      _store = storage,
      _items = PrivateItems(storage);

  final String _legacy;
  final FlutterSecureStorage _store;
  final PrivateItems _items;
  String get _item => '$_legacy.private';
  String get _marker => '$_legacy.saved';

  Future<bool> exists() => KeyRing._lock.synchronized(() async {
    if (await _store.containsKey(key: _legacy)) {
      final original = await _store.read(key: _legacy);
      if (original == null) throw const FormatException();
      await _save(original);
      await _store.delete(key: _legacy);
    }
    return _store.containsKey(key: _marker);
  });

  Future<void> _save(String pem) async {
    await _items.write(_item, pem);
    if (await _items.read(_item) != pem) throw const FormatException();
    await _store.write(key: _marker, value: '1');
    if (await _store.read(key: _marker) != '1') throw const FormatException();
  }

  Future<void> save(String pem) => KeyRing._lock.synchronized(() => _save(pem));
  Future<String?> read() =>
      KeyRing._lock.synchronized(() => _items.read(_item));
  Future<void> forget() => KeyRing._lock.synchronized(() async {
    await _store.delete(key: _legacy);
    await _items.delete(_item);
    await _store.delete(key: _marker);
  });
}
