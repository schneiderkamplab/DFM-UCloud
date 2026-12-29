part of 'agent.dart';

extension _AgentSchemas on AgentProjects {
  List<ObjectMap> _schemas() {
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
      'description': 'Use the exact workspace ID from ucloud_projects. Only optional fields default to the selected workspace.',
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
        'readOnlyHint':
            name != AgentProjects.select &&
            name != AgentProjects.draft &&
            name != AgentProjects.editAlert,
        'destructiveHint': false,
        'openWorldHint': false,
      },
    };
    const count = {'type': 'integer', 'minimum': 1, 'maximum': 1000000};
    final projects = {
      'type': 'array',
      'items': project,
      'minItems': 1,
      'uniqueItems': true,
    };
    return [
      schema(
        AgentProjects.allJobs,
        'List active job IDs, applications, owners and workspaces across ALL shared workspaces. For my running jobs use mine=true and state=RUNNING. Empty workspaces omitted. Optional projectIds restricts scope.',
        {
          'mine': {'type': 'boolean'},
          'state': {
            'type': 'string',
            'enum': ['RUNNING', 'IN_QUEUE'],
          },
          'projectIds': projects,
        },
        [],
      ),
      schema(
        AgentProjects.counts,
        'Count running and queued jobs across ALL approved workspaces by default, including mine. Optional projectIds limits the scope for comparisons and retries. Returns totals and each workspace separately. Null means unknown.',
        {'projectIds': projects},
        [],
      ),
      schema(
        AgentProjects.list,
        'List shared workspaces and the selected project.',
        {},
        [],
      ),
      schema(
        AgentProjects.select,
        'Select an approved project for this MCP session independently of the dashboard.',
        {'projectId': project},
        ['projectId'],
      ),
      schema(
        AgentProjects.capacity,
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
      if (rules != null) ...[
        schema(
          AgentProjects.alerts,
          'Read this device’s local threshold alerts and system alert status in a workspace.',
          {'projectId': project},
          ['projectId'],
        ),
        schema(
          AgentProjects.editAlert,
          'Propose a local alert change for user confirmation. Save without id creates (metric and below required). To edit or delete use the existing id. Percent 0–100, time minutes, decimal GB. Never retry.',
          {
            'projectId': project,
            'action': {
              'type': 'string',
              'enum': ['save', 'delete'],
            },
            'id': _string,
            'metric': {
              'type': 'string',
              'enum': [
                'jobMinutes',
                'jobPercent',
                'storageGB',
                'storagePercent',
                'allocationPercent',
              ],
            },
            'below': {'type': 'number', 'exclusiveMinimum': 0},
            'enabled': {'type': 'boolean'},
          },
          ['projectId', 'action'],
        ),
      ],
      if (checkMount != null)
        schema(
          AgentProjects.storage,
          'Check a user-provided UCloud mount path for a proposed job. projectId pays for compute. sourceProjectId owns the drive. No copy, permission change or launch. Cross-workspace mounts require manual setup in the editor.',
          {
            'projectId': project,
            'sourceProjectId': project,
            'provider': _string,
            'path': {'type': 'string', 'maxLength': 1024},
            'readOnly': {'type': 'boolean'},
          },
          ['projectId', 'sourceProjectId', 'provider', 'path', 'readOnly'],
        ),
      if (inspectData != null)
        schema(
          AgentProjects.inspect,
          'Use section past for finished jobs, notices for incidents, gpu with string jobId and optional hours (0 < hours <= 1, default 1) for recorded utilization, balances for trends, prices for estimates. For prices use hours, nodes, copies and optional outputPaths to check duplicates, or jobId and until to quote an extension. No writes. Unknowns are not zeros.',
          {
            'projectId': project,
            'section': {
              'type': 'string',
              'enum': ['past', 'notices', 'gpu', 'balances', 'prices'],
            },
            'hours': {'type': 'number', 'exclusiveMinimum': 0},
            'copies': count,
            'outputPaths': {'type': 'array', 'maxItems': 100, 'items': _string},
            'until': {
              'type': 'string',
              'description': 'Alternative to hours for prices. Supply jobId and an ISO timestamp with UTC offset to estimate an extension.',
            },
            'nodes': count,
            'jobId': _string,
          },
          ['projectId', 'section'],
        ),
      if (grantBrief != null && draftGrant != null) ...[
        if (renewalBrief != null)
          schema(
            AgentProjects.renew,
            'Draft an editable renewal for an existing project. Automatically match the last approved grant, current quotas, expiry and provider terms. Never submits.',
            {'projectId': project},
            ['projectId'],
          ),
        schema(
          AgentProjects.brief,
          'Read outgoing application examples and eligible forms for one approved workspace. Ask clarifying questions and wait for the user before drafting.',
          {'projectId': project},
          ['projectId'],
        ),
        schema(
          AgentProjects.draft,
          'Open an editable draft. The user can save locally or explicitly review and confirm submission. Never retry. Use the giverId, revision, answer indices and resource keys from ucloud_grant_brief. Amounts in display units.',
          {
            ...defaults.schema(AgentJobs.apply)['inputSchema']['properties']
                as ObjectMap,
            'projectId': project,
            'start': {
              'type': 'string',
              'description': 'Optional ISO UTC allocation start date.',
            },
          }..remove('requestId'),
          ['projectId', 'giverId', 'revision', 'months', 'answers', 'amounts'],
        ),
      ],
      ...tools.cast<ObjectMap>(),
    ];
  }
}
