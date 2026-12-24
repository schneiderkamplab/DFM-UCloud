import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:ucloud_app/ssh/viewport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ucloud_app/apple_transport.dart';

import 'package:ucloud_app/ssh/identities.dart';
import 'package:ucloud_app/ssh/frames.dart';
import 'package:ucloud_app/ssh/transfer.dart';
import 'package:ucloud_app/ssh/portable_keys.dart';

import 'package:ucloud_app/ssh/connection.dart';
import 'package:ucloud_app/ssh/diagnostics.dart';
import 'package:ucloud_app/ssh_target.dart';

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
  test(
    'Apple SSH distinguishes refusal from disconnection before trust',
    () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final target = SshTarget.parse('ssh -p ${server.port} 127.0.0.1')!;
      server.listen((socket) => socket.destroy());
      Future<void> check(String prefix) async {
        String? failure;
        var prompted = false;
        final log = SshLog()..begin(useKey: false, retry: false);
        final connection = SshConnection(
          log: log,
          target: target,
          mode: ShellMode.plain,
          session: 'fixture',
          current: () => true,
          verify: (_) async {
            prompted = true;
            return false;
          },
          changed: () {},
          ended: (message, _) => failure = message,
          cols: 80,
          rows: 24,
        );
        try {
          await connection
              .connect('fixture', null, 'unused')
              .timeout(const Duration(seconds: 8));
          expect(prompted, isFalse);
          expect(log.text, isNot(contains('unused')));
          expect(log.text, isNot(contains('127.0.0.1')));
          expect(
            log.text.contains(SshEvent.tcp.label),
            prefix.startsWith('SSH handshake'),
          );
          expect(failure, startsWith(prefix));
        } finally {
          connection.close();
        }
      }

      try {
        await check('SSH handshake failed');
      } finally {
        await server.close();
      }
      await check('Could not reach');
    },
  );
  test('Device key generation and single-use encrypted pairing', () async {
    await transfer(await generatePortableKey());
    final pem = await keyOperation('generateKey');
    final key = await DeviceKey.inspect(await transfer(pem!));
    expect(key.public.startsWith('ecdsa-sha2-nistp256 '), isTrue);
  });
  Future<void> checkTerminal(WidgetTester? tester) async {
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
      await checkSsh(
        fields,
        prefix: tester == null
            ? null
            : (terminal) async {
                await tester.pumpWidget(
                  MaterialApp(
                    home: Scaffold(body: SafeArea(child: KeyBar(terminal))),
                  ),
                );
                await tester.tap(find.text('Ctrl+B'));
                await tester.pump();
              },
      );
    } finally {
      socket.destroy();
    }
  }

  const name =
      'Apple SSH host trust and Ctrl+B in manual, standard and control tmux';
  if (Platform.isIOS) {
    testWidgets(name, checkTerminal);
  } else {
    test(name, () => checkTerminal(null));
  }
}
