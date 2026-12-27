import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/alerts.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';

void main() {
  testWidgets(
    'Apple requests permission on tap and checks silently on restore',
    (t) async {
      final ios = defaultTargetPlatform == TargetPlatform.iOS;
      if (ios) {
        IOSFlutterLocalNotificationsPlugin.registerWith();
      } else {
        MacOSFlutterLocalNotificationsPlugin.registerWith();
      }
      const channel = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      final messenger = t.binding.defaultBinaryMessenger;
      var allowed = false;
      final requests = <bool>[];
      var checks = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'checkPermissions') {
          checks++;
          return {'isEnabled': allowed};
        }
        expect(call.method, 'initialize');
        final args = call.arguments as Map;
        expect(args['requestBadgePermission'], false);
        expect(args['requestSoundPermission'], args['requestAlertPermission']);
        final request = args['requestAlertPermission'] as bool;
        requests.add(request);
        return request && allowed;
      });
      final alerts = DeviceAlerts(Preview())..busy = false;
      addTearDown(alerts.dispose);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: alerts.tile())));
      expect(requests, isEmpty);
      await t.tap(find.text('System alerts'));
      await t.pumpAndSettle();
      expect(requests, isEmpty);
      await t.tap(find.text('Enable system alerts'));
      await t.pumpAndSettle();
      expect(requests, [true]);
      expect(alerts.enabled, false);
      if (ios) {
        var opened = false;
        messenger.setMockMethodCallHandler(loginChannel, (call) async {
          opened = call.method == 'notificationSettings';
          return true;
        });
        await t.tap(find.text('Open notification settings'));
        await t.pumpAndSettle();
        expect(opened, true);
      }
      expect(await alerts.prepare(false), false);
      allowed = true;
      expect(await alerts.prepare(false), true);
      expect(await alerts.prepare(true), true);
      expect(requests, [true, false, false, true]);
      expect(checks, 2);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'Select metric groups across GPUs and keep selections through updates',
    (t) async {
      final samples = <List<double>>[
        [1, 12, 1073741824, 0, 0, 0, 0, 70, 2147483648, 80, 1073741824],
      ];
      Future<void> render() async {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(width: 320, child: TelemetryCharts(samples)),
              ),
            ),
          ),
        );
      }

      Future<void> tap(String name) async {
        await t.tap(find.widgetWithText(FilterChip, name));
        await t.pumpAndSettle();
      }

      void visible(List<int> expected) {
        for (final i in [1, 2, 7, 8]) {
          expect(
            find.byKey(ValueKey('chart-$i')),
            expected.contains(i) ? findsOneWidget : findsNothing,
          );
        }
      }

      await render();
      visible([1, 2, 7, 8]);
      await tap('GPU usage');
      visible([7]);
      await tap('GPU memory');
      visible([7, 8]);
      samples.add([2, 13, 2147483648]);
      await render();
      visible([7, 8]);
      await tap('All');
      await tap('Memory');
      visible([2]);
      expect(find.text('2.00 GiB'), findsOneWidget);
      await tap('Memory');
      await tap('CPU');
      visible([1]);
      samples.removeAt(0);
      await render();
      expect(find.text('GPU usage'), findsNothing);
      await tap('All');
      visible([1, 2]);
    },
  );
}
