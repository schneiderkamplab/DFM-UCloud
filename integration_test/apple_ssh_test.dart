import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ucloud_app/apple_transport.dart';

import 'package:ucloud_app/ssh/identities.dart';
import 'package:ucloud_app/ssh/frames.dart';
import 'package:ucloud_app/ssh/transfer.dart';
import 'package:ucloud_app/ssh/portable_keys.dart';

import '../tool/check_ssh.dart';

Future<String> transfer(String pem) async {
  final native = await TransferReceiver.create();
  final portable = await PortableReceiver.create();
  try {
    final fromApple = await sealTransfer(pem, await portable.pairing());
    final received = await portable.open(fromApple);
    expect(received == pem, isTrue);
    expect(
      await portablePublic(received) == (await DeviceKey.inspect(pem)).public,
      isTrue,
    );
    final toApple = await sealPortable(
      received,
      pairingBytes(await native.pairing()),
    );
    expect(await native.open(toApple) == pem, isTrue);
  } finally {
    native.close();
    portable.close();
  }
  final receiver = AppleCall();
  try {
    final pair = await receiver.send('pairKey', {});
    final box = await keyOperation('sealKey', {
      'pem': pem,
      'pair': pair as String,
    });
    expect(box != null && !box.contains(pem), isTrue);
    final frames = SshFrames.split(box!);
    if (pem.length > 2000) expect(frames.length, greaterThan(1));
    final collector = SshFrames();
    String? rebuilt;
    for (final frame in frames.reversed) {
      rebuilt = collector.add(frame);
    }
    expect(rebuilt == box, isTrue);
    final opened = await receiver.send('openKey', {'box': rebuilt});
    expect(opened == pem, isTrue);
    expect(await receiver.send('openKey', {'box': box}) == null, isTrue);
    final key = await DeviceKey.inspect(opened as String);
    if (Platform.isIOS &&
        const bool.fromEnvironment('UCLOUD_DISPOSABLE_DEVICE')) {
      final ring = KeyRing('fixture-${DateTime.now().microsecondsSinceEpoch}');
      try {
        await ring.put(key, pem);
        expect(await ring.read(key) == pem, isTrue);
      } finally {
        await ring.put(key, null);
      }
    }
    return opened;
  } finally {
    receiver.close();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  test('Device key generation and single-use encrypted pairing', () async {
    await transfer(await generatePortableKey());
    final pem = await keyOperation('generateKey');
    final key = await DeviceKey.inspect(await transfer(pem!));
    expect(key.public.startsWith('ecdsa-sha2-nistp256 '), isTrue);
  });
  test('Apple SSH rejects untrusted host, tests plain SSH, tmux and tmux -CC reattachment', () async {
    expect(appleTransport, isTrue);
    const port = int.fromEnvironment('FIXTURE_PORT');
    expect(port, greaterThan(0));
    final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
    try {
      final line = await utf8.decodeStream(socket);
      final fields = line.trim().split(' ');
      final imported = await transfer(
        utf8.decode(base64.decode(fields.last)).trim(),
      );
      expect(
        (await DeviceKey.inspect(imported)).public.startsWith(
          const bool.fromEnvironment('FIXTURE_RSA')
              ? 'ssh-rsa '
              : 'ssh-ed25519 ',
        ),
        isTrue,
      );
      fields.last = base64.encode(utf8.encode(imported));
      await checkSsh(fields);
    } finally {
      socket.destroy();
    }
  });
}
