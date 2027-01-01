import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart'
    show AesGcm, SecretBox, SecretKey;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'apple_transport.dart';
import 'cloud.dart' show Json;

/// An account's resumable folder paths are private. Only the encrypted
/// snapshot goes in application support. The device store holds a small key.
class ScanJournal {
  ScanJournal(String origin, String account, {this.directory})
    : _id = sha256
          .convert(utf8.encode(jsonEncode([origin, account])))
          .toString();

  final String _id;
  final Directory? directory;
  static const _vault = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
    aOptions: AndroidOptions(resetOnError: false),
  );
  String? _secret;
  static final _tails = <String, Future<void>>{};

  Future<File> _file() async {
    final dir = directory ?? await getApplicationSupportDirectory();
    return File('${dir.path}/drive-resume-v1/$_id.bin');
  }

  Future<String> _key(bool create) async {
    if (_secret != null) return _secret!;
    final name = 'scan-v1-$_id';
    var key = await _vault.read(key: name);
    if (key == null) {
      if (!create) throw const FormatException();
      final random = Random.secure();
      key = base64Encode(List.generate(32, (_) => random.nextInt(256)));
      await _vault.write(key: name, value: key);
    }
    return _secret = key;
  }

  Future<Json?> load() async {
    await _tails[_id];
    final file = await _file();
    if (!await file.exists()) return null;
    return unseal(await file.readAsBytes());
  }

  Future<List<int>> sealBytes(List<int> data) async =>
      _protect(data, await _key(true), false);

  Future<List<int>> openBytes(List<int> data) async =>
      _protect(data, await _key(false), true);

  Future<List<int>> seal(Json data) async =>
      _protect(await _encode(data), await _key(true), false);

  Future<Json> unseal(List<int> data) async {
    final raw = await _protect(data, await _key(false), true);
    return Isolate.run(() => jsonDecode(utf8.decode(gzip.decode(raw))) as Json);
  }

  Future<void> save(Json? snapshot) {
    final prior = _tails[_id];
    final task = () async {
      await prior;
      final file = await _file();
      if (snapshot == null) {
        if (await file.exists()) await file.delete();
        return;
      }
      final sealed = await seal(snapshot);
      await file.parent.create(recursive: true);
      final temp = File('${file.path}.tmp');
      try {
        await temp.writeAsBytes(sealed, flush: true);
        await temp.rename(file.path);
      } finally {
        if (await temp.exists()) await temp.delete();
      }
    }();
    final tail = task.catchError((Object _) {});
    _tails[_id] = tail;
    unawaited(
      tail.whenComplete(() {
        if (identical(_tails[_id], tail)) _tails.remove(_id);
      }),
    );
    return task;
  }
}

Future<List<int>> _encode(Json data) =>
    Isolate.run(() => gzip.encode(utf8.encode(jsonEncode(data))));

Future<List<int>> _protect(List<int> data, String key, bool open) async {
  if (appleTransport) {
    final call = AppleCall();
    try {
      final result = await call.send(open ? 'openScan' : 'sealScan', {
        'key': key,
        'data': base64Encode(data),
      });
      if (result is! String) throw const FormatException();
      return base64Decode(result);
    } finally {
      call.close(cancel: false);
    }
  }
  return Isolate.run(() async {
    final cipher = AesGcm.with256bits();
    final secret = SecretKey(base64Decode(key));
    if (open) {
      return cipher.decrypt(
        SecretBox.fromConcatenation(data, nonceLength: 12, macLength: 16),
        secretKey: secret,
      );
    }
    return (await cipher.encrypt(data, secretKey: secret)).concatenation();
  });
}
