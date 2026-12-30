import 'package:ucloud_app/cloud.dart';

/// One account with a personal scope and 17 projects. Keep the clock and
/// generated IDs stable across requests while returning fresh response maps.
class ResearchFixture extends Preview {
  ResearchFixture({DateTime? now}) : today = (now ?? DateTime.now()).toUtc();
  final DateTime today;
  int day(int offset) =>
      today.add(Duration(days: offset)).millisecondsSinceEpoch;
  final pages = <(String, String?, int)>[];
  final writes = <(String, String?, Json)>[];
  bool removedGroup = false;

  static const projects = <String, (String, String)>{
    'nlp': ('Language lab', 'PI'),
    'vision': ('Imaging', 'USER'),
    'shared': ('Imaging', 'ADMIN'),
    'empty': ('New collaboration', 'PI'),
    'archive': ('Archive', 'USER'),
    'ai': ('Clinical language models', 'ADMIN'),
    'field': ('Øresund field study', 'PI'),
    'dna': ('Sequence analysis', 'USER'),
    'geo': ('Geophysics', 'USER'),
    'simulation': ('Simulation', 'ADMIN'),
    'graduate': ('Graduate projects', 'USER'),
    'teaching': ('Teaching', 'PI'),
    'climate': ('Climate data', 'USER'),
    'storage': ('Shared data archive', 'ADMIN'),
    'spectra': ('Spectroscopy', 'USER'),
    'robot': ('Robotics', 'ADMIN'),
    'lab': ('Multi-site collaboration with a long workspace name', 'PI'),
  };

  Json _project(String id) {
    final (title, role) = projects[id]!;
    return {
      'id': id,
      'specification': {
        'title': title,
        if (id == 'graduate') 'parent': 'teaching',
      },
      'status': {
        'myRole': role,
        'members': <Json>[
          {'username': user, 'role': role},
          if (role != 'PI') {'username': 'lead', 'role': 'PI'},
        ],
        'groups': <Json>[
          if (!removedGroup)
            {
              'id': '$id-team',
              'specification': {'project': id, 'title': 'Analysts'},
            },
        ],
      },
    };
  }

  Json _page(
    String path,
    String? project,
    Map<String, String> query,
    List<Json> items,
    int size,
  ) {
    final start = int.parse(query['next'] ?? '0');
    pages.add((path, project, start));
    return {
      'items': items.skip(start).take(size).toList(),
      if (start + size < items.length) 'next': '${start + size}',
    };
  }

  Json _category(String name, String provider) {
    final compute = name == 'CPU' || name == 'GPU';
    return {
      'name': name,
      'provider': provider,
      'productType': compute
          ? 'COMPUTE'
          : name == 'AI'
          ? 'INFERENCE'
          : 'STORAGE',
      'accountingFrequency': compute ? 'PERIODIC_MINUTE' : 'ONCE',
      'accountingUnit': {
        'name': compute
            ? name
            : name == 'AI'
            ? 'Credits'
            : 'GB',
        'displayFrequencySuffix': compute,
        'floatingPoint': name == 'AI',
      },
    };
  }

  List<Json> _wallets(String? scope) {
    final key = scope ?? 'personal';
    Json period(int number, int start, int? end, int quota) => {
      'grantedIn': '$key-$number',
      'startDate': day(start),
      if (end != null) 'endDate': day(end),
      'quota': quota,
    };
    Json wallet(
      String name,
      String provider,
      int? quota,
      int used,
      List<Json> periods,
    ) => {
      'paysFor': _category(name, provider),
      'activeQuota': quota,
      'activeUsage': used,
      'allocationGroups': [
        {
          'parent': {'projectTitle': 'Research computing'},
          'group': {'allocations': periods},
        },
      ],
    };
    if (scope == 'empty') return [];
    if (scope == 'archive') {
      return [
        wallet('Archive', 'west', 0, 0, [period(1, -500, -30, 200)]),
      ];
    }
    if (scope == 'storage') return [wallet('Storage', 'west', null, 70, [])];
    if (scope == 'ai') {
      return [
        wallet('AI', 'east', 12500000, 8750000, [period(2, -60, 14, 12500000)]),
      ];
    }
    if (scope == 'nlp') {
      return [
        wallet('GPU', 'north', 9000, 8550, [
          period(1, -500, -60, 3000),
          period(2, -60, 15, 6000),
          period(3, -20, 45, 3000),
          period(4, 45, 95, 9000),
        ]),
        wallet('GPU', 'south', 6000, 6000, [period(2, -60, null, 6000)]),
        wallet('Storage', 'north', 800, 4, [period(3, -20, 45, 800)]),
      ];
    }
    final quota = scope == null
        ? 600
        : 1200 * (projects.keys.toList().indexOf(scope) + 1);
    return [
      wallet('CPU', 'north', quota, quota ~/ 2, [period(2, -60, 15, quota)]),
    ];
  }

