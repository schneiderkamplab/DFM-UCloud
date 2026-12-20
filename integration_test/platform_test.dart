import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/credential_store.dart';

import '../test/clone_test.dart' as clone;
import '../test/terminal_surface.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  clone.cloneSubmissionTests();
  terminalSurfaceTest();
  if (const bool.fromEnvironment('UCLOUD_DISPOSABLE_DEVICE')) {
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
    await t.pumpWidget(const UCloud());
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
    expect(find.text('Model training'), findsWidgets);
    await t.pumpWidget(const SizedBox());
  });
}
