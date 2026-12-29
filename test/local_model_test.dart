import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/agent.dart';
import 'package:ucloud_app/embedded_chat.dart';
import 'package:ucloud_app/chat_model.dart';
import 'package:ucloud_app/chat_engine.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/project_data.dart';

void main() {
  test('LFM grammar fallback preserves history and changes only the rendered system instruction', () {
    final input = <Json>[
      {'role': 'system', 'content': 'Review first.'},
      {'role': 'user', 'content': 'My request'},
    ];
    final fallback = lfmJsonToolPrompt(input);
    expect(fallback.first['content'], 'force json schema.\nReview first.');
    expect(input.first['content'], 'Review first.');
    expect(fallback.last, input.last);
    final noSystem = lfmJsonToolPrompt(input.skip(1).toList());
    expect(noSystem.first['role'], 'system');
    expect(noSystem.last, input.last);
  });

  test(
    'Compatible loopback endpoint never forwards credentials across redirects',
    () async {
      final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => http.close(force: true));
      final hits = <String>[];
      http.listen((req) async {
        hits.add(req.uri.path);
        expect(req.headers.value('authorization'), 'Bearer synthetic');
        expect(await utf8.decodeStream(req), isNot(contains('synthetic')));
        req.response.statusCode = 307;
        req.response.headers.set('location', '/other');
        await req.response.close();
      });
      final profile = ChatProfile(
        'http://127.0.0.1:${http.port}/v1',
        'fixture',
        'synthetic',
      );
      await expectLater(
        profile.request({'messages': []}),
        throwsA(isA<Problem>()),
      );
      expect(hits, ['/v1/chat/completions']);
    },
  );
  const gguf = String.fromEnvironment('GGUF_FIXTURE');
  if (gguf.isEmpty && !const bool.fromEnvironment('LOCAL_FIXTURE')) return;
  test('Local model calls actual MCP router with synthetic jobs', () async {
    final fixture = Preview();
    addTearDown(fixture.close);
    const spaces = {personalId: 'Synthetic lab'};
    final data = ProjectData(fixture, spaces, false);
    final router = AgentProjects(
      spaces,
      read: data.read,
      availability: data.availability,
      machines: data.machines,
      create: (_) => AgentJobs(catalogVisible: true),
    );
    final calls = <String>[];
    final profile = ChatProfile('http://127.0.0.1:51871/v1', 'gemma4:e4b', '');
    final local = EmbeddedChat(gguf);
    addTearDown(local.close);
    final engine = ChatEngine(
      router,
      profile.model,
      gguf.isEmpty ? profile.request : local.request,
      () => true,
      calls.add,
    );
    final response = await engine.send(
      'Call ucloud_jobs in the current workspace and tell me the IDs of all running and queued jobs.',
    );
    expect(calls.any((c) => c.contains('ucloud_jobs')), true);
    expect(response, contains('41'));
    expect(response, contains('42'));
  }, timeout: const Timeout(Duration(minutes: 3)));
}
