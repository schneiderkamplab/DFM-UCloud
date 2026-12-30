import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/guides/catalog.dart';
import 'package:ucloud_app/guides/progress.dart';
import 'package:ucloud_app/guides/wizard.dart';
import 'package:ucloud_app/ssh/key_manager.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(loginChannel, (_) async => null);
  });
  test('Match key material, ignore comments, distinguish missing sides', () {
    const local = ['ssh-rsa AAAA laptop'];
    expect(KeyReadiness.compare([], []), KeyReadiness.both);
    expect(KeyReadiness.compare([], local), KeyReadiness.local);
    expect(KeyReadiness.compare(local, []), KeyReadiness.remote);
    expect(
      KeyReadiness.compare(local, ['ssh-rsa BBBB']),
      KeyReadiness.mismatch,
    );
    expect(
      KeyReadiness.compare(local, ['ssh-rsa  AAAA desktop']),
      KeyReadiness.ready,
    );
  });
  test(
    'Independent reminders, completion, suppression and reset per account',
    () async {
      final a = GuideBook('a'), b = GuideBook('b');
      await a.load();
      await b.load();
      await a.later(Guide.discover, 3);
      await a.save(Guide.setup, 'dismissed');
      expect(a.step(Guide.discover), 3);
      expect(a.due(Guide.discover), isFalse);
      expect(
        a.due(Guide.discover, now: DateTime.now().add(const Duration(days: 8))),
        isTrue,
      );
      expect(b.due(Guide.setup), isTrue);
      expect(a.due(Guide.setup), isFalse);
      await b.save(Guide.setup, 'done');
      await a.reset();
      expect(b.due(Guide.setup), isFalse);
      expect(a.due(Guide.setup), isTrue);
      expect(paths.length, 12);
      expect(paths, contains(Guide.transfer));
      expect(tours.length, 9);
    },
  );
  test(
    'Setup only suggests unmet needs and respects independent opt-outs',
    () async {
      final book = GuideBook('fixture');
      await book.load();
      expect(
        book.setupTasks(
          reviewTokens: false,
          matchingKey: true,
          notifications: true,
          manual: false,
        ),
        isEmpty,
      );
      await book.save(Guide.ssh, 'dismissed');
      await book.save(Guide.notifications, 'skipped');
      expect(
        book.setupTasks(
          reviewTokens: true,
          matchingKey: false,
          notifications: false,
          manual: false,
        ),
        [Guide.login],
      );
      expect(
        book.setupTasks(
          reviewTokens: false,
          matchingKey: false,
          notifications: false,
          manual: true,
        ),
        [Guide.ssh, Guide.notifications],
      );
      await book.later(Guide.terminal, 2);
      expect(book.reminder, isNull);
      await book.save(Guide.terminal, '1/2');
      expect(book.reminder, Guide.terminal);
    },
  );
  Future<void> tap(WidgetTester t, String label) async {
    final finder = find.text(label).last;
    await t.ensureVisible(finder);
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  testWidgets(
    'First start offers connection, skip persists and manual help stays available',
    (t) async {
      await t.pumpWidget(const UCloud(home: Entry(automaticGuides: true)));
      await t.pumpAndSettle();
      expect(find.text('Beginner'), findsOneWidget);
      await tap(t, 'Advanced');
      await tap(t, 'Get started');
      await tap(t, 'Next');
      expect(find.text('Enter a token'), findsOneWidget);
      await tap(t, 'Back');
      await tap(t, "Don't show again");
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      await t.pumpWidget(const UCloud(home: Entry(automaticGuides: true)));
      await t.pumpAndSettle();
      expect(find.text('Get started'), findsNothing);
      await tap(t, 'Help & guides');
      expect(find.text('Get started'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'Spotlight walks the offline workspace without activating job actions',
    (t) async {
      final phone = [
        TargetPlatform.iOS,
        TargetPlatform.android,
      ].contains(defaultTargetPlatform);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = phone
          ? const Size(375, 780)
          : const Size(1200, 820);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(home: Home(Preview(), () {}, automaticGuides: true)),
      );
      await t.pumpAndSettle();
      await tap(t, 'Start tour');
      expect(find.text('Example · Dashboard'), findsNothing);
      await tap(t, 'Next');
      await tap(t, 'Back');
      for (var i = 1; i < tours[Guide.discover]!.length; i++) {
        await tap(t, 'Next');
      }
      await tap(t, 'Finish');
      final b = GuideBook('demo');
      await b.load();
      expect(b.state(Guide.discover), 'done');
      if (phone) {
        await t.tap(find.text('More'));
        await t.pumpAndSettle();
      }
      await tap(t, 'Help & guides');
      await tap(t, 'Wizards');
      await tap(t, Guide.ssh.title);
      await tap(t, 'Next');
      await tap(t, 'Remind me later');
      expect(b.step(Guide.ssh), 1);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    },
    variant: TargetPlatformVariant.all(),
  );

  testWidgets('Every wizard offers its reviewed handoff and saves progress', (
    t,
  ) async {
    final book = GuideBook('fixture');
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => ListView(
              children: [
                for (final g in paths.keys)
                  TextButton(
                    onPressed: () => walkThrough(c, book, g),
                    child: Text(g.title),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    for (final g in paths.keys) {
      await tap(t, g.title);
      for (var i = 1; i < paths[g]!.length; i++) {
        await tap(t, 'Next');
      }
      expect(find.text(destinations[g]!), findsWidgets);
      await tap(t, destinations[g]!);
      expect(book.state(g), 'done');
    }
  });
  testWidgets(
    'All tours complete in offline demo without submitting anything',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1024, 760);
      addTearDown(t.view.reset);
      final demo = Preview();
      await t.pumpWidget(MaterialApp(home: Home(demo, () {})));
      await t.pumpAndSettle();
      final book = GuideBook('demo');
      await book.load();
      for (final g in tours.keys.where((v) => v != Guide.discover)) {
        await tap(t, 'Help & guides');
        await tap(t, 'Tours');
        for (var i = 0; i < 5 && find.text(g.title).evaluate().isEmpty; i++) {
          await t.dragFrom(const Offset(500, 550), const Offset(0, -270));
          await t.pumpAndSettle();
        }
        await tap(t, g.title);
        for (var i = 1; i < tours[g]!.length; i++) {
          await tap(t, 'Next');
        }
        await tap(t, 'Finish');
        expect(book.state(g), 'done', reason: g.name);
        if (g == Guide.assistant) {
          await t.pageBack();
          await t.pumpAndSettle();
        }
      }
      expect(demo.jobs, isEmpty);
      expect(demo.stopped, isEmpty);
      expect(demo.expiries, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
