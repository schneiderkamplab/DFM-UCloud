import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/alerts.dart';
import 'package:ucloud_app/apple_transport.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/status.dart';

class _Events extends Cloud {
  _Events() : super('');
  final controller = StreamController<String>();
  bool starts = true;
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
    expect(path, 'mail/retrieveEmailSettings');
    expect(body, isNull);
    return {
      'settings': {'jobStarted': starts, 'jobStopped': true},
    };
  }
}

void main() {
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
