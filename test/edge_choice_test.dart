import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';

void main() {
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
      await t.pumpWidget(const UCloud());
      await t.pumpAndSettle();
      expect(urls, isEmpty);
      await t.tap(find.text('In-app browser'));
      await t.pumpAndSettle();
      await t.tap(find.text('Microsoft Edge').last);
      await t.pumpAndSettle();
      expect(find.text('Keep me signed in'), findsNothing);
      expect(find.textContaining('workspace API token'), findsOneWidget);
      final button = find.text('Sign in to UCloud');
      await t.ensureVisible(button);
      await t.tap(button);
      await t.pumpAndSettle();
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
      expect(find.text('Microsoft Edge'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
}
