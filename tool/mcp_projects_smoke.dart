import 'dart:convert';
import 'dart:io';

import 'package:ucloud_app/agent.dart';

// Isolated loopback test. No production transport, credentials or job actions.
Future<void> main() async {
  const shared = {'one': 'First', 'two': 'Second'};
  final router = AgentProjects(
    shared,
    read: (id, tool) async =>
        AgentView(shared[id]!, true, [], [], DateTime.now()),
    availability: (id, args) async => {'source': id, 'nodes': args['nodes']},
    machines: (id) async => [],
    create: (_) => AgentJobs(catalogVisible: true),
  );
  final server = await AgentServer.start(() => null, () {}, projects: router);
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  void check(bool ok) {
    if (!ok) throw StateError('MCP workspace test failed');
  }

  Future<ObjectMap> send(
    String method, {
    String? session,
    String? tool,
    ObjectMap args = const {},
    int code = 200,
    bool auth = true,
  }) async {
    final r = await client.postUrl(Uri.parse(server.url));
    r.headers.contentType = ContentType.json;
    if (auth) r.headers.set('Authorization', 'Bearer ${server.token}');
    if (session != null) r.headers.set('Mcp-Session-Id', session);
    r.write(
      jsonEncode({
        'id': 1,
        'method': method,
        'jsonrpc': '2.0',
        'params': {
          if (tool != null) ...{'name': tool, 'arguments': args},
        },
      }),
    );
    final reply = await r.close();
    final body = await utf8.decodeStream(reply);
    check(reply.statusCode == code);
    if (code != 200) return {};
    if (method == 'initialize') {
      return {'id': reply.headers.value('Mcp-Session-Id')};
    }
    final result = jsonDecode(body)['result'];
    if (method == 'tools/list') return result;
    if (result['isError'] == true) return {'denied': true};
    return jsonDecode(result['content'].single['text']);
  }

  try {
    await send('initialize', code: 401, auth: false);
    final String a = (await send('initialize'))['id'],
        b = (await send('initialize'))['id'];
    check(a != b);
    await send('tools/list', session: 'expired', code: 404);
    final names = ((await send('tools/list', session: a))['tools'] as List).map(
      (v) => v['name'],
    );
    check(
      names.length == 9 &&
          names.contains(AgentProjects.allJobs) &&
          names.contains(AgentProjects.counts) &&
          !names.contains(AgentJobs.start) &&
          names.contains(AgentProjects.capacity),
    );
    Future<ObjectMap> call(
      String session,
      String tool, [
      ObjectMap args = const {},
    ]) => send('tools/call', session: session, tool: tool, args: args);
    check((await call(a, AgentProjects.list))['projects'].length == 2);
    check(
      (await call(a, AgentProjects.select, {
            'projectId': 'two',
          }))['projectId'] ==
          'two',
    );
    check((await call(b, 'ucloud_workspace'))['projectId'] == 'one');
    check(
      (await call(a, AgentProjects.select, {
            'projectId': 'blocked',
          }))['denied'] ==
          true,
    );
    check(
      (await call(a, 'ucloud_jobs', {'projectId': 'personal'}))['denied'] ==
          true,
    );
    check(
      (await call(a, AgentProjects.capacity, {
            'gpuType': 'B200',
            'gpusPerNode': 2,
            'nodes': 3,
          }))['source'] ==
          'two',
    );
    check(
      (await call(b, 'ucloud_machines', {'projectId': 'two'}))['projectId'] ==
          'two',
    );
    check((await call(b, 'ucloud_workspace'))['projectId'] == 'one');
    stdout.writeln('Loopback project isolation and read-only routing passed.');
  } finally {
    client.close(force: true);
    server.stop();
  }
}
