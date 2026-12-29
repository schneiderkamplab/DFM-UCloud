import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:ucloud_app/main.dart';

import 'provider_media_fixture.dart';

void main() {
  for (final platform in TargetPlatform.values.where(
    (v) => v != TargetPlatform.fuchsia,
  )) {
    testWidgets(
      'Transcript preview and consent respect the provider and model $platform',
      (t) async {
        FlutterSecureStorage.setMockInitialValues({});
        final api = ProviderMediaFixture();
        final phone =
            platform == TargetPlatform.android ||
            platform == TargetPlatform.iOS;
        await t.binding.setSurfaceSize(
          phone ? const Size(375, 812) : const Size(1180, 800),
        );
        addTearDown(() => t.binding.setSurfaceSize(null));
        await t.pumpWidget(MaterialApp(home: Home(api, () {})));
        await t.pumpAndSettle();
        final dynamic state = t.state(find.byType(Home));
        state.goSpace('nlp', 'Test workspace', 4);
        await t.pumpAndSettle();
        Future<void> tap(String label) async {
          final target = find.text(label).first;
          await t.ensureVisible(target);
          await t.pumpAndSettle();
          await t.tap(target);
          await t.pumpAndSettle();
        }

        for (final label in [
          'AI',
          'Workspace chat',
          'Test conversation',
          'Open workspace chat',
        ]) {
          await tap(label);
        }
        api.speech();
        await t.pumpAndSettle();
        await tap('Speech sample');
        expect(find.text('Add timestamps'), findsNothing);
        expect(api.downloads, isEmpty);
        await tap('View transcript');
        expect(find.textContaining('Synthetic speaker'), findsOneWidget);
        await tap('Close');
        await tap('Save transcript JSON');
        expect(find.textContaining('Transcript unavailable'), findsWidgets);
        await tap('Add speaker labels');
        api.speech(model: 'changed');
        await t.pumpAndSettle();
        await tap('Confirm');
        expect(api.events, ['openThread']);
        await tap('Speech sample');
        await tap('Add speaker labels');
        await t.tap(find.text('Confirm'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        expect(find.byType(LinearProgressIndicator), findsWidgets);
        expect(api.events, ['openThread', 'transcribeAttachment']);
        api.speech(source: 'different.invalid', format: 'speakers');
        await t.pumpAndSettle();
        await tap('Speech sample');
        expect(find.text('View transcript'), findsNothing);
        expect(find.text('Add speaker labels'), findsNothing);
        expect(api.downloads, [
          '/api/inference/speech',
          '/api/inference/speech.json',
        ]);
        api.photo();
        await t.pumpAndSettle();
        await tap('Sample photo');
        await tap('View images');
        Future<void> useImage() async {
          await t.tap(find.byTooltip('Use image'));
          await t.pumpAndSettle();
          await t.tap(find.text('Edit in a new prompt'));
          await t.pump();
          await t.pump(const Duration(milliseconds: 400));
          await t.pump(const Duration(milliseconds: 400));
        }

        await useImage();
        expect(find.textContaining('Upload to '), findsOneWidget);
        api.photo(missing: true);
        await t.pump();
        await t.tap(find.text('Confirm'));
        await t.pumpAndSettle();
        expect(api.downloads.where((e) => e.endsWith('.png')), hasLength(1));
        expect(api.events, ['openThread', 'transcribeAttachment']);
        await tap('Sample photo · missing');
        await tap('View images');
        expect(find.textContaining('Image unavailable'), findsOneWidget);
        await useImage();
        expect(find.textContaining('Upload to '), findsNothing);
        expect(api.downloads.where((e) => e.endsWith('.png')), hasLength(1));
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(platform),
    );
  }
}
