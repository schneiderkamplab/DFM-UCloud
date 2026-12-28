import 'allocation.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

part 'agent_jobs.dart';
part 'agent_schemas.dart';
part 'agent_projects.dart';

typedef ObjectMap = Map<String, dynamic>;

/// Project a narrow view. Never serialize whole UCloud objects or arbitrary
/// nested values, even when a provider returns a malformed field.
Object? _scalar(Object? v) => v is num || v is String ? v : null;

class AgentView {
  final String workspace;
  final bool demo;
  final List<ObjectMap> jobs, wallets;
  final DateTime updated;
  AgentView(
    this.workspace,
    this.demo,
    this.jobs,
    this.wallets,
    this.updated, {
    this.connections = const {},
    this.viewer = '',
  });
  final Map<String, ObjectMap> connections;

  final String viewer;

  String? _creator(ObjectMap job) {
    final owner = job['owner'];
    final creator = owner is Map ? owner['createdBy'] : null;
    return creator is String && creator.isNotEmpty ? creator : null;
  }

  bool? _mine(ObjectMap job) {
    final creator = _creator(job);
    if (creator == null || viewer.isEmpty) return null;
    return creator == viewer;
  }

  ObjectMap get jobCounts {
    int? mine(List<ObjectMap> items) {
      final flags = items.map(_mine).toList();
      return flags.contains(null) ? null : flags.where((v) => v == true).length;
    }

    List<ObjectMap> matching(String state) =>
        jobs.where((j) => j['status']?['state'] == state).toList();
    final running = matching('RUNNING'), queued = matching('IN_QUEUE');
    return {
      'running': running.length,
      'runningMine': mine(running),
      'queued': queued.length,
      'queuedMine': mine(queued),
    };
  }

  static const tools = {
    'ucloud_workspace': 'Selected workspace and dashboard refresh time.',
    'ucloud_jobs': 'List individual job IDs, creator usernames and applications in ONE workspace. For counts use ucloud_job_counts.',
    'ucloud_allocations':
        'Allocation category, provider, usage and quota in display units.',
  };
  ObjectMap read(String name, {bool details = false}) => {
    'workspace': workspace,
    'demo': demo,
    'updatedAt': updated.toUtc().toIso8601String(),
    if (name == 'ucloud_jobs') ...{
      'counts': jobCounts,
      'jobs': [
        for (final j in jobs)
          {
            'id': _scalar(j['id']),
            if (details) ..._details(j),
            'state': _scalar(j['status']?['state']),
            'mine': _mine(j),
            'createdBy': _creator(j),
            'application': _scalar(j['specification']?['application']?['name']),
            if (details)
              'version': ?_scalar(
                j['specification']?['application']?['version'],
              ),
          },
      ],
    },
    if (name == 'ucloud_allocations')
      'allocations': [
        for (final w in wallets)
          if (Allocation.from(w) case final a)
            {
              'category': _scalar(w['paysFor']?['name']),
              'provider': _scalar(w['paysFor']?['provider']),
              'usage': a.usage,
              'unit': a.unit,
              'quota': a.quota,
              'free': a.free,
              if (!a.free && !a.unknown) 'remaining': a.quota! - a.usage!,
              'nextExpiry': ?a.nextExpiry?.toUtc().toIso8601String(),
            },
      ],
  };
}

