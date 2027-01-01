import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });
  for (final target in [
    TargetPlatform.macOS,
    TargetPlatform.windows,
    TargetPlatform.linux,
    TargetPlatform.android,
    TargetPlatform.iOS,
  ]) {
    testWidgets(
      'Pinned Access and Settings preserve workspace and independent tabs',
      (t) async {
        final phone =
            target == TargetPlatform.android || target == TargetPlatform.iOS;
        await t.binding.setSurfaceSize(
          phone ? const Size(360, 720) : const Size(1080, 620),
        );
        addTearDown(() => t.binding.setSurfaceSize(null));
        final api = Preview();
        await t.pumpWidget(MaterialApp(home: Home(api, () {})));
        await t.pumpAndSettle();
        final dynamic state = t.state(find.byType(Home));
        state.goSpace('nlp', 'Lab', 5);
        await t.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        Future<void> sidebar(String label) async {
          if (phone) await tap(find.byTooltip('Navigation'));
          await tap(find.text(label).hitTestable().first);
        }

        Future<void> tab(String label) => tap(find.widgetWithText(Tab, label));
        await tap(find.text('Research data'));
        expect(find.text('All drives'), findsOneWidget);
        await sidebar('Access');
        expect(find.byType(BottomSheet), findsNothing);
        await tab('Connect devices');
        await tap(find.text(phone ? 'Receive' : 'Receive on this device'));
        await tab('SSH keys');
        await tap(find.text(phone ? 'This device' : 'On this device'));
        await tab('API tokens');
        expect(
          find.text(phone ? 'UCloud' : 'Issued by UCloud'),
          findsOneWidget,
        );
        await tab('Agent access');
        expect(
          find.text(
            phone ? 'In-app MCP · All chats' : 'Local MCP · This computer',
          ),
          findsOneWidget,
        );
        expect(state.agent, isNull);
        await tap(find.text('Duration'));
        expect(find.text('24 hours'), findsWidgets);
        await tap(find.text('Activity'));
        expect(find.text('Recent requests'), findsOneWidget);
        expect(find.text('Enable access'), findsNothing);
        await tap(find.text('Permissions'));
        expect(find.text('Workspaces'), findsOneWidget);
        await sidebar('Settings');
        expect(find.text('Signed in as'), findsOneWidget);
        await tab('Appearance');
        await tap(find.text('60 (default)'));
        await tap(find.text('120').last);
        await tap(find.text('Running job when available'));
        await tap(find.text('This device').last);
        await tap(find.text('4 (default)'));
        await tap(find.text('8').last);
        await tap(find.text('1000 (default)'));
        await tap(find.text('500').last);
        final stored = await SharedPreferences.getInstance();
        expect(stored.getInt('demo.scan.maxAge'), 120);
        expect(stored.getInt('demo.scan.preferDevice'), 1);
        expect(stored.getInt('demo.scan.concurrency'), 8);
        expect(stored.getInt('demo.scan.pageSize'), 500);
        await tap(find.text('Always dark'));
        expect(
          (await SharedPreferences.getInstance()).getString('appearance.mode'),
          'dark',
        );
        await tap(find.text('Automatic'));
        await tap(find.text('Violet'));
        await tap(find.text('1 234,56'));
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('appearance.accent'), 'Violet');
        expect(prefs.getString('appearance.decimal'), ',');
        await tap(find.text('Ocean'));
        await tap(find.text('1 234.56'));
        await sidebar('Access');
        expect(find.text('Workspaces'), findsOneWidget);
        await sidebar('Settings');
        await t.ensureVisible(find.text('Storage scans'));
        await t.pumpAndSettle();
        expect(find.text('8'), findsOneWidget);
        expect(find.text('500'), findsOneWidget);
        await t.ensureVisible(find.text('500'));
        await t.pumpAndSettle();
        expect(find.text('Automatic'), findsOneWidget);
        await tab('Notifications');
        await tap(find.text('Rules'));
        await tab('About');
        expect(find.text('Licenses'), findsOneWidget);
        await tap(find.byTooltip('Return to workspace'));
        expect(find.text('All drives'), findsOneWidget);
        expect(state.project, 'nlp');
        expect(state.agent, isNull);
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(target),
    );
  }
}
