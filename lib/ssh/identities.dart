import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../apple_transport.dart';
import '../cloud.dart';
import 'connection.dart';
import 'portable_keys.dart';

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
        'Choose an unencrypted OpenSSH RSA-4096, OpenSSH Ed25519 or ECDSA PEM private key.',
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

class KeyRing {
  final String slot;
  KeyRing(String account)
    : slot = 'ssh.device.${sha256.convert(utf8.encode(account))}';
  Future<Map<String, String>> _read() async => Map<String, String>.from(
    jsonDecode(await sshStore.read(key: slot) ?? '{}') as Map,
  );
  Future<List<DeviceKey>> list() async =>
      (await _read()).keys.map(DeviceKey._).toList();
  Future<String?> read(DeviceKey key) async => (await _read())[key.public];
  Future<void> put(DeviceKey key, String? pem) async {
    final entries = await _read();
    if (pem == null) {
      entries.remove(key.public);
    } else {
      if ((await DeviceKey.inspect(pem)).public != key.public) {
        throw const FormatException();
      }
      entries[key.public] = pem;
    }
    if (entries.isEmpty) {
      await sshStore.delete(key: slot);
    } else {
      await sshStore.write(key: slot, value: jsonEncode(entries));
    }
  }
}