const protocols = ['2025-11-25', '2025-06-18', '2025-03-26'];
ObjectMap? dispatch(ObjectMap msg, AgentView? view, [AgentJobs? access]) {
  final id = msg['id'];
  ObjectMap result(ObjectMap data) => {
    'jsonrpc': '2.0',
    'id': id,
    'result': data,
  };
  ObjectMap error(int code, String text) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': text},
  };
  final method = msg['method'];
  if (msg['jsonrpc'] != '2.0' ||
      method is! String ||
      (msg.containsKey('id') && id is! String && id is! int)) {
    return error(-32600, 'Invalid request');
  }
  if (!msg.containsKey('id')) return null;
  final params = msg['params'] ?? <String, dynamic>{};
  if (params is! ObjectMap) return error(-32602, 'Invalid params');
  switch (method) {
    case 'initialize':
      final requested = params['protocolVersion'];
      return result({
        'protocolVersion': protocols.contains(requested)
            ? requested
            : protocols.first,
        'capabilities': {'tools': <String, dynamic>{}},
        'serverInfo': {'name': 'ucloud-app', 'version': '0.1.0'},
      });
    case 'ping':
      return result({});
    case 'tools/list':
      return result({
        'tools': [
          if (access != null)
            for (final tool in access.tools.keys) access.schema(tool),
          for (final entry in AgentView.tools.entries)
            {
              'name': entry.key,
              'description': entry.value,
              'inputSchema': {
                'type': 'object',
                'properties': {},
                'additionalProperties': false,
              },
              'annotations': {'readOnlyHint': true, 'openWorldHint': false},
            },
        ],
      });
    case 'tools/call':
      final name = params['name'],
          args = params['arguments'] ?? <String, dynamic>{};
      if (access != null &&
          name is String &&
          access.tools.containsKey(name) &&
          args is ObjectMap) {
        try {
          final value = access.call(name, args, view);
          return result({
            'isError': false,
            'content': [
              {'type': 'text', 'text': jsonEncode(value)},
            ],
          });
        } on FormatException {
          return error(
            -32602,
            'Invalid tool arguments or conflicting request ID',
          );
        } on StateError catch (e) {
          return result({
            'isError': true,
            'content': [
              {'type': 'text', 'text': e.message},
            ],
          });
        }
      }
      if (!AgentView.tools.containsKey(name) ||
          args is! Map ||
          args.isNotEmpty) {
        return error(-32602, 'Unknown tool or invalid arguments');
      }
      return result({
        'isError': view == null,
        'content': [
          {
            'type': 'text',
            'text': view == null
                ? 'Dashboard unavailable. Refresh in the app.'
                : jsonEncode(view.read(name, details: access?.details == true)),
          },
        ],
      });
    default:
      return error(-32601, 'Method not found');
  }
}

