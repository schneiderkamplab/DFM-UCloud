import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart' as pc;

import '../apple_transport.dart';
import '../cloud.dart';
import 'identities.dart';

const backupPrefix = 'DFM-SSH-BACKUP-1:';
const maxBackupBytes = 24576;

bool validPassphrase(String text) =>
    text.trim().runes.length >= 12 && utf8.encode(text).length <= 1024;

Future<String> encryptKeyBackup(String pem, String passphrase) async {
  if (!validPassphrase(passphrase) || utf8.encode(pem).length > 16384) {
    throw const FormatException();
  }
  return _process(pem, passphrase, false);
}

Future<String> decryptKeyBackup(String file, String passphrase) async {
  try {
    if (!file.startsWith(backupPrefix) ||
        file.length > maxBackupBytes ||
        !validPassphrase(passphrase)) {
      throw const FormatException();
    }
    return await _process(file, passphrase, true);
  } catch (_) {
    throw Problem(
      'Could not unlock this backup. Check the passphrase and file.',
    );
  }
}

Future<String> _process(String input, String passphrase, bool decrypt) async {
  if (appleTransport) {
    final result = await keyOperation(decrypt ? 'restoreKey' : 'backupKey', {
      'input': input,
      'passphrase': passphrase,
    });
    if (result == null) throw const FormatException();
    return result;
  }
  return Isolate.run(() => _portable(input, passphrase, decrypt));
}

// Same wire format as AppleTransport.KeyBackup. Authenticate the version,
// use a fresh salt and nonce per file and never accept file-selected KDF costs.
String _portable(String input, String passphrase, bool decrypt) {
  final random = Random.secure();
  final bytes = decrypt
      ? base64Decode(input.substring(backupPrefix.length))
      : Uint8List.fromList(List.generate(28, (_) => random.nextInt(256)));
  if (decrypt && bytes.length <= 44) throw const FormatException();
  final salt = bytes.sublist(0, 16);
  final password = utf8.encode(passphrase);
  final kdf = pc.PBKDF2KeyDerivator(pc.HMac(pc.SHA256Digest(), 64))
    ..init(pc.Pbkdf2Parameters(salt, 600000, 32));
  final derived = kdf.process(password);
  final nonce = bytes.sublist(16, 28);
  final cipher = pc.GCMBlockCipher(pc.AESEngine());
  try {
    cipher.init(
      !decrypt,
      pc.AEADParameters(
        pc.KeyParameter(derived),
        128,
        nonce,
        utf8.encode(backupPrefix),
      ),
    );
    final plain = decrypt
        ? cipher.process(bytes.sublist(28))
        : utf8.encode(input);
    try {
      if (decrypt) return utf8.decode(plain);
      return backupPrefix +
          base64Encode([...salt, ...nonce, ...cipher.process(plain)]);
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  } finally {
    password.fillRange(0, password.length, 0);
    derived.fillRange(0, derived.length, 0);
  }
}
