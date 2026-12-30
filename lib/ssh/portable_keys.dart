import 'dart:convert';
import 'dart:typed_data';

import 'package:asn1lib/asn1lib.dart';
import 'package:cryptography/cryptography.dart';
import 'package:dartssh2/dartssh2.dart';

/// CryptoKit exports the SEC1 key inside a PKCS#8 PrivateKeyInfo.
/// dartssh2 expects the inner SEC1 form and checks its public point.
String portablePem(String pem) {
  if (!pem.startsWith('-----BEGIN PRIVATE KEY-----')) return pem;
  final lines = pem.trim().split(RegExp(r'\r?\n'));
  if (lines.last != '-----END PRIVATE KEY-----') throw const FormatException();
  final seq =
      ASN1Parser(base64Decode(lines.sublist(1, lines.length - 1).join()))
              .nextObject()
          as ASN1Sequence;
  final algorithm = seq.elements[1] as ASN1Sequence;
  if ((algorithm.elements.first as ASN1ObjectIdentifier).identifier !=
      '1.2.840.10045.2.1') {
    throw const FormatException();
  }
  final inner = (seq.elements[2] as ASN1OctetString).octets;
  return '-----BEGIN EC PRIVATE KEY-----\n${base64Encode(inner)}\n-----END EC PRIVATE KEY-----';
}

Future<String> portablePublic(String pem) async {
  final pair = SSHKeyPair.fromPem(portablePem(pem)).single;
  if (pair is OpenSSHRsaKeyPair) {
    if (pair.n.bitLength != 4096 ||
        !pem.startsWith('-----BEGIN OPENSSH PRIVATE KEY-----')) {
      throw const FormatException();
    }
  } else if (pair is OpenSSHEd25519KeyPair) {
    if (pair.privateKey.length != 64) throw const FormatException();
    final key = await Ed25519().newKeyPairFromSeed(
      pair.privateKey.sublist(0, 32),
    );
    try {
      final pub = await key.extractPublicKey();
      if (pub != SimplePublicKey(pair.publicKey, type: KeyPairType.ed25519) ||
          pub !=
              SimplePublicKey(
                pair.privateKey.sublist(32),
                type: KeyPairType.ed25519,
              )) {
        throw const FormatException();
      }
    } finally {
      key.destroy();
    }
  } else if (pair is! OpenSSHEcdsaKeyPair ||
      pem.startsWith('-----BEGIN OPENSSH')) {
    throw const FormatException();
  }
  return '${pair.name} ${base64Encode(pair.toPublicKey().encode())}';
}

Future<String> generatePortableKey() async {
  final key = await Ed25519().newKeyPair();
  try {
    final pub = Uint8List.fromList((await key.extractPublicKey()).bytes);
    final bytes = Uint8List.fromList([
      ...await key.extractPrivateKeyBytes(),
      ...pub,
    ]);
    try {
      return OpenSSHEd25519KeyPair(pub, bytes, '').toPem().trim();
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  } finally {
    key.destroy();
  }
}

Future<List<int>> portableEdPublic(Uint8List seed) async {
  final key = await Ed25519().newKeyPairFromSeed(seed);
  try {
    return (await key.extractPublicKey()).bytes;
  } finally {
    key.destroy();
  }
}
