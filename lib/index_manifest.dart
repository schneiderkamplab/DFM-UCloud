import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

import 'cloud.dart' show Json;
import 'storage_scan.dart';

const indexFormat = 'dfm-ucloud-folders-2';

/// Compare path components as SQLite BLOBs in depth-first order. The zero
/// separator sorts before every legal filename byte, including punctuation.
int _order(String x, String y) {
  final a = utf8.encode(x.replaceAll('/', '\x00')),
      b = utf8.encode(y.replaceAll('/', '\x00'));
  for (var i = 0; i < a.length && i < b.length; i++) {
    if (a[i] != b[i]) return a[i] - b[i];
  }
  return a.length - b.length;
}

bool _safe(String path) =>
    path.isEmpty || path.split('/').every(validStorageName);

class IndexManifest {
  IndexManifest(this.data) {
    if (data['format'] != indexFormat ||
        data['pageVersion'] != 1 ||
        data['pages'] is! List ||
        data['at'] is! int ||
        data['at'] <= 0 ||
        data['at'] > DateTime.now().millisecondsSinceEpoch + 120000) {
      throw const FormatException();
    }
    final known = <String>{};
    for (final item in data['pages']) {
      if (item is! List ||
          item.length != 5 ||
          item[0] is! String ||
          item[1] is! String ||
          item[2] is! String ||
          item[3] is! int ||
          item[4] is! int) {
        throw const FormatException();
      }
      final part = IndexPart(item[0], item[1], item[2], item[3], item[4]);
      if (!_safe(part.first) ||
          !_safe(part.last) ||
          _order(part.first, part.last) > 0 ||
          (parts.isEmpty
              ? part.first != ''
              : _order(parts.last.last, part.first) > 0) ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(part.digest) ||
          !known.add(part.digest) ||
          part.bytes < 1 ||
          part.bytes > 8388608 ||
          part.raw < 1 ||
          part.raw > 16777216) {
        throw const FormatException();
      }
      parts.add(part);
    }
    if (parts.isEmpty) throw const FormatException();
  }
  final Json data;
  final parts = <IndexPart>[];
  int get at => data['at'];
  int get bytes => parts.fold(0, (n, p) => n + p.bytes);
  Iterable<IndexPart> covering(String path) => parts.where(
    (p) => _order(p.first, path) <= 0 && _order(path, p.last) <= 0,
  );
}

class IndexPart {
  IndexPart(this.first, this.last, this.digest, this.bytes, this.raw);
  final String first, last, digest;
  final int bytes, raw;
  String get filename => 'tree-$digest.gz';
  Future<List<List>> read(List<int> data, String? match) =>
      Isolate.run(() => _parse(data, match));
  Iterable<List<int>> _chunks(List<int> data) sync* {
    for (var offset = 0; offset < data.length; offset += 8192) {
      yield data.sublist(offset, (offset + 8192).clamp(0, data.length));
    }
  }

  Future<List<List>> _parse(List<int> data, String? match) async {
    if (data.length != bytes || sha256.convert(data).toString() != digest) {
      throw const FormatException();
    }
    var length = 0;
    final result = <List>[];
    String? prior;
    final stream = gzip.decoder
        .bind(Stream<List<int>>.fromIterable(_chunks(data)))
        .map((chunk) {
          length += chunk.length;
          if (length > raw) throw const FormatException();
          return chunk;
        })
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    await for (final line in stream) {
      final row = jsonDecode(line);
      if (row is! List ||
          row.length != 5 ||
          row[0] is! String ||
          row[4] is! List) {
        throw const FormatException();
      }
      final path = row[0] as String;
      if (!_safe(path) ||
          (prior == null ? path != first : _order(prior, path) > 0)) {
        throw const FormatException();
      }
      for (final n in row.skip(1).take(3)) {
        if (n is! int || n < 0) throw const FormatException();
      }
      if (row[3] < 1 || row[4].length > 1024) throw const FormatException();
      for (final item in row[4]) {
        if (item is! List ||
            item.length != 4 ||
            item[0] is! String ||
            !validStorageName(item[0]) ||
            item.skip(1).any((n) => n is! int || n < 0) ||
            item[3] < 1) {
          throw const FormatException();
        }
      }
      prior = path;
      if (match == path) result.add(row);
    }
    if (length != raw || prior != last) throw const FormatException();
    return result;
  }
}
