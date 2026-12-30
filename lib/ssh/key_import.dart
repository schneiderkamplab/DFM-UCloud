import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:asn1lib/asn1lib.dart';
import 'package:crypto/crypto.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:pointycastle/export.dart' as pc;

import '../apple_transport.dart';
import '../cloud.dart';
import 'identities.dart';
import 'portable_keys.dart';

part 'key_encoding.dart';

const _ssh = 'OPENSSH PRIVATE KEY';
const _pkcs8 = 'ENCRYPTED PRIVATE KEY';
const protectedKeyTransfer =
    'For passphrase-protected OpenSSH keys, import on a Mac, Windows, Linux or Android device. Choose Send key there and Receive SSH key here, or restore an encrypted .ucssh backup.';
const _unsupported =
    'Unsupported key encryption. Use OpenSSH bcrypt with AES-CTR or AES-CBC, or PEM with AES-CBC or 3DES-CBC.';

bool needsUnlock(String text) {
  final pem = text.trim().replaceAll('\r\n', '\n');
  if (pem.startsWith('-----BEGIN $_ssh-----')) {
    return _OpenKey(_contents(pem)).protection != null;
  }
  return pem.startsWith('-----BEGIN $_pkcs8-----') ||
      pem.contains('Proc-Type:');
}

/// Never pass the original encrypted document or passphrase to secure storage.
/// Parse the public envelope and bound work factors before asking for a secret.
Future<String?> importIdentity(
  String input,
  Future<String?> Function() ask,
) async {
  var protected = false;
  try {
    final text = input.trim().replaceAll('\r\n', '\n');
    if (text.length > 24576) throw const FormatException();
    final lines = text.split('\n');
    final type = RegExp(
      r'^-----BEGIN ([A-Z0-9 ]+PRIVATE KEY|PRIVATE KEY)-----$',
    ).firstMatch(lines.first)?[1];
    if (type == null ||
        lines.last != '-----END $type-----' ||
        lines.length < 3) {
      throw const FormatException();
    }
    final legacy = lines[1].startsWith('Proc-Type:');
    final raw = base64Decode(
      lines.sublist(legacy ? 4 : 1, lines.length - 1).join(),
    );
    if (raw.isEmpty || raw.length > 16384) throw const FormatException();
    final ssh = type == _ssh ? _OpenKey(raw) : null;
    final envelope =
        ssh?.protection ??
        (type == _pkcs8
            ? _Protection.pkcs8(raw)
            : legacy
            ? _Protection.traditional(lines, raw)
            : null);
    String normalized;
    if (envelope != null) {
      if (ssh != null && Platform.isIOS) throw Problem(protectedKeyTransfer);
      protected = true;
      final pass = await ask();
      if (pass == null) return null;
      if (pass.isEmpty || utf8.encode(pass).length > 4096) {
        throw const FormatException();
      }
      if (ssh != null) {
        final unlocked = appleTransport
            ? await keyOperation('unlockOpenSSH', {
                'pem': text,
                'password': pass,
              })
            : await Isolate.run(() => _openPortable(text, pass));
        if (unlocked == null) throw const FormatException();
        final decoded = _OpenKey(_contents(unlocked.trim()));
        normalized = decoded.normalize(decoded.body);
      } else {
        final clear = await envelope.open(pass);
        try {
          normalized = await _fromDer(
            type == _pkcs8 ? 'PRIVATE KEY' : type,
            clear,
          );
        } finally {
          clear.fillRange(0, clear.length, 0);
        }
      }
    } else {
      normalized = ssh != null
          ? ssh.normalize(ssh.body)
          : await _fromDer(type, raw);
    }
    final key = await DeviceKey.inspect(normalized);
    if (ssh != null && key.public.split(' ').last != base64Encode(ssh.public)) {
      throw const FormatException();
    }
    return normalized;
  } on Problem {
    rethrow;
  } catch (_) {
    throw Problem(
      protected
          ? 'Could not unlock the private key. Check the passphrase and key file.'
          : 'Choose one OpenSSH or PEM private key (RSA-4096, Ed25519 or ECDSA).',
    );
  }
}

String _openPortable(String text, String password) {
  try {
    return SSHKeyPair.fromPem(text, password).single.toPem().trim();
  } catch (_) {
    throw const FormatException();
  }
}

class _Protection {
  final String kdf, cipher;
  final int rounds, size;
  final Uint8List salt, iv, input;
  _Protection(
    this.kdf,
    this.cipher,
    this.rounds,
    this.size,
    this.salt,
    this.iv,
    this.input,
  ) {
    if (salt.isEmpty ||
        salt.length > 128 ||
        rounds < 1 ||
        rounds > (kdf == 'bcrypt' ? 256 : 2000000) ||
        iv.length !=
            (kdf == 'bcrypt'
                ? 0
                : cipher == '3des'
                ? 8
                : 16) ||
        input.isEmpty ||
        input.length % (cipher == '3des' ? 8 : 16) != 0) {
      throw Problem(
        'Invalid encryption parameters or key exceeds the import work limit.',
      );
    }
  }

