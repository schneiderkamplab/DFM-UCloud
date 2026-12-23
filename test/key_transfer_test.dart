import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/ssh/frames.dart';
import 'package:ucloud_app/ssh/portable_keys.dart';
import 'package:ucloud_app/ssh/transfer.dart';
import 'package:ucloud_app/ssh/identities.dart';

void main() {
  test('portable single-use transfer, both QR and encrypted text', () async {
    for (final value in [await generatePortableKey(), 'x' * 8192]) {
      final receiver = await TransferReceiver.create();
      addTearDown(receiver.close);
      final code = await receiver.pairing();
      final box = await sealTransfer(value, code);
      expect(!box.contains(value), isTrue);
      final frames = SshFrames.split(box);
      final decoder = SshFrames();
      String? result;
      for (final frame in frames.reversed) {
        result = decoder.add(frame);
      }
      expect(result == box, isTrue);
      final opened = await receiver.open(result!);
      expect(opened == value, isTrue);
      if (value.length < 8192) {
        expect(
          (await DeviceKey.inspect(opened)).public ==
              await portablePublic(value),
          isTrue,
        );
      }
      await expectLater(receiver.open(box), throwsFormatException);
    }
  });
  test(
    'wrong recipient, damaged ciphertext and incompatible pairing fail closed',
    () async {
      final receiver = await TransferReceiver.create(),
          other = await TransferReceiver.create();
      addTearDown(receiver.close);
      addTearDown(other.close);
      final code = await receiver.pairing();
      await expectLater(
        sealTransfer('test', 'DFM-SSH-PAIR-1:fixture'),
        throwsA(isA<Problem>()),
      );
      await expectLater(
        sealTransfer('test', '${pairingPrefix}bad'),
        throwsFormatException,
      );
      await expectLater(
        sealTransfer('test', pairingPrefix + base64Encode(List.filled(32, 0))),
        throwsA(anything),
      );
      await expectLater(sealTransfer('x' * 8193, code), throwsFormatException);
      final box = await sealTransfer('test', code);
      await expectLater(other.open(box), throwsA(anything));
      final bytes = base64Decode(box.substring(SshFrames.box.length));
      bytes.last ^= 1;
      await expectLater(
        receiver.open(SshFrames.box + base64Encode(bytes)),
        throwsA(anything),
      );
      await expectLater(receiver.open(box), throwsFormatException);
    },
  );
}
