import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/ssh/identities.dart';
import 'package:ucloud_app/ssh/key_backup.dart';
import 'package:ucloud_app/ssh/key_manager.dart';
import 'package:ucloud_app/ssh/portable_keys.dart';

class _Storage extends Fake implements FlutterSecureStorage {
  final values = <String, String>{};
  final reads = <String>[];
  String? failWrite, failDelete;
  @override
  dynamic noSuchMethod(Invocation i) {
    final key = i.namedArguments[#key] as String;
    switch (i.memberName) {
      case #read:
        reads.add(key);
        return Future<String?>.value(values[key]);
      case #write:
        if (key.endsWith(failWrite ?? '!')) throw StateError('interrupted');
        values[key] = i.namedArguments[#value] as String;
        return Future<void>.value();
      case #containsKey:
        return Future<bool>.value(values.containsKey(key));
      case #delete:
        if (key == failDelete) throw StateError('interrupted');
        values.remove(key);
        return Future<void>.value();
      default:
        return super.noSuchMethod(i);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'address-only keys migrate independently and forget clears them',
    () async {
      final store = _Storage();
      final pem = await generatePortableKey();
      store.values['ssh.identity.fixture'] = pem;
      final host = HostIdentity('fixture', storage: store);
      store.failWrite = '.saved';
      await expectLater(host.exists(), throwsStateError);
      expect(store.values['ssh.identity.fixture'] == pem, isTrue);
      store.failWrite = null;
      expect(await host.exists(), isTrue);
      expect(store.values.containsKey('ssh.identity.fixture'), isFalse);
      store.reads.clear();
      expect(await host.exists(), isTrue);
      expect(store.reads, isEmpty);
      expect(await host.read() == pem, isTrue);
      expect(await HostIdentity('other', storage: store).exists(), isFalse);
      expect(await KeyRing('fixture', storage: store).list(), isEmpty);
      await host.forget();
      expect(store.values, isEmpty);
    },
  );
  test('migration survives interrupted publication and deletion. Listing reads only public data', () async {
    final store = _Storage();
    KeyRing reopen() => KeyRing('fixture', storage: store);
    final ring = reopen();
    final a = await generatePortableKey(), b = await generatePortableKey();
    final first = await DeviceKey.inspect(a),
        second = await DeviceKey.inspect(b);
    final legacy = jsonEncode({first.public: a, second.public: b});
    store.values[ring.slot] = legacy;
    store.failWrite = '.index';
    await expectLater(ring.list(), throwsStateError);
    expect(store.values[ring.slot] == legacy, isTrue);
    store.failWrite = null;
    store.failDelete = ring.slot;
    await expectLater(reopen().list(), throwsStateError);
    expect(store.values[ring.slot] == legacy, isTrue);
    store.failDelete = null;
    expect((await reopen().list()).length, 2);
    expect(store.values.containsKey(ring.slot), isFalse);
    expect(store.values.length, 3);
    store.reads.clear();
    expect((await reopen().list()).map((k) => k.public), [
      first.public,
      second.public,
    ]);
    expect(store.reads.every((name) => name.endsWith('.index')), isTrue);
    expect(await ring.read(first) == a, isTrue);
    expect(store.reads.where((name) => name.contains('.key.')).length, 1);
    expect(await ring.read(second) == b, isTrue);
    final item = store.reads.last;
    store.failDelete = item;
    await expectLater(ring.put(second, null), throwsStateError);
    store.failDelete = null;
    expect((await reopen().list()).single.public, first.public);
    expect(store.values.containsKey(item), isFalse);
    expect(await ring.read(second), isNull);
  });
  test('concurrent adds across screens preserve both keys', () async {
    final store = _Storage();
    final ring = KeyRing('fixture', storage: store);
    await Future.wait(
      List.generate(2, (_) async {
        final pem = await generatePortableKey();
        await KeyRing(
          'fixture',
          storage: store,
        ).put(await DeviceKey.inspect(pem), pem);
      }),
    );
    expect(await ring.list(), hasLength(2));
  });
  test(
    'Dart accepts independent Python backup also tested by CryptoKit',
    () async {
      expect(
        await decryptKeyBackup(
          'DFM-SSH-BACKUP-1:AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaG0Rt16PY8iqOZDfUyezz70w5DdTWQtrmARaB07QApLo=',
          'fixture-only 🦊',
        ),
        'synthetic input',
      );
    },
  );
  test(
    'encrypted exports vary and reject wrong passwords and tampering',
    () async {
      final pem = await generatePortableKey();
      const phrase = 'fixture-only 🦊';
      final file = await encryptKeyBackup(pem, phrase);
      expect(file.contains(pem), isFalse);
      expect(await encryptKeyBackup(pem, phrase) == file, isFalse);
      expect(await decryptKeyBackup(file, phrase) == pem, isTrue);
      await expectLater(
        decryptKeyBackup(file, 'another phrase'),
        throwsA(isA<Problem>()),
      );
      final bytes = base64Decode(file.substring(backupPrefix.length));
      bytes.last ^= 1;
      await expectLater(
        decryptKeyBackup(backupPrefix + base64Encode(bytes), phrase),
        throwsA(isA<Problem>()),
      );
      await expectLater(encryptKeyBackup(pem, 'short'), throwsFormatException);
    },
    // Several sequential password derivations under instrumented parallel runs.
    timeout: const Timeout(Duration(minutes: 2)),
  );
  for (final platform in TargetPlatform.values.where(
    (p) => p != TargetPlatform.fuchsia,
  )) {
    testWidgets(
      'export needs matching passphrases and a fresh verification, ordinary use needs neither',
      (t) async {
        if (platform == TargetPlatform.android ||
            platform == TargetPlatform.iOS) {
          await t.binding.setSurfaceSize(const Size(360, 720));
          addTearDown(() => t.binding.setSurfaceSize(null));
        }
        FlutterSecureStorage.setMockInitialValues({});
        final ring = KeyRing('fixture');
        final pem = await generatePortableKey();
        final key = await DeviceKey.inspect(pem);
        await ring.put(key, pem);
        var requests = 0;
        await t.pumpWidget(
          MaterialApp(
            home: KeyManager(
              Preview()..user = 'fixture',
              null,
              'Fixture',
              authenticate: (_) async {
                requests++;
                return false;
              },
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(await ring.read(key) == pem, isTrue);
        expect(requests, 0);
        final button = find.text('Export private key');
        await t.ensureVisible(button);
        await t.pumpAndSettle();
        await t.tap(button);
        await t.pumpAndSettle();
        final fields = find.byType(TextField);
        expect(fields, findsNWidgets(2));
        await t.enterText(fields.first, 'only a fixture');
        await t.enterText(fields.last, 'something different');
        await t.pumpAndSettle();
        expect(find.text('Passphrases do not match'), findsOneWidget);
        expect(
          t
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Verify and export'),
              )
              .onPressed,
          isNull,
        );
        await t.enterText(fields.last, 'only a fixture');
        await t.pumpAndSettle();
        await t.tap(find.text('Verify and export'));
        await t.pumpAndSettle();
        expect(requests, 1);
        expect(find.textContaining('backup saved'), findsNothing);
        expect(await ring.read(key) == pem, isTrue);
      },
      variant: TargetPlatformVariant.only(platform),
    );
  }
}