  List<Json> _history(String? scope) {
    if (scope == 'empty' || scope == 'storage') return [];
    final key = scope ?? 'personal';
    final wallets = _wallets(scope);
    return [
      for (final (n, status, offset) in [
        (6, 'IN_PROGRESS', -1),
        (5, 'REJECTED', -5),
        (4, 'APPROVED', -10),
        (3, 'APPROVED', -21),
        (2, 'APPROVED', -61),
        (1, 'APPROVED', -501),
      ])
        _application(scope, key, n, status, offset, wallets),
    ];
  }

  Json _application(
    String? scope,
    String key,
    int n,
    String status,
    int offset,
    List<Json> wallets,
  ) {
    final id = '$key-$n';
    final requests = <Json>[];
    for (final w in wallets) {
      final c = w['paysFor'];
      for (final a in rows(
        w['allocationGroups'].first['group']['allocations'],
      )) {
        if (a['grantedIn'] != id) continue;
        requests.add({
          'provider': c['provider'],
          'category': c['name'],
          'grantGiver': 'demo-fund',
          'balanceRequested': a['quota'],
          'period': {'start': a['startDate'], 'end': a['endDate']},
        });
      }
    }
    if (requests.isEmpty) {
      final c = wallets.first['paysFor'];
      requests.add({
        'provider': c['provider'],
        'category': c['name'],
        'grantGiver': 'demo-fund',
        'balanceRequested': 1200,
      });
    }
    Json revision(int rev) => {
      'revisionNumber': rev,
      'createdAt': day(offset + rev - 2),
      'updatedBy': user,
      'document': {
        'recipient': scope == null
            ? {'type': 'personalWorkspace', 'username': user}
            : {'type': 'existingProject', 'id': scope},
        'allocationPeriod':
            requests.first['period'] ??
            {'start': day(offset + 1), 'end': day(offset + 91)},
        'allocationRequests': requests,
        'form': {
          'text': rev == 1 ? 'Pilot work for $id' : 'Extended analysis for $id',
          'answerForms': [
            {
              'allocatorId': 'demo-fund',
              'answerFields': [
                {
                  'field': {'title': 'Research purpose'},
                  'answer': 'Study $key phase $n',
                },
              ],
            },
          ],
        },
      },
    };
    return {
      'id': id,
      'projectId': scope,
      'createdBy': user,
      'updatedAt': day(offset),
      'status': {
        'overallState': status,
        'revisions': [revision(1)],
        'comments': [
          {'username': 'reviewer', 'comment': 'Review of $id'},
        ],
      },
      'currentRevision': revision(2),
    };
  }

  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (project != null && !projects.containsKey(project)) {
      throw Problem('Unknown fixture project');
    }
    if (body != null && path != 'grants/v2/retrieveGrantGivers') {
      writes.add((path, project, body));
      if (path == 'projects/v2/updateInviteLink') return {};
      throw StateError('Unexpected fixture write to $path');
    }
    switch (path) {
      case 'projects/v2/browse':
        return _page(
          path,
          project,
          query,
          projects.keys.map(_project).toList(),
          5,
        );
      case 'projects/v2/retrieve':
        return _project(project!);
      case 'projects/v2/browseInvites':
        return {'items': <Json>[]};
      case 'projects/v2/browseLink':
        return {
          'items': <Json>[
            {
              'token': 'fixture',
              'roleAssignment': 'USER',
              'groupAssignment': <String>[],
              'expires': day(10),
            },
          ],
        };
      case 'accounting/v2/browseWallets':
        return _page(path, project, query, _wallets(project), 2);
      case 'grants/v2/browse':
        return _page(path, project, query, _history(project), 2);
      case 'grants/v2/retrieve':
        return _history(project).singleWhere((v) => v['id'] == query['id']);
      case 'grants/v2/retrieveGrantGivers':
        final reply = await super.request(path, project: project, body: body);
        reply['grantGivers'].first['categories'] = [
          for (final w in _wallets(project)) w['paysFor'],
        ];
        return reply;
      case 'jobs/browse':
        final state = query['filterState'];
        final job = state == 'RUNNING' ? 'Training' : 'Waiting';
        return {
          'items': <Json>[
            if (project != null &&
                !['empty', 'archive', 'storage'].contains(project) &&
                ['RUNNING', 'IN_QUEUE'].contains(state))
              Preview.job(
                '${100 + projects.keys.toList().indexOf(project) * 2 + (state == 'RUNNING' ? 0 : 1)}',
                job,
                'Ubuntu',
                state!,
              )..['owner']['project'] = project,
          ],
        };
      case 'networkips/browse':
        return {'items': <Json>[]};
    }
    return super.request(path, project: project, query: query);
  }
}
