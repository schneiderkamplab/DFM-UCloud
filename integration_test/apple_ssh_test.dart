import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ucloud_app/apple_transport.dart';

import 'package:ucloud_app/ssh/identities.dart';

import '../tool/check_ssh.dart';

Future<String> transfer(String pem) async {
  final receiver = AppleCall();
  try {
    final pair = await receiver.send('pairKey', {});
    final box = await keyOperation('sealKey', {
      'pem': pem,
      'pair': pair as String,
    });
    expect(box != null && !box.contains(pem), isTrue);
    final opened = await receiver.send('openKey', {'box': box});
    expect(opened == pem, isTrue);
    expect(await receiver.send('openKey', {'box': box}) == null, isTrue);
    return opened as String;
  } finally {
    receiver.close();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  test('Device key generation and single-use encrypted pairing', () async {
    final pem = await keyOperation('generateKey');
    final key = await DeviceKey.inspect(await transfer(pem!));
    expect(key.public.startsWith('ecdsa-sha2-nistp256 '), isTrue);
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
        (await DeviceKey.inspect(imported)).public.startsWith('ssh-ed25519 '),
        isTrue,
      );
      fields.last = base64.encode(utf8.encode(imported));
      await checkSsh(fields);
    } finally {
      socket.destroy();
    }
  });
}
