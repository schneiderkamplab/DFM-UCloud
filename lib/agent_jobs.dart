part of 'agent.dart';

const _string = {'type': 'string', 'minLength': 1, 'maxLength': 160};
const _launchFields = {
  'requestId': {
    ..._string,
    'description': 'Unique per proposal. Reuse only to check the same request.',
  },
  'name': _string,
  'nodes': {'type': 'integer', 'minimum': 1},
  'hours': {'type': 'integer', 'minimum': 0},
  'minutes': {'type': 'integer', 'minimum': 0, 'maximum': 59},
  'ssh': {'type': 'boolean'},
  'product': {
    'type': 'object',
    'required': ['provider', 'category', 'id'],
    'properties': {'provider': _string, 'category': _string, 'id': _string},
    'additionalProperties': false,
  },
  'parameters': {
    'type': 'object',
    'description': 'App field names with plain text, numeric or boolean values. File inputs take absolute UCloud paths. Do not send secrets.',
    'additionalProperties': {
      'type': ['string', 'number', 'boolean'],
    },
  },
};

class JobRequest {
  final ObjectMap arguments;
  final String tool;
  String state = 'pending_review';
  String? jobId;
  JobRequest(this.tool, this.arguments);
  ObjectMap get result => {
    'requestId': arguments['requestId'],
    'state': state,
    'jobId': ?jobId,
  };
}

// Returning a ticket avoids keeping an HTTP request open during user review.
typedef OpenJobReview = Future<String?>? Function(JobRequest request);

class AgentJobs {
  final bool details;
  final bool catalogVisible;
  final OpenJobReview? open;
  List<ObjectMap>? machines;
  void publishMachines(List<ObjectMap> products) {
    machines = [
      for (final p in products)
        {
          'product': {
            'provider': _scalar(p['category']['provider']),
            'category': _scalar(p['category']['name']),
            'id': _scalar(p['name']),
          },
          ..._pick(p, ['cpu', 'gpu', 'gpuModel', 'memoryInGigs']),
          if (p['fraction'] is Map)
            'fraction': _pick(p['fraction'], ['numerator', 'denominator']),
        },
    ];
  }

  final _requests = <String, JobRequest>{};
  AgentJobs({this.details = false, this.open, this.catalogVisible = false});

  static const detail = 'ucloud_job_details',
      catalog = 'ucloud_machines',
      start = 'ucloud_start_job',
      clone = 'ucloud_clone_job',
      status = 'ucloud_request_status';
  Map<String, String> get tools => {
    if (details) detail: 'Read active job metadata, machine, timing, application ports, SSH endpoint, assigned IPs and firewall rules by jobId.',
    if (catalogVisible || open != null) catalog: 'List workspace machine products and per-node hardware in the selected project. Pass a product object to start or clone. Availability is checked in the app.',
    if (open != null) ...{
      start: 'Open an editable launch in the Mac app. Requires local confirmation before submission. Specify an exact app ID. Poll ucloud_request_status.',
      clone: 'Open an editable clone of a visible job. Omitted settings inherit from the source except exclusive resources. Requires local confirmation. Poll ucloud_request_status.',
      status: 'Read a launch or clone request by requestId. Only submitted with a jobId indicates success.',
    },
  };
  ObjectMap schema(String tool) {
    final write = tool == start || tool == clone;
    final properties = {
      if (write) ..._launchFields,
      if (tool == detail || tool == clone) 'jobId': _string,
      if (tool == start) ...{'application': _string, 'version': _string},
      if (tool == status) 'requestId': _string,
    };
    return {
      'name': tool,
      'description': tools[tool],
      'inputSchema': {
        'type': 'object',
        'properties': properties,
        'required': [
          if (tool != detail && tool != catalog) 'requestId',
          if (tool == start) 'application',
          if (tool == detail || tool == clone) 'jobId',
        ],
        'additionalProperties': false,
      },
      'annotations': {
        'readOnlyHint': !write,
        'openWorldHint': write,
        'destructiveHint': false,
        'idempotentHint': true,
      },
    };
  }

