part of 'agent.dart';

const personalId = 'personal';
String? projectScope(String id) => id == personalId ? null : id;

class AgentProjects {
  static const brief = 'ucloud_grant_brief',
      draft = 'ucloud_draft_application',
      counts = 'ucloud_job_counts',
      list = 'ucloud_projects',
      select = 'ucloud_select_project',
      capacity = 'ucloud_machine_availability';
  final Future<ObjectMap> Function(String id)? grantBrief;
  final Future<ObjectMap> Function(String id, ObjectMap args)? draftGrant;
  final Map<String, String> allowed;
  final Future<AgentView> Function(String id, String tool) read;
  final Future<ObjectMap> Function(String id, ObjectMap args) availability;
  final Future<List<ObjectMap>> Function(String id) machines;
  final Future<List<ObjectMap>> Function(String id)? grantForms;
  Future<void>? completion(String ticket) {
    final id = _tickets[ticket];
    return id == null ? null : _jobs(id).completion(ticket);
  }

  final AgentJobs Function(String id) create;
  final _tools = <String, AgentJobs>{};
  final _sessions = <String, String>{};
  // Linked in-process sessions share request IDs, not workspace selection.
  final Map<String, String> _tickets;
  final AgentProjects? linked;

  AgentProjects(
    Map<String, String> workspaces, {
    required this.read,
    required this.availability,
    required this.machines,
    required this.create,
    this.grantForms,
    this.grantBrief,
    this.draftGrant,
    this.linked,
  }) : _tickets = linked?._tickets ?? {},
       allowed = Map.unmodifiable(workspaces) {
    if (allowed.isEmpty || allowed.keys.any((id) => !AgentJobs.text(id))) {
      throw ArgumentError('Choose a workspace.');
    }
  }
  AgentJobs _jobs(String id) => _tools.putIfAbsent(id, () {
    final jobs = create(id);
    if (linked != null && linked!.allowed.containsKey(id)) {
      jobs._requests = linked!._jobs(id)._requests;
    }
    return jobs;
  });
  AgentJobs get defaults => _jobs(allowed.keys.first);

  String initialize() {
    final random = Random.secure();
    final id = base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
    if (_sessions.length >= 128) _sessions.remove(_sessions.keys.first);
    _sessions[id] = allowed.keys.first;
    return id;
  }

  bool known(String? session) =>
      session == null || _sessions.containsKey(session);
  String selected(String? session) =>
      session == null ? allowed.keys.first : _sessions[session]!;

  List<ObjectMap> schemas() {
    final tools =
        dispatch(
              {'id': 0, 'jsonrpc': '2.0', 'method': 'tools/list'},
              null,
              defaults,
            )!['result']['tools']
            as List;
    final project = {
      'enum': allowed.keys.toList(),
      'type': 'string',
      'description': 'Approved project ID from ucloud_projects. Defaults to the current MCP selection.',
    };
    for (final tool in tools) {
      final input = tool['inputSchema'];
      tool['inputSchema'] = {
        ...input as ObjectMap,
        'properties': {...input['properties'] as Map, 'projectId': project},
      };
    }
    ObjectMap schema(
      String name,
      String description,
      ObjectMap properties,
      List<String> required,
    ) => {
      'name': name,
      'description': description,
      'inputSchema': {
        'type': 'object',
        'properties': properties,
        'required': required,
        'additionalProperties': false,
      },
      'annotations': {
        'readOnlyHint': name != select && name != draft,
        'destructiveHint': false,
        'openWorldHint': false,
      },
    };
    const count = {'type': 'integer', 'minimum': 1, 'maximum': 1000000};
    return [
      schema(
        counts,
        'Count running and queued jobs across ALL approved workspaces, including mine. Returns totals and each workspace separately. Null means unknown.',
        {},
        [],
      ),
      schema(list, 'List shared workspaces and the selected project.', {}, []),
      schema(
        select,
        'Select an approved project for this MCP session independently of the dashboard.',
        {'projectId': project},
        ['projectId'],
      ),
      schema(
        capacity,
        'Check GPU machine availability and visible queue counts by product and node count. Counts are workspace-local. GPU counts are per node. Set mig=true for slices.',
        {
          'projectId': project,
          'gpuType': _string,
          'gpusPerNode': count,
          'nodes': count,
          'provider': _string,
          'mig': {'type': 'boolean'},
        },
        ['gpuType', 'gpusPerNode', 'nodes'],
      ),
      if (grantBrief != null && draftGrant != null) ...[
        schema(
          brief,
          'Read outgoing application examples and eligible forms for one approved workspace. Ask clarifying questions and wait for the user before drafting.',
          {'projectId': project},
          ['projectId'],
        ),
        schema(
          draft,
          'Open an editable draft. The user can save locally or explicitly review and confirm submission. Never retry. Use the giverId, revision, answer indices and resource keys from ucloud_grant_brief. Amounts in display units.',
          {
            ...defaults.schema(AgentJobs.apply)['inputSchema']['properties']
                as ObjectMap,
            'projectId': project,
          }..remove('requestId'),
          ['projectId', 'giverId', 'revision', 'months', 'answers', 'amounts'],
        ),
      ],
      ...tools.cast<ObjectMap>(),
    ];
  }

