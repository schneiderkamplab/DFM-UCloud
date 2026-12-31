import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/alerts.dart';
import 'package:ucloud_app/apple_transport.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/status.dart';

class _Events extends Cloud {
  _Events() : super('');
  final controller = StreamController<String>();
  bool starts = true, offline = false;
  int changes = 0;
  @override
  Future<JobFeed> notifications() async =>
      (messages: controller.stream, close: controller.close);
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'mail/toggleEmailSettings') {
      expect(body, {
        'items': [
          {
            'settings': {
              'jobStarted': true,
              'jobStopped': true,
              'unrelated': false,
            },
          },
        ],
      });
      changes++;
      starts = true;
      return {};
    }
    expect(path, 'mail/retrieveEmailSettings');
    if (offline) throw Problem('Offline');
    expect(body, isNull);
    return {
      'settings': {
        'jobStarted': starts,
        'jobStopped': true,
        'unrelated': false,
      },
    };
  }
}

void main() {
  testWidgets(
    'Service details refresh in place, keep stale results, and recover',
    (t) async {
      var count = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ServiceStatus(
              fetch: () async {
                count++;
                if (count == 2) throw const FormatException();
                if (count == 3) return [];
                return [
                  for (final current in [true, false])
                    (
                      ongoing: current,
                      title: current ? 'Outage' : 'Maintenance',
                      period: 'Jan 4',
                      summary: 'Fixture',
                    ),
                ];
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.textContaining('1 ongoing'));
      await t.pumpAndSettle();
      expect(find.text('Ongoing'), findsOneWidget);
      expect(find.text('Upcoming'), findsOneWidget);
      await t.tap(find.text('Refresh'));
      await t.pumpAndSettle();
      expect(find.textContaining('Refresh failed'), findsOneWidget);
      expect(find.text('Maintenance'), findsOneWidget);
      await t.tap(find.text('Refresh'));
      await t.pumpAndSettle();
      expect(find.text('Maintenance'), findsNothing);
      expect(find.text('No ongoing or upcoming events'), findsWidgets);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Email settings are checked separately from enabling device alerts',
    (t) async {
      final api = _Events()..starts = false;
      final alerts = DeviceAlerts(api)..busy = false;
      addTearDown(alerts.dispose);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: alerts.tile())));
      await t.tap(find.text('System alerts'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Check preferences'));
      await t.pumpAndSettle();
      await t.tap(find.text('Check preferences'));
      await t.pumpAndSettle();
      expect(find.text('Job started'), findsOneWidget);
      expect(find.text('Job ended or failed'), findsOneWidget);
      final start = find.widgetWithText(SwitchListTile, 'Job started');
      final end = find.widgetWithText(SwitchListTile, 'Job ended or failed');
      expect(t.widget<SwitchListTile>(start).value, isFalse);
      expect(t.widget<SwitchListTile>(end).value, isTrue);
      for (final choice in ['Cancel', 'Confirm']) {
        await t.ensureVisible(start);
        await t.pumpAndSettle();
        await t.tap(start);
        await t.pumpAndSettle();
        expect(api.changes, 0);
        await t.tap(find.text(choice));
        await t.pumpAndSettle();
      }
      expect(api.changes, 1);
      expect(t.widget<SwitchListTile>(start).value, isTrue);
      expect(alerts.enabled, false);
    },
  );

  test('SDU sections exclude historical events and retain source periods', () {
    String section(String label) =>
        '<div class="month">$label</div><ul class="hist"><li><h2>$label &amp; title</h2><span class="summary"><p>Details</p></span><span class="period">Jan 4, 08:00</span></li></ul>';
    final rows = serviceEvents(
      '<div id="events">${section("Upcoming")}${section("Ongoing")}${section("December 2026")}</div>',
    );
    expect(rows.map((e) => e.title), ['Ongoing & title', 'Upcoming & title']);
    expect(rows.first.period, 'Jan 4, 08:00');
    expect(rows.first.summary, 'Details');
    expect(serviceEvents('<div id="events">${section("Past")}</div>'), isEmpty);
    expect(() => serviceEvents('<p>invalid</p>'), throwsFormatException);
  });
  test('Core2 sends READY after matching response only', () async {
    int ready = 0;
    final stream = afterHandshake(
      Stream.fromIterable([
        '{"type":"response","status":200,"streamId":"0"}',
        'batch',
      ]),
      () async {
        ready++;
      },
    );
    expect(await stream.toList(), ['batch']);
    expect(ready, 1);
    await expectLater(
      afterHandshake(
        Stream.value('{"type":"response","status":401}'),
        () async {
          ready++;
        },
      ).drain<void>(),
      throwsException,
    );
    expect(ready, 1);
  });
  test('labels use exact mail flags and avoid private content', () {
    for (final type in ['JOB_COMPLETED', 'JOB_EXPIRED', 'JOB_FAILED']) {
      expect(alertLabel({'type': type}, {'jobStarted': true}), isNull);
      expect(alertLabel({'type': type}, {'jobStopped': true}), isNotNull);
    }
    final grant = {
      'type': 'GRANT_APPLICATION_RESPONSE',
      'meta': {'title': 'Grant rejected'},
    };
    expect(alertLabel(grant, {'grantApplicationApproved': true}), isNull);
    expect(
      alertLabel(grant, {'grantApplicationRejected': true}),
      'Grant rejected',
    );
    expect(
      alertLabel({'type': 'PROJECT_INVITE'}, {'projectUserInvite': true}),
      'Project invitation',
    );
    expect(alertLabel({'type': 'OTHER'}, {'jobStarted': true}), isNull);
  });
  test('Automatic refresh shares the feed without notification permission or preferences', () async {
    final api = _Events();
    final device = DeviceAlerts(api);
    final types = <String>[];
    device.alerts.onNotification = (event) => types.add(event['type']);
    device.alerts.onProjects = () => types.add('directory');
    device.automatic(true);
    device.automatic(true);
    api.controller.add(
      jsonEncode({
        'messages': [
          {'type': 'PROJECTS'},
          for (final id in [1, 1, 2])
            {
              'type': 'NOTIFICATION',
              'notification': {'id': id, 'type': 'JOB_STARTED'},
            },
        ],
      }),
    );
    await Future<void>.delayed(Duration.zero);
    expect(types, ['directory', 'JOB_STARTED', 'JOB_STARTED']);
    expect(device.enabled, isFalse);
    expect(device.status, 'Off');
    device.automatic(false);
    expect(api.controller.isClosed, isTrue);
    device.dispose();
    api.close();
  });
  test(
    'Live refresh survives failed email preferences and OS delivery',
    () async {
      final api = _Events()..offline = true;
      final seen = <int>[], delivered = <int>[];
      final alerts = LiveAlerts(api, (id, text) async {
        if (id == 2) throw StateError('unavailable');
        delivered.add(id);
      }, (_) {})..onNotification = (v) => seen.add(v['id']);
      final listening = alerts.start();
      for (var i = 1; i <= 3; i++) {
        api.offline = i == 1;
        api.controller.add(
          jsonEncode({
            'messages': [
              {
                'type': 'NOTIFICATION',
                'notification': {'id': i, 'type': 'JOB_STARTED'},
              },
            ],
          }),
        );
        await Future<void>.delayed(Duration.zero);
      }
      expect(seen, [1, 2, 3]);
      expect(delivered, [3]);
      expect(alerts.connected, isTrue);
      alerts.stop();
      await listening;
      api.close();
    },
  );

  test('stream discards duplicates, tasks and disabled alerts and rereads preferences', () async {
    final api = _Events();
    final labels = <String>[];
    final alerts = LiveAlerts(api, (id, text) async {
      labels.add(text);
    }, (_) {});
    final listening = alerts.start();
    Json event(int id, String type) => {
      'type': 'NOTIFICATION',
      'notification': {'type': type, 'id': id, 'message': 'private'},
    };
    api.controller.add(
      jsonEncode({
        'messages': [
          event(1, 'JOB_STARTED'),
          event(1, 'JOB_STARTED'),
          {'type': 'TASK'},
        ],
      }),
    );
    await Future<void>.delayed(Duration.zero);
    api.starts = false;
    api.controller.add(
      jsonEncode({
        'messages': [event(2, 'JOB_STARTED'), event(3, 'JOB_FAILED')],
      }),
    );
    await Future<void>.delayed(Duration.zero);
    alerts.stop();
    await listening;
    expect(labels, ['Job started', 'Job failed']);
    api.close();
  });
}
