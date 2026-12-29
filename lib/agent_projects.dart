part of 'agent.dart';

const personalId = 'personal';
String? projectScope(String id) => id == personalId ? null : id;

class AgentProjects {
  static const alerts = 'ucloud_alert_rules',
      editAlert = 'ucloud_change_alert',
      inspect = 'ucloud_inspect',
      storage = 'ucloud_check_mount',
      brief = 'ucloud_grant_brief',
      renew = 'ucloud_draft_renewal',
      draft = 'ucloud_draft_application',
      counts = 'ucloud_job_counts',
      allJobs = 'ucloud_all_jobs',
      list = 'ucloud_projects',
      select = 'ucloud_select_project',
      capacity = 'ucloud_machine_availability';
  final Future<ObjectMap> Function(String id, ObjectMap args)? checkMount;
  final Future<ObjectMap> Function(String id)? grantBrief, renewalBrief;
  final Future<ObjectMap> Function(String id, ObjectMap args)? draftGrant;
  final Future<ObjectMap> Function(
    String id,
    ObjectMap args,
    bool Function() active,
  )?
  rules;
  final Future<ObjectMap> Function(String id, ObjectMap args)? inspectData;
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
    this.checkMount,
    this.rules,
    this.inspectData,
    this.grantForms,
    this.grantBrief,
    this.renewalBrief,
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

  static bool validQuote(ObjectMap args) {
    if (args.containsKey('until') || args.containsKey('jobId')) {
      final until = args['until'];
      return args.length == 3 &&
          AgentJobs.text(args['jobId']) &&
          until is String &&
          RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(until) &&
          DateTime.tryParse(until) != null;
    }
    final paths = args['outputPaths'];
    final copies = args['copies'] ?? 1;
    final hours = args['hours'], nodes = args['nodes'] ?? 1;
    return hours is num &&
        hours > 0 &&
        hours <= 87600 &&
        nodes is int &&
        nodes > 0 &&
        nodes <= 1000000 &&
        copies is int &&
        copies > 0 &&
        copies <= 1000000 &&
        (paths == null ||
            paths is List &&
                paths.length <= 100 &&
                paths.length == copies &&
                paths.every(AgentJobs.text));
  }

  List<ObjectMap> schemas() => _schemas();

  // Session-only metadata. Do not retain arguments, replies, or user text.
  final activity = <({DateTime time, String tool, String workspace})>[];
  // An omitted filter means all approved projects. An explicit empty or
  // malformed filter must never expand to that default.
  List<String>? aggregateScope(ObjectMap args) {
    if (args.containsKey('projectId')) return null;
    if (!args.containsKey('projectIds')) {
      return allowed.isEmpty ? null : allowed.keys.toList();
    }
    final ids = args['projectIds'];
    if (ids is! List ||
        ids.isEmpty ||
        ids.length > allowed.length ||
        ids.toSet().length != ids.length ||
        !ids.every(allowed.containsKey)) {
      return null;
    }
    return ids.cast<String>();
  }