  Future<ObjectMap?> handle(
    ObjectMap msg,
    String? session,
    bool Function() active,
  ) async {
    final method = msg['method'],
        id = msg['id'],
        params = msg['params'] ?? <String, dynamic>{};
    if (msg['jsonrpc'] != '2.0' ||
        (id is! String && id is! int) ||
        params is! ObjectMap ||
        !['tools/list', 'tools/call'].contains(method)) {
      return dispatch(msg, null);
    }
    ObjectMap response(ObjectMap data) => {
      'jsonrpc': '2.0',
      'id': id,
      'result': data,
    };
    ObjectMap answer(ObjectMap data) => response({
      'isError': false,
      'content': [
        {'type': 'text', 'text': jsonEncode(data)},
      ],
    });
    ObjectMap deny(String reason) => response({
      'isError': true,
      'content': [
        {'type': 'text', 'text': reason},
      ],
    });
    ObjectMap invalid() => {
      'jsonrpc': '2.0',
      'id': id,
      'error': {'code': -32602, 'message': 'Unknown tool or invalid arguments'},
    };
    if (!active() || !known(session)) return deny('Inactive session.');
    if (method == 'tools/list') return response({'tools': schemas()});
    final tool = params['name'],
        raw = params['arguments'] ?? <String, dynamic>{};
    if (tool is! String || raw is! ObjectMap) return invalid();
    final args = ObjectMap.from(raw);
    final current = selected(session);
    if (tool == list) {
      if (args.isNotEmpty) return invalid();
      return answer({
        'selectedProjectId': current,
        'projects': [
          for (final e in allowed.entries)
            {'projectId': e.key, 'title': e.value},
        ],
      });
    }
    final explicit = args.containsKey('projectId');
    final target = explicit ? args.remove('projectId') : current;
    if (target is! String || !allowed.containsKey(target)) {
      return deny('Workspace not shared.');
    }
    if (tool == counts) {
      if (explicit || args.isNotEmpty) return invalid();
      final results = <ObjectMap>[];
      final totals = <String, int?>{};
      var complete = true;
      for (final scope in allowed.keys) {
        if (!active() || !known(session)) return deny('Inactive session.');
        final label = {'projectId': scope, 'workspace': allowed[scope]};
        try {
          final view = await read(scope, 'ucloud_jobs');
          final values = view.jobCounts;
          results.add({
            ...label,
            ...values,
            'updatedAt': view.updated.toUtc().toIso8601String(),
          });
          for (final entry in values.entries) {
            totals.update(
              entry.key,
              (n) => n == null || entry.value == null
                  ? null
                  : n + (entry.value as int),
              ifAbsent: () => entry.value,
            );
          }
        } catch (_) {
          complete = false;
          results.add({...label, 'error': 'Unavailable'});
        }
      }
      if (!active() || !known(session)) return deny('Inactive session.');
      return answer({
        'complete': complete,
        'totals': complete ? totals : null,
        'workspaces': results,
      });
    }
    final context = {'projectId': target, 'workspace': allowed[target]};
    if (tool == select) {
      if (!explicit || args.isNotEmpty) return invalid();
      if (session == null) {
        return deny(
          'Send the Mcp-Session-Id from initialize or pass projectId on each call.',
        );
      }
      _sessions[session] = target;
      return answer(context);
    }
    final jobs = _jobs(target);
    try {
      if (tool == brief || tool == draft) {
        if (!explicit || grantBrief == null || draftGrant == null) {
          return invalid();
        }
        if (tool == brief) {
          if (args.isNotEmpty) return invalid();
          final result = await grantBrief!(target);
          return active() && known(session)
              ? answer({...context, ...result})
              : deny('Inactive session.');
        }
        if (args.containsKey('requestId') ||
            !jobs.valid(AgentJobs.apply, {...args, 'requestId': 'draft'})) {
          return invalid();
        }
        final state = await draftGrant!(target, args);
        return active() && known(session)
            ? answer({...context, ...state})
            : deny('Inactive session.');
      }
      if (tool == capacity) {
        if (!AgentJobs.text(args['gpuType']) ||
            !['nodes', 'gpusPerNode'].every(
              (k) => args[k] is int && args[k] > 0 && args[k] <= 1000000,
            ) ||
            args.keys.any(
              (k) => !{
                'gpuType',
                'gpusPerNode',
                'nodes',
                'provider',
                'mig',
              }.contains(k),
            ) ||
            args.containsKey('provider') && !AgentJobs.text(args['provider']) ||
            args.containsKey('mig') && args['mig'] is! bool) {
          return invalid();
        }
        final result = await availability(target, args);
        return active() && known(session)
            ? answer({...result, ...context})
            : deny('Inactive session.');
      }
      if (AgentView.tools.containsKey(tool)) {
        if (args.isNotEmpty) return invalid();
      } else if (!jobs.tools.containsKey(tool) || !jobs.valid(tool, args)) {
        return invalid();
      }
      if (tool == AgentJobs.forms) {
        final forms = await grantForms!(target);
        return active() && known(session)
            ? answer({...context, 'givers': forms})
            : deny('Inactive session.');
      }
      final ticket = args['requestId'];
      bool conflict() =>
          ticket != null &&
          _tickets.containsKey(ticket) &&
          _tickets[ticket] != target;
      if (conflict()) return deny('Request belongs to a different workspace.');
      if (tool == AgentJobs.catalog) {
        jobs.publishMachines(await machines(target));
      }
      final view = await read(target, tool);
      if (!active() || !known(session)) return deny('Inactive session.');
      if (conflict()) return deny('Request belongs to a different workspace.');
      final result = AgentView.tools.containsKey(tool)
          ? view.read(tool, details: jobs.details)
          : jobs.call(tool, args, view);
      if (ticket != null) _tickets[ticket] = target;
      return answer({...result, ...context});
    } on FormatException {
      return invalid();
    } on StateError catch (e) {
      return deny(e.message);
    } catch (_) {
      return deny('Workspace data unavailable. Refresh or check access.');
    }
  }
}
