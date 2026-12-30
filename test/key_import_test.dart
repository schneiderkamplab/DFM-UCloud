import 'dart:convert';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ucloud_app/ssh/key_manager.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/ssh/identities.dart';
import 'package:ucloud_app/ssh/key_import.dart';
import 'package:ucloud_app/ssh/portable_keys.dart';
import 'package:ucloud_app/ssh/connection.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Pasted protected key prompts on import. Cancel leaves the ring empty.',
    (t) async {
      FlutterSecureStorage.setMockInitialValues({});
      final pair =
          SSHKeyPair.fromPem(await generatePortableKey()).single
              as OpenSSHEd25519KeyPair;
      final encrypted = pair.toPem(passphrase: 'fixture only', rounds: 2);
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async =>
            call.method == 'Clipboard.getData' ? {'text': encrypted} : null,
      );
      await t.pumpWidget(
        MaterialApp(
          home: KeyManager(Preview()..user = 'fixture', null, 'Fixture'),
        ),
      );
      await t.pumpAndSettle();
      final paste = find.text('Paste private key');
      await t.ensureVisible(paste);
      await t.pumpAndSettle();
      await t.tap(paste);
      await t.pumpAndSettle();
      expect(find.text('Unlock private key'), findsOneWidget);
      expect(t.widget<TextField>(find.byType(TextField)).obscureText, isTrue);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(await KeyRing('fixture').list(), isEmpty);
    },
  );
  test(
    'Encrypted OpenSSH is unlocked once and saved without passphrase',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final original = await generatePortableKey();
      final pair = SSHKeyPair.fromPem(original).single as OpenSSHEd25519KeyPair;
      const phrase = ' ø ';
      final encrypted = pair.toPem(passphrase: phrase, rounds: 2);
      expect(needsUnlock(encrypted), isTrue);
      var prompts = 0;
      final pem = await importIdentity(
        encrypted.replaceAll('\n', '\r\n'),
        () async {
          prompts++;
          return phrase;
        },
      );
      final key = await DeviceKey.inspect(original);
      final ring = KeyRing('test');
      await ring.put(key, pem!);
      for (var i = 0; i < 2; i++) {
        final stored = (await KeyRing('test').read(key))!;
        expect(needsUnlock(stored), isFalse);
        expect(ShellIdentity(stored, null).keys?.length, 1);
        expect((await DeviceKey.inspect(stored)).public == key.public, isTrue);
      }
      await importIdentity(original, () async {
        prompts++;
        return null;
      });
      expect(prompts, 1);
    },
  );
  test('Cancel, mismatch, excessive work and failed decryption leave storage alone', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final pair =
        SSHKeyPair.fromPem(await generatePortableKey()).single
            as OpenSSHEd25519KeyPair;
    final encrypted = pair.toPem(passphrase: 'synthetic', rounds: 2);
    expect(await importIdentity(encrypted, () async => null), isNull);
    await expectLater(
      importIdentity(encrypted, () async => 'invalid'),
      throwsA(isA<Problem>()),
    );
    final envelope = OpenSSHKeyPairs.decode(SSHPem.decode(encrypted).content);
    envelope.publicKeys.single.last ^= 1;
    await expectLater(
      importIdentity(envelope.toPem(), () async => 'synthetic'),
      throwsA(isA<Problem>()),
    );
    final huge = OpenSSHKeyPairs(
      cipherName: envelope.cipherName,
      kdfName: 'bcrypt',
      kdfOptions: OpenSSHBcryptKdfOptions(base64Decode('AQIDBA=='), 0x7fffffff),
      publicKeys: envelope.publicKeys,
      privateKeyBlob: envelope.privateKeyBlob,
    );
    var called = false;
    await expectLater(
      importIdentity(huge.toPem(), () async {
        called = true;
        return null;
      }),
      throwsA(isA<Problem>()),
    );
    expect(called, isFalse);
    expect(await KeyRing('test').list(), isEmpty);
  });
}