  Future<ObjectMap?> handle(
    ObjectMap msg,
    String? session,
    bool Function() active, {
    void Function(String, AgentView)? onLocalJobs,
  }) async {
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
    if (schemas().any((s) => s['name'] == tool)) {
      final target = args['projectId'] ?? current;
      activity.insert(0, (
        time: DateTime.now(),
        tool: tool,
        workspace: tool == counts || tool == allJobs || tool == list
            ? 'Shared workspaces'
            : allowed[target] ?? 'Outside shared workspaces',
      ));
      if (activity.length > 50) activity.removeLast();
    }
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
    if (tool == counts || tool == allJobs) {
      final listing = tool == allJobs;
      final mine = listing && args.containsKey('mine')
          ? args.remove('mine')
          : false;
      if (listing && args.containsKey('state') && args['state'] == null) {
        return invalid();
      }
      final state = listing ? args.remove('state') : null;
      if (mine is! bool ||
          (state != null && !const ['RUNNING', 'IN_QUEUE'].contains(state))) {
        return invalid();
      }
      final subset = aggregateScope(args);
      if (explicit ||
          args.keys.any((k) => k != 'projectIds') ||
          subset == null) {
        return invalid();
      }
      final results = <ObjectMap>[];
      final totals = <String, int?>{};
      var complete = true;
      for (final scope in subset) {
        if (!active() || !known(session)) return deny('Inactive session.');
        final label = {'projectId': scope, 'workspace': allowed[scope]};
        try {
          final view = await read(scope, 'ucloud_jobs');
          if (listing) {
            final jobs = (view.read('ucloud_jobs')['jobs'] as List)
                .where(
                  (j) =>
                      (!mine || j['mine'] == true) &&
                      (state == null || j['state'] == state),
                )
                .toList();
            if (jobs.isNotEmpty) {
              onLocalJobs?.call(scope, view);
              results.add({...label, 'jobs': jobs});
            }
            continue;
          }
          final values = view.jobCounts;
          results.add({
            ...label,
            ...values,
            if (defaults.details) ...{
              'endingWithinHour': view.jobs.where((j) {
                final s = j['status'];
                final expiry = s?['expiresAt'];
                return s?['state'] == 'RUNNING' &&
                    expiry is int &&
                    expiry > view.updated.millisecondsSinceEpoch &&
                    expiry <= view.updated.millisecondsSinceEpoch + 3600000;
              }).length,
              'unknownExpiry': view.jobs
                  .where(
                    (j) =>
                        j['status']?['state'] == 'RUNNING' &&
                        j['status']?['expiresAt'] is! int,
                  )
                  .length,
            },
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
          results.add({
            ...label,
            'error': 'Unavailable',
            'attemptedAt': DateTime.now().toUtc().toIso8601String(),
          });
        }
      }
      if (!active() || !known(session)) return deny('Inactive session.');
      return answer({
        'complete': complete,
        if (!listing) 'totals': complete ? totals : null,
        if (listing) 'workspacesChecked': subset.length,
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
      if (tool == storage) {
        if (!explicit ||
            checkMount == null ||
            args.length != 4 ||
            !allowed.containsKey(args['sourceProjectId']) ||
            args['readOnly'] is! bool ||
            !AgentJobs.text(args['provider']) ||
            args['path'] is! String ||
            args['path'].length > 1024) {
          return invalid();
        }
        final result = await checkMount!(target, args);
        return active() && known(session)
            ? answer({...context, ...result})
            : deny('Inactive session.');
      }
      if (tool == alerts || tool == editAlert || tool == inspect) {
        if (!explicit) return invalid();
        bool live() => active() && known(session);
        if (tool == inspect) {
          if (inspectData == null) return invalid();
          final window = args.containsKey('hours') ? args['hours'] : 1;
          if (![
                'past',
                'notices',
                'gpu',
                'balances',
                'prices',
              ].contains(args['section']) ||
              args.keys.any(
                (k) => !{
                  'section',
                  if (args['section'] == 'gpu') ...['jobId', 'hours'],
                  if (args['section'] == 'prices') ...[
                    'hours',
                    'nodes',
                    'jobId',
                    'until',
                    'copies',
                    'outputPaths',
                  ],
                }.contains(k),
              ) ||
              args['section'] == 'gpu' &&
                  (!AgentJobs.text(args['jobId']) ||
                      window is! num ||
                      !window.isFinite ||
                      window <= 0 ||
                      window > 1) ||
              args['section'] == 'prices' && !validQuote(args)) {
            return deny(
              'Use projectId and section. For past, notices or balances omit other fields. For gpu use jobId as a string and optionally hours greater than zero and at most one. For prices use positive hours or a string jobId and until with UTC offset.',
            );
          }
          final result = await inspectData!(target, args);
          return live()
              ? answer({
                  ...context,
                  ...result,
                  'section': args['section'],
                  'checkedAt': DateTime.now().toUtc().toIso8601String(),
                })
              : deny('Inactive session.');
        }
        if (rules == null ||
            (tool == alerts ? args.isNotEmpty : !args.containsKey('action'))) {
          return invalid();
        }
        final result = await rules!(target, args, live);
        return live()
            ? answer({...context, ...result})
            : deny('Inactive session.');
      }
      if (tool == brief || tool == draft || tool == renew) {
        if (!explicit || grantBrief == null || draftGrant == null) {
          return invalid();
        }
        if (tool != draft) {
          final lookup = tool == renew ? renewalBrief : grantBrief;
          if (args.isNotEmpty || lookup == null) return invalid();
          final result = await lookup(target);
          return active() && known(session)
              ? answer({...context, ...result})
              : deny('Inactive session.');
        }
        final start = args.remove('start');
        if (start != null) {
          final date = start is String ? DateTime.tryParse(start) : null;
          final now = DateTime.now().toUtc();
          if (date == null ||
              !date.isUtc ||
              date.isBefore(DateTime.utc(now.year, now.month)) ||
              date.year > 9997 ||
              date != DateTime.utc(date.year, date.month, date.day)) {
            return deny(
              'Choose a UTC start date at midnight, this month or later.',
            );
          }
        }
        final amounts = args['amounts'];
        if (amounts is ObjectMap) {
          args['amounts'] = Map<String, dynamic>.of(amounts)
            ..removeWhere((_, value) => value == 0);
        }
        if (args.containsKey('requestId') ||
            !jobs.valid(AgentJobs.apply, {...args, 'requestId': 'draft'})) {
          return invalid();
        }
        final state = await draftGrant!(target, {...args, 'start': ?start});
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
      if (tool == 'ucloud_jobs') onLocalJobs?.call(target, view);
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
