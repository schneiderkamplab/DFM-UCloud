import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/block/des_base.dart';

import 'apple_transport.dart';
import 'cloud.dart';
import 'interactive.dart';

Uri desktopAddress(Json response, String job, int rank) {
  final s = response['session'];
  if (s is! Json ||
      s['type'] != 'vnc' ||
      s['jobId'] != job ||
      s['rank'] != rank ||
      s['url'] is! String ||
      s['url'].isEmpty) {
    throw const FormatException();
  }
  final base = Uri.parse(response['providerDomain']);
  final endpoint = base.resolve(s['url']);
  if (!['https', 'wss'].contains(endpoint.scheme) ||
      endpoint.host.isEmpty ||
      endpoint.userInfo.isNotEmpty ||
      endpoint.hasFragment) {
    throw const FormatException();
  }
  return endpoint.replace(scheme: 'wss');
}

// RFB 3.8 section 7.2.2. Only use the password issued with this interactive session.
Future<Uint8List> _response(String password, Uint8List challenge) async {
  final key = Uint8List(8);
  for (var i = 0; i < 8 && i < password.length; i++) {
    final code = password.codeUnitAt(i);
    for (var bit = 0; bit < 8; bit++) {
      key[i] |= ((code >> bit) & 1) << (7 - bit);
    }
  }
  try {
    if (appleTransport) {
      final call = AppleCall();
      try {
        return base64Decode(
          await call.send('desktopResponse', {
            'key': base64Encode(key),
            'challenge': base64Encode(challenge),
          }),
        );
      } finally {
        call.close(cancel: false);
      }
    }
    final cipher = DesBase();
    final schedule = cipher.generateWorkingKey(true, key);
    final output = Uint8List(16);
    for (final offset in [0, 8]) {
      cipher.desFunc(schedule, challenge, offset, output, offset);
    }
    schedule.fillRange(0, schedule.length, 0);
    return output;
  } finally {
    key.fillRange(0, key.length, 0);
  }
}

class RemoteFrame {
  final InteractiveWire wire;
  late final _stream = StreamIterator(wire.events);
  RemoteFrame(this.wire);
  int width = 0, height = 0;
  Uint8List pixels = Uint8List(0);
  List<int> _chunk = const [];
  int _offset = 0;
  bool _closed = false;
  void close() {
    if (_closed) return;
    _closed = true;
    _stream.cancel();
    wire.close();
  }

  Future<Uint8List> read(int count) async {
    if (count < 0 || count > 33554432) throw const FormatException();
    final result = Uint8List(count);
    var done = 0;
    while (done < count) {
      if (_offset >= _chunk.length) {
        if (_closed || !await _stream.moveNext()) throw const FormatException();
        _chunk = _stream.current as List<int>;
        _offset = 0;
        continue;
      }
      final n = (_chunk.length - _offset).clamp(0, count - done);
      result.setRange(done, done + n, _chunk, _offset);
      done += n;
      _offset += n;
    }
    return result;
  }

  Future<int> _byte() async => (await read(1)).first;
  Future<int> _int() async => ByteData.sublistView(await read(4)).getUint32(0);
  Future<void> send(List<int> data) => wire.send(Uint8List.fromList(data));
  List<int> _short(int v) => [v >> 8, v & 255];
  Future<void> initialize(String? password) async {
    final banner = ascii.decode(await read(12));
    if (!['RFB 003.003\n', 'RFB 003.007\n', 'RFB 003.008\n'].contains(banner)) {
      throw const FormatException();
    }
    await send(ascii.encode(banner));
    final legacy = banner == 'RFB 003.003\n';
    final methods = legacy ? [await _int()] : await read(await _byte());
    final auth = methods.contains(2) && password != null && password.isNotEmpty
        ? 2
        : methods.contains(1)
        ? 1
        : 0;
    if (auth == 0) throw const FormatException();
    if (!legacy) await send([auth]);
    if (auth == 2) await send(await _response(password!, await read(16)));
    if ((auth == 2 || banner == 'RFB 003.008\n') && await _int() != 0) {
      throw const FormatException();
    }
    await send([1]);
    final header = ByteData.sublistView(await read(24));
    width = header.getUint16(0);
    height = header.getUint16(2);
    if (width * height == 0 ||
        width * height > 8388608 ||
        header.getUint32(20) > 1048576) {
      throw const FormatException();
    }
    await read(header.getUint32(20));
    pixels = Uint8List(width * height * 4);
    // Little-endian true color. Ask only for raw RGBA rectangles.
    await send([
      0,
      0,
      0,
      0,
      32,
      24,
      0,
      1,
      0,
      255,
      0,
      255,
      0,
      255,
      0,
      8,
      16,
      0,
      0,
      0,
    ]);
    await send([2, 0, 0, 1, 0, 0, 0, 0]);
  }

  Future<void> next({required bool initial}) async {
    await send([
      3,
      initial ? 0 : 1,
      0,
      0,
      0,
      0,
      ..._short(width),
      ..._short(height),
    ]);
    while (!_closed) {
      final type = await _byte();
      if (type == 2) continue;
      if (type == 3) {
        await read(3);
        final length = await _int();
        if (length > 1048576) throw const FormatException();
        await read(length);
        continue;
      }
      if (type != 0) throw const FormatException();
      final count = ByteData.sublistView(await read(3)).getUint16(1);
      for (var i = 0; i < count; i++) {
        final rect = ByteData.sublistView(await read(12));
        final x = rect.getUint16(0),
            y = rect.getUint16(2),
            w = rect.getUint16(4),
            h = rect.getUint16(6);
        if (rect.getInt32(8) != 0 ||
            x + w > width ||
            y + h > height ||
            w * h == 0) {
          throw const FormatException();
        }
        final bytes = await read(w * h * 4);
        for (int p = 3; p < bytes.length; p += 4) {
          bytes[p] = 255;
        }
        for (int row = 0; row < h; row++) {
          final start = ((row + y) * width + x) * 4;
          pixels.setRange(start, start + w * 4, bytes, row * w * 4);
        }
      }
      return;
    }
  }

  Future<void> pointer(int x, int y, int buttons) => send([
    5,
    buttons,
    ..._short(x.clamp(0, width - 1)),
    ..._short(y.clamp(0, height - 1)),
  ]);
  Future<void> key(int symbol, bool down) => send([
    4,
    down ? 1 : 0,
    0,
    0,
    symbol >> 24,
    symbol >> 16,
    symbol >> 8,
    symbol,
  ]);
}
