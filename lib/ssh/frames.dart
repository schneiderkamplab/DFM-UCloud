import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Split the authenticated ciphertext only. The receiver opens it once, after
/// checking the entire envelope, independent of the order of camera detections.
class SshFrames {
  static const box = 'DFM-SSH-BOX-1:';
  static const prefix = 'DFM-SSH-F1:';
  static const _chunk = 512;
  static const _max = 11018; // 8 KiB plus public key, GCM overhead and framing
  static const _limit = (_max + _chunk - 1) ~/ _chunk;
  static final _pattern = RegExp(
    r'^DFM-SSH-F1:([a-f0-9]{32}):([1-9][0-9]?):([1-9][0-9]?):([A-Za-z0-9+=/:\-]{1,512})$',
  );
  static String _id(String value) =>
      sha256.convert(ascii.encode(value)).toString().substring(0, 32);
  static List<String> split(String value) {
    if (value.length > _max) throw const FormatException();
    if (value.length <= 800) return [value];
    if (!value.startsWith(box)) throw const FormatException();
    final count = (value.length + _chunk - 1) ~/ _chunk;
    final id = _id(value);
    return [
      for (var i = 0; i < count; i++)
        '$prefix$id:$count:${i + 1}:${value.substring(i * _chunk, i + 1 == count ? null : (i + 1) * _chunk)}',
    ];
  }

  String? _transfer;
  int total = 0;
  final _parts = <int, String>{};
  int get received => _parts.length;
  void reset() {
    _transfer = null;
    total = 0;
    _parts.clear();
  }

  String? add(String value) {
    if (value.length > 2000) throw const FormatException();
    if (value.startsWith(box) && received == 0) return value;
    final match = _pattern.firstMatch(value);
    if (match == null) throw const FormatException();
    final id = match[1]!,
        count = int.parse(match[2]!),
        number = int.parse(match[3]!),
        part = match[4]!;
    if (count < 2 ||
        count > _limit ||
        number > count ||
        (number < count && part.length != _chunk) ||
        (number == count && (number - 1) * _chunk + part.length > _max) ||
        (_transfer != null && (_transfer != id || total != count)) ||
        (_parts.containsKey(number) && _parts[number] != part)) {
      throw const FormatException();
    }
    _transfer = id;
    total = count;
    _parts[number] = part;
    if (received != count) return null;
    final result = List.generate(count, (i) => _parts[i + 1]!).join();
    reset();
    if (!result.startsWith(box) || _id(result) != id) {
      throw const FormatException();
    }
    return result;
  }
}
