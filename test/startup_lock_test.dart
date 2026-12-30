import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/startup_lock.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  testWidgets('application starts locked when device auth is unavailable', (
    t,
  ) async {
    await t.pumpWidget(
      UCloud(
        home: StartupGate(
          authenticate: (_) async => false,
          child: const Entry(),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('UCloud is locked'), findsOneWidget);
    expect(find.byType(Entry), findsNothing);
    expect(find.text('Unlock UCloud'), findsOneWidget);
  });
  for (final platform in TargetPlatform.values.where(
    (p) => p != TargetPlatform.fuchsia,
  )) {
    testWidgets(
      'Default-on launch gate, cancel, retry and persisted settings',
      (t) async {
        var calls = 0, builds = 0;
        var approve = false;
        Future<bool> verify(String reason) async {
          calls++;
          if (calls == 1) throw Problem('Verification unavailable');
          return approve;
        }

        Future<void> start() async {
          await t.pumpWidget(
            MaterialApp(
              home: StartupGate(
                key: UniqueKey(),
                authenticate: verify,
                child: Scaffold(
                  body: Builder(
                    builder: (_) {
                      builds++;
                      return StartupSetting(authenticate: verify);
                    },
                  ),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
        }

        Future<void> tap(Finder f) async {
          await t.tap(f);
          await t.pumpAndSettle();
        }

        final unlock = find.text('Unlock UCloud');
        final toggle = find.byType(SwitchListTile);
        await start();
        expect(find.text('Verification unavailable'), findsOneWidget);
        expect(builds, 0);
        await tap(unlock);
        expect(builds, 0);
        approve = true;
        await tap(unlock);
        expect(calls, 3);
        expect(t.widget<SwitchListTile>(toggle).value, isTrue);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
        expect(calls, 3);
        approve = false;
        await tap(toggle);
        expect(t.widget<SwitchListTile>(toggle).value, isTrue);
        approve = true;
        await tap(toggle);
        expect(t.widget<SwitchListTile>(toggle).value, isFalse);
        final previous = calls;
        await start();
        expect(calls, previous);
        expect(t.widget<SwitchListTile>(toggle).value, isFalse);
        await tap(toggle);
        approve = false;
        await start();
        expect(toggle, findsNothing);
        expect(unlock, findsOneWidget);
      },
      variant: TargetPlatformVariant.only(platform),
    );
  }
}