class AgentServer {
  final AgentProjects? projects;
  final AgentJobs? access;
  final HttpServer _server;
  final String token;
  final DateTime? expires;
  final AgentView? Function() snapshot;
  Timer? _timer;
  bool stopped = false;
  AgentServer._(
    this._server,
    this.token,
    this.expires,
    this.snapshot,
    this.access,
    this.projects,
  );
  int get port => _server.port;
  String get url => 'http://127.0.0.1:${_server.port}/mcp';
  static Future<AgentServer> start(
    AgentView? Function() snapshot,
    void Function() expired, {
    AgentJobs? access,
    AgentProjects? projects,
    Duration? lifetime = const Duration(minutes: 30),
    SavedSharing? resume,
  }) async {
    if (lifetime != null && (lifetime <= Duration.zero || resume != null)) {
      throw ArgumentError('Invalid sharing lifetime');
    }
    final rng = Random.secure();
    final secret =
        resume?.key ??
        base64Url.encode(List.generate(32, (_) => rng.nextInt(256)));
    final server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      resume?.port ?? 0,
    );
    server.idleTimeout = const Duration(seconds: 10);
    final owner = AgentServer._(
      server,
      secret,
      lifetime == null ? null : DateTime.now().add(lifetime),
      snapshot,
      projects?.defaults ?? access,
      projects,
    );
    if (lifetime != null) {
      owner._timer = Timer(lifetime, () {
        owner.stop();
        expired();
      });
    }
    server.listen(owner._serve);
    return owner;
  }

  void stop() {
    if (stopped) return;
    stopped = true;
    _timer?.cancel();
    unawaited(_server.close(force: true));
  }

  bool get active =>
      !stopped && (expires == null || DateTime.now().isBefore(expires!));
  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    try {
      response.headers.set('Cache-Control', 'no-store');
      final h = request.headers;
      if (!active ||
          h['origin'] != null ||
          h.value('host') != '127.0.0.1:${_server.port}') {
        response.statusCode = 403;
        return;
      }
      if (request.uri.toString() != '/mcp') {
        response.statusCode = 404;
        return;
      }
      if (h.value('authorization') != 'Bearer $token') {
        response.statusCode = 401;
        return;
      }
      if (request.method != 'POST') {
        response.headers.set('Allow', 'POST');
        response.statusCode = 405;
        return;
      }
      if (h.contentType?.mimeType != 'application/json') {
        response.statusCode = 415;
        return;
      }
      final version = h.value('MCP-Protocol-Version');
      if (version != null && !protocols.contains(version)) {
        response.statusCode = 400;
        return;
      }
      final bytes = <int>[];
      await for (final chunk in request.timeout(const Duration(seconds: 5))) {
        if (bytes.length + chunk.length > 65536) {
          response.statusCode = 413;
          return;
        }
        bytes.addAll(chunk);
      }
      final payload = jsonDecode(utf8.decode(bytes));
      if (!active || payload is! ObjectMap) {
        response.statusCode = 400;
        return;
      }
      final router = projects;
      final session = h.value('Mcp-Session-Id');
      if (router != null &&
          payload['method'] != 'initialize' &&
          !router.known(session)) {
        response.statusCode = 404;
        return;
      }
      final reply = router == null
          ? dispatch(payload, snapshot(), access)
          : await router.handle(payload, session, () => active);
      if (!active) {
        response.statusCode = 403;
        return;
      }
      if (router != null &&
          payload['method'] == 'initialize' &&
          reply?['result'] != null) {
        response.headers.set('Mcp-Session-Id', router.initialize());
      }
      if (reply == null) {
        response.statusCode = 202;
        return;
      }
      response.headers.contentType = ContentType.json;
      response.write(jsonEncode(reply));
    } catch (_) {
      if (!stopped) response.statusCode = 400;
    } finally {
      try {
        await response.close();
      } catch (_) {
        /* Revoked or disconnected. */
      }
    }
  }
}

class SavedSharing {
  final Map<String, String>? workspaces;
  Map<String, String> get selection =>
      workspaces ?? {project ?? personalId: title};
  final String? project;
  final String title, key;
  final int port;
  final bool details, launches, stops, grants, runtime;
  final Set<String> waived;
  SavedSharing(
    this.project,
    this.title,
    this.port,
    this.key,
    this.details,
    this.launches, {
    this.stops = false,
    this.grants = false,
    this.runtime = false,
    this.waived = const {},
    this.workspaces,
  });
  String encode() => jsonEncode({
    'workspaces': ?workspaces,
    'project': project,
    'title': title,
    'port': port,
    'key': key,
    'details': details,
    'launches': launches,
    'stops': stops,
    'grants': grants,
    'runtime': runtime,
    'waived': waived.toList(),
  });
  factory SavedSharing.decode(String text) {
    final data = jsonDecode(text) as ObjectMap;
    final port = data['port'], key = data['key'];
    if (!data.containsKey('project') ||
        port is! int ||
        port < 1024 ||
        port > 65535 ||
        key is! String ||
        base64Url.decode(key).length != 32) {
      throw const FormatException('Invalid MCP grant');
    }
    return SavedSharing(
      data['project'],
      data['title'],
      port,
      key,
      data['details'],
      data['launches'],
      stops: data['stops'] == true,
      grants: data['grants'] == true,
      runtime: data['runtime'] == true,
      waived: (data['waived'] as List? ?? [])
          .whereType<String>()
          .where(AgentJobs.actions.containsKey)
          .toSet(),
      workspaces: data['workspaces'] == null
          ? null
          : Map<String, String>.from(data['workspaces']),
    );
  }
}
