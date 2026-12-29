import 'package:ucloud_app/apple_transport.dart';

import 'dart:io';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/connections.dart';
import 'package:ucloud_app/main.dart';

class _Drop extends Cloud {
  _Drop() : super('');
  int calls = 0;
  @override
  Future<JobFeed> follow(String? project, String id) async {
    calls++;
    throw const SocketException('offline');
  }
}

class _Retry extends Cloud {
  _Retry() : super('');
  int calls = 0;
  @override
  Future<JobFeed> follow(String? project, String id) async {
    calls++;
    final controller = StreamController<String>(onCancel: () async {});
    for (final item in [
      'bad',
      jsonEncode({
        'type': 'message',
        'payload': {
          'updates': [null],
          'log': [
            null,
            {'stdout': 4},
            if (calls == 1)
              {'channel': 'utilization-data', 'stdout': '1234,11,45'},
          ],
        },
      }),
      jsonEncode({'type': 'response', 'status': calls == 1 ? 503 : 403}),
    ]) {
      controller.add(item);
    }
    return (messages: controller.stream, close: controller.close);
  }
}

void main() {
  testWidgets(
    'bad rows do not break telemetry, retry 503 and retain chart until reset',
    (t) async {
      final api = _Retry();
      await t.binding.setSurfaceSize(const Size(980, 1600));
      addTearDown(() => t.binding.setSurfaceSize(null));
      addTearDown(api.close);
      final job = Preview.job('41', 'example', 'terminal-ubuntu', 'RUNNING');
      await t.pumpWidget(
        MaterialApp(
          home: JobView(api, null, job, JobConnections(job, []), 'Demo'),
        ),
      );
      await t.pump();
      await t.tap(find.text('Telemetry'));
      await t.pump();
      expect(find.textContaining('Last sample'), findsOneWidget);
      expect(find.textContaining('Retry scheduled'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      await t.pump(const Duration(seconds: 10));
      expect(api.calls, 2);
      expect(find.textContaining('Last sample'), findsOneWidget);
    },
  );
  testWidgets('stream retries back off, stop and cancel on disposal', (
    t,
  ) async {
    final api = _Drop();
    addTearDown(api.close);
    final job = Preview.job('41', 'example', 'terminal-ubuntu', 'RUNNING');
    final app = MaterialApp(
      home: JobView(api, null, job, JobConnections(job, []), 'Demo'),
    );
    await t.pumpWidget(app);
    await t.pump(const Duration(seconds: 1));
    expect(api.calls, 1);
    await t.pump(const Duration(seconds: 1));
    expect(api.calls, 2);
    for (final delay in [4, 8, 16, 30, 60]) {
      await t.pump(Duration(seconds: delay));
    }
    expect(api.calls, 6);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(app);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
    expect(api.calls, 7);
  });
}
