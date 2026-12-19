import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/connections.dart';
import 'package:ucloud_app/main.dart';

class _Drop extends Cloud {
  _Drop() : super('');
  int calls = 0;
  @override
  Future<WebSocket> follow(String? project, String id) async {
    calls++;
    throw const SocketException('offline');
  }
}

void main() {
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
