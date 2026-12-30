import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/ssh/identities.dart';
import 'package:ucloud_app/ssh/key_manager.dart';
import 'package:ucloud_app/ssh/portable_keys.dart';
import 'package:ucloud_app/ssh/transfer.dart';
import 'package:ucloud_app/ssh/frames.dart';

void main() {
  testWidgets(
    'camera-free sender and receiver enforce approval before copying or saving',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(980, 1180);
      addTearDown(t.view.reset);
      FlutterSecureStorage.setMockInitialValues({});
      var clipboard = '';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              clipboard = call.arguments['text'];
            }
            if (call.method == 'Clipboard.getData') return {'text': clipboard};
            return null;
          });
      final ring = KeyRing('fixture');
      final pem = await generatePortableKey();
      final key = await DeviceKey.inspect(pem);
      await ring.put(key, pem);
      final remote = await PortableReceiver.create();
      addTearDown(remote.close);
      clipboard = await remote.pairing();
      final api = Preview()..user = 'fixture';
      var requests = 0;
      await t.pumpWidget(
        MaterialApp(
          home: KeyManager(
            api,
            null,
            'Workspace',
            authenticate: (_) async => ++requests > 1,
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(String caption) async {
        final item = find.text(caption);
        await t.ensureVisible(item);
        await t.pumpAndSettle();
        await t.tap(item);
        await t.pumpAndSettle();
      }

      await tap('Send key');
      await tap('Paste pairing code');
      expect(find.text('Check the pairing ID'), findsOneWidget);
      await tap('Cancel');
      expect(clipboard.startsWith(pairingPrefix), isTrue);
      await tap('Send key');
      await tap('Paste pairing code');
      await tap('Send encrypted key');
      expect(requests, 1);
      expect(find.text('Copy encrypted transfer'), findsNothing);
      expect(clipboard.startsWith(pairingPrefix), isTrue);
      await tap('Send key');
      await tap('Paste pairing code');
      await tap('Send encrypted key');
      expect(requests, 2);
      await tap('Copy encrypted transfer');
      expect(
        clipboard.startsWith(SshFrames.box) && !clipboard.contains(pem),
        isTrue,
      );
      expect(await remote.open(clipboard) == pem, isTrue);
      await tap('Done');
      await tap('Receive SSH key');
      await tap('Copy pairing code');
      final incoming = await generatePortableKey();
      clipboard = await sealTransfer(incoming, clipboard);
      await tap('Receive encrypted key');
      await tap('Paste encrypted transfer');
      expect((await ring.list()).length, 1);
      await tap('Save key');
      expect((await ring.list()).length, 2);
      await t.pumpWidget(const SizedBox());
    },
  );
}