  static bool text(dynamic v) =>
      v is String &&
      v.trim().isNotEmpty &&
      v.length <= 160 &&
      !RegExp(r'[\x00-\x1f\x7f]').hasMatch(v);
  bool valid(String tool, ObjectMap args) {
    final input = schema(tool)['inputSchema'];
    if (!(input['required'] as List).every((k) => args.containsKey(k))) {
      return false;
    }
    for (final e in args.entries) {
      if (!input['properties'].containsKey(e.key)) return false;
      final v = e.value;
      final ok = switch (e.key) {
        'nodes' => v is int && v > 0,
        'hours' => v is int && v >= 0,
        'minutes' => v is int && v >= 0 && v < 60,
        'ssh' => v is bool,
        'product' =>
          v is ObjectMap &&
              v.length == 3 &&
              ['provider', 'category', 'id'].every((k) => text(v[k])),
        'parameters' =>
          v is ObjectMap &&
              v.length <= 100 &&
              v.entries.every(
                (e) =>
                    text(e.key) &&
                    (e.value is String ||
                        e.value is bool ||
                        e.value is num && e.value.isFinite),
              ),
        'application' || 'version' => text(v) && !v.contains(':'),
        _ => text(v),
      };
      if (!ok) return false;
    }
    return true;
  }

  ObjectMap call(String tool, ObjectMap args, AgentView? view) {
    if (!tools.containsKey(tool) || !valid(tool, args)) {
      throw const FormatException();
    }
    final requestId = args['requestId'];
    final previous = _requests[requestId];
    if (previous != null) {
      if (tool != status &&
          (tool != previous.tool ||
              jsonEncode(args) != jsonEncode(previous.arguments))) {
        throw const FormatException();
      }
      return previous.result;
    }
    if (tool == status) throw StateError('Unknown request in this session.');
    if (view == null) throw StateError('Refresh the dashboard first.');
    if (tool == catalog) {
      if (machines == null) {
        throw StateError(
          'Machine catalog unavailable. Choose a machine in the app.',
        );
      }
      return {
        'workspace': view.workspace,
        'demo': view.demo,
        'machines': machines,
      };
    }
    final id = args['jobId'];
    if (id != null && !view.jobs.any((job) => job['id'] == id)) {
      throw StateError('Job is outside the visible workspace snapshot.');
    }
    if (tool == detail) {
      final job = view.jobs.firstWhere((j) => j['id'] == id);
      return {
        'workspace': view.workspace,
        'demo': view.demo,
        'updatedAt': view.updated.toUtc().toIso8601String(),
        ..._details(job),
        'connections': view.connections[id],
      };
    }
    if (_requests.values.any(
      (r) => r.state == 'pending_review' || r.state == 'submitting',
    )) {
      throw StateError('Another review is in progress.');
    }
    final request = JobRequest(tool, args);
    final future = open!(request);
    if (future == null) {
      throw StateError('Return to the workspace dashboard and try again.');
    }
    _requests[requestId] = request;
    unawaited(_finish(request, future));
    return request.result;
  }

  Future<void> _finish(JobRequest request, Future<String?> future) async {
    try {
      final id = await future;
      request.jobId = id;
      request.state = id != null
          ? 'submitted'
          : request.state == 'pending_review'
          ? 'cancelled'
          : 'outcome_unknown';
    } catch (_) {
      request.state = 'outcome_unknown';
    }
  }
}

ObjectMap _pick(dynamic data, List<String> keys) => {
  if (data is Map)
    for (final k in keys) k: ?_scalar(data[k]),
};
ObjectMap _details(ObjectMap job) {
  final spec = job['specification'], status = job['status'];
  return {
    ..._pick(job, ['id', 'createdAt']),
    ..._pick(status, ['state', 'startedAt', 'expiresAt']),
    ..._pick(spec, ['name', 'replicas']),
    'sshEnabled': spec?['sshEnabled'] == true,
    'application': _pick(spec?['application'], ['name', 'version']),
    'product': _pick(spec?['product'], ['provider', 'category', 'id']),
    'perNode': _pick(status?['resolvedProduct'], [
      'cpu',
      'cpuModel',
      'gpu',
      'gpuModel',
      'memoryInGigs',
    ]),
    'timeAllocation': _pick(spec?['timeAllocation'], [
      'hours',
      'minutes',
      'seconds',
    ]),
  };
}
