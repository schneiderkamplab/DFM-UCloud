part of 'key_import.dart';

String _oid(ASN1Object value) => (value as ASN1ObjectIdentifier).identifier!;
List<ASN1Object> _seq(ASN1Object value) => (value as ASN1Sequence).elements;
Uint8List _octets(ASN1Object value) => (value as ASN1OctetString).octets;
ASN1Object _der(Uint8List data) {
  final reader = ASN1Parser(data);
  final value = reader.nextObject();
  if (reader.hasNext()) throw const FormatException();
  return value;
}

List<ASN1Object> _sequence(Uint8List data) => _seq(_der(data));

Uint8List _contents(String pem) {
  final lines = pem.split('\n');
  return base64Decode(lines.sublist(1, lines.length - 1).join());
}

String _pem(String type, List<int> bytes) {
  final data = base64Encode(bytes);
  final lines = [
    for (var i = 0; i < data.length; i += 64)
      data.substring(i, min(i + 64, data.length)),
  ];
  return '-----BEGIN $type-----\n${lines.join('\n')}\n-----END $type-----';
}

class _Reader {
  _Reader(this.bytes);
  final Uint8List bytes;
  int offset = 0;
  Uint8List take(int n) {
    final result = Uint8List.sublistView(bytes, offset, offset + n);
    offset += n;
    return result;
  }

  int number() => ByteData.sublistView(take(4)).getUint32(0);
  Uint8List field() => take(number());
  String label() => ascii.decode(field());
  void end() {
    if (offset != bytes.length) throw const FormatException();
  }
}

final _magic = ascii.encode('openssh-key-v1\x00');
Uint8List _word(int n) => (ByteData(4)..setUint32(0, n)).buffer.asUint8List();
List<int> _field(List<int> data) => [..._word(data.length), ...data];

/// Convert single-key OpenSSH files to the existing device encodings. Strip
/// comments and regenerate padding because the decrypted block size changes.
class _OpenKey {
  late final Uint8List public, body;
  _Protection? protection;

  _OpenKey(Uint8List raw) {
    final reader = _Reader(raw);
    if (ascii.decode(reader.take(_magic.length)) != 'openssh-key-v1\x00') {
      throw const FormatException();
    }
    final cipher = reader.label(),
        method = reader.label(),
        options = _Reader(reader.field());
    if (reader.number() != 1) throw const FormatException();
    public = reader.field();
    body = reader.field();
    if (cipher != 'none') {
      final match = RegExp(r'^aes(128|192|256)-(ctr|cbc)$').firstMatch(cipher);
      if (method != 'bcrypt' || match == null) throw Problem(_unsupported);
      final salt = options.field();
      protection = _Protection(
        'bcrypt',
        match[2]!,
        options.number(),
        int.parse(match[1]!) ~/ 8,
        salt,
        Uint8List(0),
        body,
      );
    } else if (method != 'none') {
      throw const FormatException();
    }
    reader.end();
    options.end();
  }

  String normalize(Uint8List bytes) {
    final r = _Reader(bytes);
    if (r.number() != r.number()) throw const FormatException();
    final name = r.label();
    final fields = switch (name) {
      'ssh-ed25519' => 2,
      'ssh-rsa' => 6,
      'ecdsa-sha2-nistp256' ||
      'ecdsa-sha2-nistp384' ||
      'ecdsa-sha2-nistp521' => 3,
      _ => throw Problem('Choose RSA-4096, Ed25519 or NIST ECDSA.'),
    };
    final values = [for (var i = 0; i < fields; i++) r.field()];
    r.field(); // comment
    final padding = r.take(bytes.length - r.offset);
    if (padding.length > 16) throw const FormatException();
    for (var i = 0; i < padding.length; i++) {
      if (padding[i] != i + 1) throw const FormatException();
    }
    if (fields == 3) {
      final curve = ascii.decode(values[0]);
      if (name != 'ecdsa-sha2-$curve') throw const FormatException();
      final (width, oid) = switch (curve) {
        'nistp256' => (32, '1.2.840.10045.3.1.7'),
        'nistp384' => (48, '1.3.132.0.34'),
        'nistp521' => (66, '1.3.132.0.35'),
        _ => throw const FormatException(),
      };
      final scalar = values[2];
      if (scalar.isEmpty ||
          scalar.length > width + 1 ||
          (scalar.length > width && scalar.first != 0)) {
        throw const FormatException();
      }
      final fixed = Uint8List(width)
        ..setRange(
          max(0, width - scalar.length),
          width,
          scalar,
          max(0, scalar.length - width),
        );
      final sec = ASN1Sequence()
        ..add(ASN1Integer.fromInt(1))
        ..add(ASN1OctetString(fixed))
        ..add(
          ASN1Sequence(tag: 0xa0)
            ..add(ASN1ObjectIdentifier.fromComponentString(oid)),
        )
        ..add(ASN1Sequence(tag: 0xa1)..add(ASN1BitString(values[1])));
      return _pem('EC PRIVATE KEY', sec.encodedBytes);
    }
    return _openPem(
      name,
      fields == 2 ? [values[0]] : [values[1], values[0]],
      values,
    );
  }
}

String _openPem(String type, List<List<int>> pub, List<List<int>> private) {
  final label = _field(ascii.encode(type));
  final check = _word(Random.secure().nextInt(1 << 32));
  final body = [
    ...check,
    ...check,
    ...label,
    for (final value in private) ..._field(value),
    ..._word(0),
  ];
  for (var i = 1; body.length % 8 != 0; i++) {
    body.add(i);
  }
  final none = _field(ascii.encode('none'));
  return _pem(_ssh, [
    ..._magic,
    ...none,
    ...none,
    ..._word(0),
    ..._word(1),
    ..._field([...label, for (final value in pub) ..._field(value)]),
    ..._field(body),
  ]);
}

Future<String> _fromDer(String type, Uint8List der) async {
  if (type == 'EC PRIVATE KEY') return _pem(type, der);
  if (type == 'PRIVATE KEY') {
    final info = _sequence(der);
    final algorithm = _seq(info[1]);
    final inner = _octets(info[2]);
    switch (_oid(algorithm[0])) {
      case '1.2.840.10045.2.1':
        return _pem(type, der);
      case '1.2.840.113549.1.1.1':
        return _fromDer('RSA PRIVATE KEY', inner);
      case '1.3.101.112':
        final seed = _octets(_der(inner));
        if (seed.length != 32) throw const FormatException();
        final pub = appleTransport
            ? base64Decode(
                (await keyOperation('importEd25519', {
                  'seed': base64Encode(seed),
                }))!,
              )
            : await portableEdPublic(seed);
        return _openPem(
          'ssh-ed25519',
          [pub],
          [
            pub,
            [...seed, ...pub],
          ],
        );
      default:
        throw const FormatException();
    }
  }
  if (type != 'RSA PRIVATE KEY') throw const FormatException();
  final rsa = _sequence(der);
  if (rsa.length != 9 || (rsa.first as ASN1Integer).intValue != 0) {
    throw const FormatException();
  }
  Uint8List part(int i) {
    final number = rsa[i] as ASN1Integer;
    if (number.valueAsBigInteger <= BigInt.zero ||
        number.valueBytes().length > 513) {
      throw const FormatException();
    }
    return number.valueBytes();
  }

  return _openPem(
    'ssh-rsa',
    [part(2), part(1)],
    [
      for (final i in [1, 2, 3, 8, 4, 5]) part(i),
    ],
  );
}