  factory _Protection.traditional(List<String> lines, Uint8List data) {
    final match = RegExp(
      r'^DEK-Info:\s*(AES-128-CBC|AES-192-CBC|AES-256-CBC|DES-EDE3-CBC),([a-fA-F0-9]+)$',
    ).firstMatch(lines[2]);
    if (match == null ||
        lines[3].isNotEmpty ||
        lines[1].replaceAll(' ', '') != 'Proc-Type:4,ENCRYPTED') {
      throw Problem(_unsupported);
    }
    final iv = Uint8List.fromList([
      for (var i = 0; i < match[2]!.length; i += 2)
        int.parse(match[2]!.substring(i, i + 2), radix: 16),
    ]);
    final triple = match[1] == 'DES-EDE3-CBC';
    return _Protection(
      'legacy',
      triple ? '3des' : 'cbc',
      1,
      triple ? 24 : int.parse(match[1]!.split('-')[1]) ~/ 8,
      iv.sublist(0, 8),
      iv,
      data,
    );
  }

  factory _Protection.pkcs8(Uint8List data) {
    final outer = _sequence(data);
    final algorithm = _seq(outer[0]);
    if (_oid(algorithm[0]) != '1.2.840.113549.1.5.13') {
      throw Problem(_unsupported);
    }
    final params = _seq(algorithm[1]);
    final kdf = _seq(params[0]), encryption = _seq(params[1]);
    if (_oid(kdf[0]) != '1.2.840.113549.1.5.12') throw Problem(_unsupported);
    final fields = _seq(kdf[1]);
    final size = switch (_oid(encryption[0])) {
      '2.16.840.1.101.3.4.1.2' => 16,
      '2.16.840.1.101.3.4.1.22' || '1.2.840.113549.3.7' => 24,
      '2.16.840.1.101.3.4.1.42' => 32,
      _ => throw Problem(_unsupported),
    };
    var index = 2;
    if (fields.length > 2 && fields[2] is ASN1Integer) {
      if ((fields[index++] as ASN1Integer).intValue != size) {
        throw const FormatException();
      }
    }
    final hash = index == fields.length
        ? 'sha1'
        : switch (_oid(_seq(fields[index++])[0])) {
            '1.2.840.113549.2.7' => 'sha1',
            '1.2.840.113549.2.8' => 'sha224',
            '1.2.840.113549.2.9' => 'sha256',
            '1.2.840.113549.2.10' => 'sha384',
            '1.2.840.113549.2.11' => 'sha512',
            _ => throw Problem(_unsupported),
          };
    if (index != fields.length || outer.length != 2) {
      throw const FormatException();
    }
    return _Protection(
      hash,
      _oid(encryption[0]) == '1.2.840.113549.3.7' ? '3des' : 'cbc',
      (fields[1] as ASN1Integer).intValue,
      size,
      _octets(fields[0]),
      _octets(encryption[1]),
      _octets(outer[1]),
    );
  }

  Future<Uint8List> open(String password) async {
    if (!appleTransport) return Isolate.run(() => _portable(password));
    final result = await keyOperation('decryptIdentity', {
      'password': password,
      'kdf': kdf,
      'cipher': cipher,
      'size': '$size',
      'rounds': '$rounds',
      'salt': base64Encode(salt),
      'iv': base64Encode(iv),
      'input': base64Encode(input),
    });
    if (result == null) throw const FormatException();
    return base64Decode(result);
  }

  Uint8List _portable(String password) {
    final bytes = utf8.encode(password);
    final key = Uint8List(size);
    try {
      if (kdf == 'legacy') {
        var block = <int>[];
        for (var i = 0; i < size; i += 16) {
          block = md5.convert([...block, ...bytes, ...salt]).bytes;
          key.setRange(i, min(i + 16, size), block);
        }
      } else {
        final digest = switch (kdf) {
          'sha1' => pc.SHA1Digest(),
          'sha224' => pc.SHA224Digest(),
          'sha256' => pc.SHA256Digest(),
          'sha384' => pc.SHA384Digest(),
          'sha512' => pc.SHA512Digest(),
          _ => throw const FormatException(),
        };
        final derive = pc.PBKDF2KeyDerivator(
          pc.HMac(digest, digest.digestSize > 32 ? 128 : 64),
        )..init(pc.Pbkdf2Parameters(salt, rounds, size));
        derive.deriveKey(bytes, 0, key, 0);
      }
      final decrypt =
          pc.PaddedBlockCipherImpl(
            pc.PKCS7Padding(),
            pc.CBCBlockCipher(
              cipher == '3des' ? pc.DESedeEngine() : pc.AESEngine(),
            ),
          )..init(
            false,
            pc.PaddedBlockCipherParameters(
              pc.ParametersWithIV(pc.KeyParameter(key), iv),
              null,
            ),
          );
      return decrypt.process(input);
    } finally {
      bytes.fillRange(0, bytes.length, 0);
      key.fillRange(0, key.length, 0);
    }
  }
}
