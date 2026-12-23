import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../apple_transport.dart';
import '../cloud.dart';
import 'frames.dart';
import 'identities.dart';

const _nativePair = 'DFM-SSH-PAIR-1:';
const pairingPrefix = 'DFM-SSH-PAIR-2:';
const pairingFamily = 'DFM-SSH-PAIR-';

List<int> pairingBytes(String code) {
  if (!code.startsWith(pairingPrefix)) {
    throw Problem(
      'Incompatible pairing code. Update both devices to 1.0.6 or later and pair again.',
    );
  }
  final raw = code.substring(pairingPrefix.length);
  if (raw.length != 44) throw const FormatException();
  final bytes = base64Decode(raw);
  if (bytes.length != 32 || base64Encode(bytes) != raw) {
    throw const FormatException();
  }
  return bytes;
}

// Matches KeyReceiver in AppleTransport. The visible version gates scanner
// capabilities. The authenticated envelope is unchanged across transports.
Future<SecretKey> _derive(
  SimpleKeyPair local,
  List<int> sender,
  List<int> receiver, {
  required bool sending,
}) async {
  final shared = await X25519().sharedSecretKey(
    keyPair: local,
    remotePublicKey: SimplePublicKey(
      sending ? receiver : sender,
      type: KeyPairType.x25519,
    ),
  );
  try {
    if ((await shared.extractBytes()).every((b) => b == 0)) {
      throw const FormatException();
    }
    return await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: shared,
      nonce: utf8.encode(SshFrames.box),
      info: [...sender, ...receiver],
    );
  } finally {
    shared.destroy();
  }
}

Future<String> sealTransfer(String pem, String code) async {
  final receiver = pairingBytes(code);
  if (utf8.encode(pem).length > 8192) throw const FormatException();
  if (appleTransport) {
    final value = await keyOperation('sealKey', {
      'pem': pem,
      'pair': _nativePair + base64Encode(receiver),
    });
    if (value == null) throw const FormatException();
    return value;
  }
  return sealPortable(pem, receiver);
}

Future<String> sealPortable(String pem, List<int> receiver) async {
  final local = await X25519().newKeyPair();
  try {
    final sender = (await local.extractPublicKey()).bytes;
    final key = await _derive(local, sender, receiver, sending: true);
    try {
      final box = await AesGcm.with256bits().encrypt(
        utf8.encode(pem),
        secretKey: key,
      );
      return SshFrames.box + base64Encode([...sender, ...box.concatenation()]);
    } finally {
      key.destroy();
    }
  } finally {
    local.destroy();
  }
}

abstract class TransferReceiver {
  static Future<TransferReceiver> create() async {
    if (appleTransport) return _NativeReceiver();
    return PortableReceiver.create();
  }

  Future<String> pairing();
  Future<String> open(String box);
  void close();
}

class _NativeReceiver implements TransferReceiver {
  final _call = AppleCall();
  @override
  Future<String> pairing() async {
    final pair = await _call.send('pairKey', {}) as String;
    if (!pair.startsWith(_nativePair)) throw const FormatException();
    return pairingPrefix + pair.substring(_nativePair.length);
  }

  @override
  Future<String> open(String box) async {
    final result = await _call.send('openKey', {'box': box});
    if (result is! String) throw const FormatException();
    return result;
  }

  @override
  void close() => _call.close();
}

class PortableReceiver implements TransferReceiver {
  final Stopwatch _age = Stopwatch()..start();
  SimpleKeyPair? _key;
  PortableReceiver._(this._key);
  static Future<PortableReceiver> create() async =>
      PortableReceiver._(await X25519().newKeyPair());
  @override
  Future<String> pairing() async =>
      pairingPrefix + base64Encode((await _key!.extractPublicKey()).bytes);
  @override
  Future<String> open(String box) async {
    final local = _key;
    if (local == null) throw const FormatException();
    _key = null;
    try {
      if (_age.elapsed.inSeconds >= 180 ||
          box.length > 11018 ||
          !box.startsWith(SshFrames.box)) {
        throw const FormatException();
      }
      final raw = box.substring(SshFrames.box.length);
      final bytes = base64Decode(raw);
      if (bytes.length <= 60 ||
          bytes.length > 8252 ||
          base64Encode(bytes) != raw) {
        throw const FormatException();
      }
      final key = await _derive(
        local,
        bytes.sublist(0, 32),
        (await local.extractPublicKey()).bytes,
        sending: false,
      );
      try {
        final sealed = SecretBox.fromConcatenation(
          bytes.sublist(32),
          nonceLength: 12,
          macLength: 16,
        );
        return utf8.decode(
          await AesGcm.with256bits().decrypt(sealed, secretKey: key),
        );
      } finally {
        key.destroy();
      }
    } finally {
      local.destroy();
    }
  }

  @override
  void close() {
    _key?.destroy();
    _key = null;
  }
}
