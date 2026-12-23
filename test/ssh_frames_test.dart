import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:qr/qr.dart';
import 'package:ucloud_app/ssh/frames.dart';

String fixture(int n) =>
    SshFrames.box + base64.encode(List.generate(n, (i) => i % 256));

void main() {
  test('single frame and animated transfer boundaries', () {
    for (final n in [64, 350, 480, 590, 3450, 8252]) {
      final value = fixture(n);
      final frames = SshFrames.split(value);
      expect(frames.length, n < 590 ? 1 : greaterThan(1));
      final receiver = SshFrames();
      for (final frame in frames.reversed.skip(1)) {
        expect(receiver.add(frame), isNull);
        expect(receiver.add(frame), isNull);
      }
      expect(receiver.received, frames.length - 1);
      expect(receiver.add(frames.last), value);
      expect(receiver.received, 0);
      for (final frame in frames) {
        expect(
          QrImage(
            QrCode.fromData(
              data: frame,
              errorCorrectLevel: QrErrorCorrectLevel.M,
            ),
          ).moduleCount,
          lessThan(130),
        );
      }
    }
    expect(() => SshFrames.split(fixture(8254)), throwsFormatException);
  });
  test('reject mixed, malformed, conflicting and damaged frames', () {
    final frames = SshFrames.split(fixture(3450));
    final receiver = SshFrames();
    receiver.add(frames.first);
    for (final other in [
      'invalid',
      fixture(20),
      SshFrames.split(fixture(3500))[1],
      frames.first.replaceFirst(':1:', ':0:'),
      frames.first.replaceFirst(':1:', ':91:'),
      '${frames.first.substring(0, frames.first.length - 1)}!',
    ]) {
      expect(() => receiver.add(other), throwsFormatException);
    }
    expect(receiver.received, 1);
    for (final part in frames.skip(1).take(frames.length - 2)) {
      expect(receiver.add(part), isNull);
    }
    expect(
      () =>
          receiver.add('${frames.last.substring(0, frames.last.length - 1)}X'),
      throwsFormatException,
    );
    expect(receiver.received, 0);
  });
}
