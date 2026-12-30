import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:ucloud_app/ssh/key_import.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart' show Problem, Preview;
import 'package:ucloud_app/guides/catalog.dart';
import 'package:ucloud_app/guides/progress.dart';
import 'package:ucloud_app/ssh/identities.dart';
import 'package:ucloud_app/ssh/key_backup.dart';
import 'package:ucloud_app/ssh/portable_keys.dart';
import 'package:ucloud_app/ssh/transfer.dart';
import 'package:ucloud_app/credential_store.dart';

import '../test/chat_results_test.dart' as results;
import '../test/clone_test.dart' as clone;
import '../test/allocations_test.dart' show registerGuidedGrant;
import '../test/launch_editor_test.dart' show registerGuidedLaunch;
import '../test/file_review_test.dart' show registerGuidedTransfer;
import '../test/terminal_surface.dart';
import '../test/thresholds_test.dart' as thresholds;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  clone.cloneSubmissionTests();
  terminalSurfaceTest();
  thresholds.main();
  results.resultTests(native: true);
  if (const bool.fromEnvironment('UCLOUD_DISPOSABLE_DEVICE')) {
    registerGuidedTransfer(native: true);
    registerGuidedLaunch(native: true);
    registerGuidedGrant(native: true);
    testWidgets('Explore the offline spotlight and save a reminder', (t) async {
      final book = GuideBook('demo');
      await book.load();
      await book.reset();
      await t.pumpWidget(
        UCloud(home: Home(Preview(), () {}, automaticGuides: true)),
      );
      await t.pumpAndSettle();
      for (final label in ['Start tour', 'Next', 'Back']) {
        await t.tap(find.text(label).last);
        await t.pumpAndSettle();
        await t.pump(const Duration(milliseconds: 450));
        await t.pumpAndSettle();
      }
      expect(find.text('Example · Dashboard'), findsNothing);
      await t.tap(find.byTooltip('Tour options'));
      await t.pumpAndSettle();
      await t.tap(find.text('Remind me later'));
      await t.pumpAndSettle();
      expect(book.due(Guide.discover), isFalse);
      expect(book.state(Guide.discover), endsWith('/0'));
      await t.pumpWidget(const SizedBox());
      await book.reset();
    });
    test(
      'Transfer and save a disposable SSH identity on this platform',
      () async {
        final original = await generatePortableKey();
        final pair =
            SSHKeyPair.fromPem(original).single as OpenSSHEd25519KeyPair;
        const phrase = 'disposable fixture only';
        final encrypted = pair.toPem(passphrase: phrase, rounds: 2);
        if (Platform.isIOS) {
          var prompted = false;
          await expectLater(
            importIdentity(encrypted, () async {
              prompted = true;
              return phrase;
            }),
            throwsA(
              isA<Problem>().having(
                (e) => e.text,
                'guidance',
                protectedKeyTransfer,
              ),
            ),
          );
          expect(prompted, isFalse);
        }
        final pem = (await importIdentity(
          Platform.isIOS ? original : encrypted,
          () async => phrase,
        ))!;
        expect(needsUnlock(pem), isFalse);
        expect(
          (await DeviceKey.inspect(pem)).public ==
              (await DeviceKey.inspect(original)).public,
          isTrue,
        );
        final receiver = await TransferReceiver.create();
        final ringAccount =
            'transfer-fixture-${DateTime.now().microsecondsSinceEpoch}';
        final ring = KeyRing(ringAccount);
        final key = await DeviceKey.inspect(pem);
        try {
          final sealed = await sealTransfer(pem, await receiver.pairing());
          final opened = await receiver.open(sealed);
          expect(opened == pem, isTrue);
          final backup = await encryptKeyBackup(opened, phrase);
          expect(backup.contains(pem), isFalse);
          final restored = await decryptKeyBackup(backup, phrase);
          expect(restored == opened, isTrue);
          await ring.put(key, restored);
          expect(
            (await ring.list()).single.fingerprint == key.fingerprint,
            isTrue,
          );
          // Exercise a fresh platform read as well as the write verification.
          final reopened = KeyRing(ringAccount);
          expect(await reopened.read(key) == pem, isTrue);
          expect(await reopened.read(key) == pem, isTrue);
        } finally {
          receiver.close();
          await ring.put(key, null);
        }
      },
    );
    testWidgets('Device storage isolates, replaces and removes fixtures', (
      t,
    ) async {
      await t.pumpWidget(const SizedBox());
      for (final store in CredentialStore.values) {
        if (await store.read() != null) fail('Requires a clean device');
      }
      try {
        await CredentialStore.session.write('fixture-one');
        await CredentialStore.workspaces.write('fixture-two');
        await CredentialStore.session.write('fixture-three');
        expect(await CredentialStore.session.read() == 'fixture-three', isTrue);
        await CredentialStore.session.delete();
        expect(await CredentialStore.session.read() == null, isTrue);
        expect(
          await CredentialStore.workspaces.read() == 'fixture-two',
          isTrue,
        );
      } finally {
        await CredentialStore.session.delete();
        await CredentialStore.workspaces.delete();
      }
      expect(await CredentialStore.workspaces.read() == null, isTrue);
    });
  }
  testWidgets('Token form, validation, cancellation and offline dashboard', (
    t,
  ) async {
    await t.pumpWidget(const UCloud(home: Entry()));
    await t.pumpAndSettle();
    Future<void> tap(String caption) async {
      final label = find.text(caption);
      await t.ensureVisible(label);
      await t.pumpAndSettle();
      await t.tap(label);
      await t.pumpAndSettle();
    }

    await tap('Connect with API tokens');
    final field = find.byType(TextField);
    expect(t.widget<TextField>(field).obscureText, isTrue);
    await t.enterText(field, 'malformed');
    await tap('Verify and add workspace');
    expect(t.widget<TextField>(field).controller!.text, isEmpty);
    expect(find.text('Enter a UCloud platform API token.'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await tap('Explore offline demo');
    // Native keyboard dismissal can finish after the final animation frame.
    // Wait for the dashboard and scroll lazy cards into the viewport.
    final training = find.text('Model training');
    for (var i = 0; i < 40 && training.evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    if (training.evaluate().isEmpty) {
      final dashboard = find.byType(CustomScrollView);
      if (dashboard.evaluate().isNotEmpty) {
        await t.scrollUntilVisible(
          training,
          240,
          scrollable: find
              .descendant(
                of: dashboard.first,
                matching: find.byType(Scrollable),
              )
              .first,
          maxScrolls: 12,
        );
      }
    }
    expect(training, findsWidgets);
    await t.pumpWidget(const SizedBox());
  });
}
