part of 'chat_engine.dart';

extension _GrantContext on ChatEngine {
  void _clearGrant() {
    _reviewedBrief = null;
    _grantEvidence = [];
    _grantUser = null;
  }

  // Keep the real brief call and selected examples across clarifications.
  // Question titles and resource keys already appear in the draft schema.
  List<Json> _grantTrace(List<Json> trace, Json reviewed) {
    final id = reviewed['callId'];
    bool matches(Json c) =>
        c['id'] == id && c['function']['name'] == AgentProjects.brief;
    final index = trace.lastIndexWhere(
      (m) => m['role'] == 'assistant' && rows(m['tool_calls']).any(matches),
    );
    final call = rows(trace[index]['tool_calls']).firstWhere(matches);
    final result = trace
        .skip(index + 1)
        .firstWhere((m) => m['role'] == 'tool' && m['tool_call_id'] == id);
    final content = result['content'] as String;
    if (!content.startsWith('{')) return [];
    final data = jsonDecode(content) as Json;
    return [
      {
        'role': 'assistant',
        'content': '',
        'tool_calls': [call],
      },
      {
        ...result,
        'content': jsonEncode({
          for (final key in [
            'projectId',
            'workspace',
            'previousApplications',
            'historyLimited',
          ])
            if (data.containsKey(key)) key: data[key],
          'givers': [
            for (final g in rows(data['givers']))
              {
                for (final key in ['giverId', 'title', 'revision']) key: g[key],
              },
          ],
        }),
      },
    ];
  }

  Json _draftSchema(Json schema) {
    final givers = rows(_reviewedBrief!['givers']);
    final properties = schema['properties'] as Json;
    return {
      ...schema,
      'properties': {
        ...properties,
        'projectId': {
          'type': 'string',
          'enum': [_clarifiedProject],
        },
        if (givers.length == 1 && givers.single['revision'] is int)
          'revision': {
            'type': 'integer',
            'description': 'Use revision ${givers.single["revision"]}',
          },
        'giverId': {
          'type': 'string',
          'enum': [for (final g in givers) g['giverId']],
        },
        'answers': {
          'type': 'object',
          'additionalProperties': false,
          'properties': {
            for (final g in givers)
              for (final q in rows(g['questions']))
                '${q['index']}': {
                  'type': 'string',
                  'description': clean(
                    [
                      q['title'],
                      if (q['optional'] == true) '(optional)',
                      if (q['maxLength'] is int && q['maxLength'] > 0)
                        '(max ${q['maxLength']} characters)',
                      if (q['description'] != q['title']) q['description'],
                    ].whereType<String>().join(' '),
                  ),
                },
          },
        },
        'amounts': {
          'type': 'object',
          'additionalProperties': false,
          'properties': {
            for (final g in givers)
              for (final r in rows(g['resources']))
                r['resourceKey'] as String: {
                  'type': 'number',
                  'description': clean('${r['unit']}'),
                },
          },
        },
      },
    };
  }
}
