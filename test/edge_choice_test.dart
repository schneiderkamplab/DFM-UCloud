import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'iOS browser choice opens only the Edge workspace portal and keeps token entry private',
    (t) async {
      FlutterSecureStorage.setMockInitialValues({});
      final messenger = t.binding.defaultBinaryMessenger;
      final actions = <String>[];
      messenger.setMockMethodCallHandler(loginChannel, (call) async {
        actions.add(call.method);
        return null;
      });
      final urls = <String>[];
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/url_launcher'),
        (call) async {
          urls.add(call.arguments['url'] as String);
          return false;
        },
      );
      await t.pumpWidget(const UCloud(home: Entry()));
      await t.pumpAndSettle();
      expect(urls, isEmpty);
      Future<void> tap(String caption) async {
        final item = find.text(caption);
        await t.ensureVisible(item);
        await t.tap(item);
        await t.pumpAndSettle();
      }

      await tap('Connect with API tokens');
      await tap('Set up with Microsoft Edge');
      expect(urls, isEmpty);
      expect(
        find.textContaining('cannot share your browser session'),
        findsOneWidget,
      );
      await tap('Open token setup in Edge');
      expect(urls, [
        'microsoft-edge-https://cloud.sdu.dk/app/api-tokens/create',
      ]);
      expect(actions, isNot(contains('start')));
      expect(
        find.textContaining('Could not open Microsoft Edge'),
        findsOneWidget,
      );
      expect(t.widget<TextField>(find.byType(TextField)).obscureText, true);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.textContaining('set up in Edge'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
}
