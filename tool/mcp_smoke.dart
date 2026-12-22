import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ucloud_app/agent.dart';

Future<void> main() async {
  final view = AgentView(
    'Fixture',
    true,
    [
      {
        'id': '41',
        'status': {'state': 'RUNNING'},
        'specification': {'name': 'Fixture job'},
      },
    ],
    [],
    DateTime.now(),
    connections: {
      '41': {'sshPort': 2201},
    },
  );
  int opened = 0;
  final access = AgentJobs(
    details: true,
    stopReview: (r) async {
      opened++;
      return r.arguments['jobId'];
    },
    open: (r) async {
      opened++;
      return 'fixture-only';
    },
  )..publishMachines([]);
  var agent = await AgentServer.start(() => view, () {}, access: access);
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  try {
    Future<void> check(
      int expected, {
      String name = 'ucloud_workspace',
      ObjectMap args = const {},
      String marker = 'Fixture',
      bool authorized = true,
      bool browser = false,
    }) async {
      final r = await client.postUrl(Uri.parse(agent.url));
      r.followRedirects = false;
      r.headers.contentType = ContentType.json;
      if (authorized) r.headers.set('Authorization', 'Bearer ${agent.token}');
      if (browser) r.headers.set('Origin', 'https://invalid.example');
      r.write(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'tools/call',
          'params': {'name': name, 'arguments': args},
        }),
      );
      final response = await r.close();
      final body = await utf8.decodeStream(response);
      if (response.statusCode != expected ||
          (expected == 200 && !body.contains(marker))) {
        throw StateError('MCP check failed for HTTP $expected');
      }
    }

    await check(401, authorized: false);
    await check(403, browser: true);
    await check(200);
    await check(200, name: AgentJobs.catalog, marker: 'machines');
    await check(
      200,
      name: AgentJobs.detail,
      args: {'jobId': '41'},
      marker: '2201',
    );
    for (final tool in [AgentJobs.start, AgentJobs.clone, AgentJobs.stop]) {
      final args = {
        'requestId': tool,
        if (tool == AgentJobs.start)
          'application': 'terminal-ubuntu'
        else
          'jobId': '41',
      };
      await check(401, name: tool, args: args, authorized: false);
      await check(200, name: tool, args: args, marker: 'pending_review');
      await check(
        200,
        name: tool,
        args: args,
        marker: tool == AgentJobs.stop ? 'submitted' : 'fixture-only',
      );
      await check(
        200,
        name: AgentJobs.status,
        args: {'requestId': tool},
        marker: 'submitted',
      );
    }
    if (opened != 3) throw StateError('Unexpected review count');
    if (agent.expires == null) throw StateError('Expected default expiry');
    agent.stop();
    final ended = Completer<void>();
    agent = await AgentServer.start(
      () => view,
      () => ended.complete(),
      lifetime: const Duration(milliseconds: 80),
    );
    await ended.future.timeout(const Duration(seconds: 3));
    if (agent.active) throw StateError('Timed access did not end');
    agent = await AgentServer.start(
      () => view,
      () => throw StateError('Unexpected expiry'),
      lifetime: null,
    );
    final grant = SavedSharing.decode(
      SavedSharing(
        'lab',
        'Fixture',
        agent.port,
        agent.token,
        true,
        false,
      ).encode(),
    );
    if (agent.expires != null || !agent.active) {
      throw StateError('Invalid indefinite listener');
    }
    await check(200);
    agent.stop();
    if (agent.active) throw StateError('Revocation failed');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    agent = await AgentServer.start(
      () => view,
      () {},
      lifetime: null,
      resume: grant,
      access: AgentJobs(details: grant.details),
    );
    if (agent.port != grant.port ||
        agent.token != grant.key ||
        agent.access!.open != null ||
        grant.stops ||
        agent.access!.stopReview != null) {
      throw StateError('Changed sharing scope');
    }
    await check(
      200,
      name: AgentJobs.detail,
      args: {'jobId': '41'},
      marker: '2201',
    );
    stdout.writeln('MCP loopback, expiry, revocation and resume checks passed');
  } finally {
    client.close(force: true);
    agent.stop();
  }
}
