import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ucloud_app/main.dart';

import '../test/assistant_matrix_test.dart' as assistant;
import '../test/launch_editor_test.dart' show registerIpLaunch;
import '../test/provider_media_fixture.dart';
import '../test/provider_form_test.dart' show registerRestore;
import '../test/provider_upload_test.dart' show registerUploads;
import '../test/fixture_controls.dart';
import '../test/file_review_test.dart'
    show registerFolderTransfer, registerArchiveReview;
import '../test/task_review_test.dart' as tasks;
import '../test/provider_recovery_test.dart' show registerBackgroundReview;
import '../test/allocations_test.dart' show registerCommentReview;
import '../test/resource_quote_test.dart' as review;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  review.main();
  assistant.main();
  registerFolderTransfer(native: true);
  registerArchiveReview();
  tasks.main();
  registerCommentReview();
  registerBackgroundReview();
  registerIpLaunch();
  registerRestore();
  registerUploads(native: true);
  testWidgets(
    'Workspace model comparison and interrupted delivery on the host',
    (t) async {
      Future<void> transition() async {
        await t.pump();
        await t.pump(const Duration(milliseconds: 450));
      }

      final api = ProviderMediaFixture();
      debugPrint('Opening the fixture workspace');
      await t.pumpWidget(MaterialApp(home: Home(api, () {})));
      await transition();
      final dynamic home = t.state(find.byType(Home));
      home.goSpace('nlp', 'Test workspace', 4);
      await transition();
      Future<void> tap(String label) async {
        debugPrint('Fixture action · $label');
        final matches = find.text(label);
        await t.waitForControl(matches);
        final button = matches.first;
        await t.ensureVisible(button);
        await t.waitForControl(button.hitTestable());
        await t.tap(button);
        await transition();
      }

      await tap('AI');
      await tap('Fixture model');
      await tap('Compare models');
      expect(find.text('87%'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
      await t.pageBack();
      await transition();
      await tap('Workspace chat');
      await tap('Test conversation');
      await tap('Open workspace chat');
      expect(api.events, ['openThread']);
      await t.enterText(find.byType(TextField).last, 'Synthetic prompt');
      await t.tap(find.byTooltip('Send'));
      await t.pump();
      await api.channels.single.close().timeout(const Duration(seconds: 5));
      await transition();
      await tap('Disconnected · Reload without resending');
      await tap('Reconnect');
      await tap('Delivery unknown · Review previous prompt');
      await tap('Restore text');
      await t.waitForControl(find.text('Synthetic prompt').hitTestable());
      expect(find.text('Synthetic prompt'), findsOneWidget);
      expect(api.events, ['openThread', 'chatComposer', 'openThread']);
      api.speech();
      await transition();
      await tap('Speech sample');
      await tap('View transcript');
      await t.waitForControl(find.textContaining('Synthetic speaker'));
      await tap('Close');
      await tap('Add speaker labels');
      api.speech(model: 'updated');
      await transition();
      await tap('Confirm');
      expect(api.events, ['openThread', 'chatComposer', 'openThread']);
      expect(api.downloads, ['/api/inference/speech']);
      api.permission('test');
      await transition();
      await tap('Allow');
      await t.tapControl(find.byTooltip('Actions').last);
      await tap('Block internet access');
      await tap('Confirm');
      api.permission('test');
      await transition();
      expect(find.text('Allow'), findsNothing);
      await tap('Deny');
      expect(
        api.events.where((e) => e == 'internetPermissionResponse'),
        hasLength(3),
      );
      expect(find.text('Synthetic prompt'), findsOneWidget);
      expect(api.writes, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
    timeout: const Timeout(Duration(seconds: 150)),
  );
}
