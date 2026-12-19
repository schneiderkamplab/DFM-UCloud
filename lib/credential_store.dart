import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const loginChannel = MethodChannel('ucloud/login');

/// Keep existing native Keychain entries accessible after upgrades.
enum CredentialStore {
  session('restore', 'remember', 'forget'),
  workspaces('loadPlatform', 'savePlatform', 'forgetPlatform');

  const CredentialStore(this._read, this._write, this._delete);
  final String _read, _write, _delete;
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accountName: 'dk.sdu.ucloudApp.session',
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
    aOptions: AndroidOptions(resetOnError: false),
  );

  bool get _native => Platform.isMacOS || Platform.isIOS && this == workspaces;
  String get _key => 'dk.sdu.ucloudApp.$name';

  Future<String?> read() => _native
      ? loginChannel.invokeMethod<String>(_read)
      : _storage.read(key: _key);

  Future<void> write(String value) => _native
      ? loginChannel.invokeMethod<void>(_write, value)
      : _storage.write(key: _key, value: value);

  Future<void> delete() => _native
      ? loginChannel.invokeMethod<void>(_delete)
      : _storage.delete(key: _key);
}
