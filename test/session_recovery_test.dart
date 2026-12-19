import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';

void main() {
  late HttpServer server;
  late Cloud api;
  int reads = 0, writes = 0, renewals = 0;
  bool rejectAll = false, changeUser = false;
  setUp(() async {
    reads = writes = renewals = 0;
    rejectAll = changeUser = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    api = Cloud('fixture', origin: 'http://127.0.0.1:${server.port}');
    server.listen((req) async {
      await req.drain<void>();
      final res = req.response;
      if (req.uri.path == '/auth/refresh') {
        renewals++;
        final data = base64Url.encode(
          utf8.encode(
            jsonEncode({
              'sub': changeUser && renewals > 1 ? 'other' : 'alex',
              'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 300,
            }),
          ),
        );
        res.write(jsonEncode({'accessToken': 'fixture.$data.$renewals'}));
      } else if (req.method == 'POST') {
        writes++;
        res.statusCode = 401;
      } else {
        reads++;
        if (rejectAll || req.headers.value('Authorization')!.endsWith('.1')) {
          res.statusCode = 401;
        } else {
          res.write('{"ok":true}');
        }
      }
      await res.close();
    });
  });
  tearDown(() async {
    api.close();
    await server.close(force: true);
  });
  test('concurrent rejected reads share renewal and recover', () async {
    final results = await Future.wait(
      List.generate(4, (_) => api.request('jobs/browse')),
    );
    expect(results.every((r) => r['ok'] == true), isTrue);
    expect(renewals, 2);
  });
  test('a second rejection ends read recovery', () async {
    rejectAll = true;
    await expectLater(
      api.request('jobs/browse'),
      throwsA(isA<ExpiredSession>()),
    );
    expect(reads, 2);
    expect(renewals, 2);
  });
  test('never replay a rejected write', () async {
    await expectLater(
      api.request('jobs', body: {}),
      throwsA(isA<ExpiredSession>()),
    );
    expect(writes, 1);
    expect(renewals, 1);
  });
  test(
    'a different account cannot replace the original during renewal',
    () async {
      changeUser = true;
      await expectLater(
        api.request('jobs/browse'),
        throwsA(isA<ExpiredSession>()),
      );
      expect(api.user, 'alex');
      expect(reads, 1);
    },
  );
}
