import 'package:flutter/material.dart';
import 'package:ucloud_app/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';

Future<dynamic> openWorkspace(
  WidgetTester t,
  Preview api,
  int tab, {
  InterfaceDetail? initial,
}) async {
  if (!api.demo) {
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      loginChannel,
      (_) async => null,
    );
  }
  await t.pumpWidget(MaterialApp(home: Home(api, () {}, firstDetail: initial)));
  await t.pumpAndSettle();
  final dynamic state = t.state(find.byType(Home));
  state.goSpace('nlp', 'Language lab', tab);
  await t.pumpAndSettle();
  return state;
}

class FilterJobs extends Preview {
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (body != null) fail('Unexpected mutation: $path');
    if (path == 'jobs/browse' && query['filterState'] == 'IN_QUEUE') {
      return {'items': <Json>[]};
    }
    if (path != 'jobs/browse' || project != 'nlp') {
      return super.request(path, project: project, query: query);
    }
    final now = DateTime.now();
    return {
      'items': [
        for (final (id, name, user, days, hours) in [
          ('11', 'Zephyr', 'anna', 3, 2),
          ('12', 'Atlas', 'bo', 0, 4),
          ('13', 'Boreal', 'anna', 9, 0),
        ])
          Preview.job(id, name, 'Ubuntu', 'RUNNING')
            ..['owner']['createdBy'] = user
            ..['createdAt'] = now
                .subtract(Duration(days: days))
                .millisecondsSinceEpoch
            ..['status'] = <String, dynamic>{
              'state': 'RUNNING',
              if (hours != 0)
                'expiresAt': now
                    .add(Duration(hours: hours))
                    .millisecondsSinceEpoch,
            },
      ],
    };
  }
}

class FixtureServices extends Preview {
  @override
  bool get demo => false;
  int reads = 0;
  bool changed = false;
  final writes = <(String?, Json)>[];
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'tokens/retrieveOptions') {
      reads++;
      return {
        'byProvider': <String, dynamic>{
          'fixture': {
            'availablePermissions': <Json>[
              for (final name in ['Files', 'Pictures', 'Personal'])
                {
                  'name': name,
                  'title': name,
                  'context': name == 'Personal' ? 'personal' : 'project',
                  'actions': <String, dynamic>{
                    'read': changed ? 'Changed grant' : 'Read $name',
                  },
                },
            ],
          },
        },
      };
    }
    if (path == 'tokens/browse') return {'items': <Json>[]};
    if (path == 'tokens') {
      writes.add((project, body!));
      return {
        'owner': {'project': project, 'createdBy': user},
        'status': {'token': 'fixture-only'},
        'specification': body,
      };
    }
    if (body != null) fail('Unexpected action $path');
    return super.request(path, project: project, query: query);
  }
}

class SortedStorage extends Preview {
  // Independent rankings for dates, totals and case-insensitive names.
  static const entries = [
    ('1', 'zulu', 0, 300),
    ('2', 'Beta', 50, 100),
    ('3', 'alpha', 50, 100),
    ('4', 'delta', null, null),
    ('5', 'Echo', 200, 200),
  ];
  final pages = <String?>[];
  Json status(int i, {bool folder = true}) {
    final (_, _, size, time) = entries[i];
    return {
      'type': folder ? 'DIRECTORY' : 'FILE',
      'sizeInBytes': folder ? 4096 : size,
      if (folder) 'sizeIncludingChildrenInBytes': size,
      if (time != null) 'modifiedAt': time * 1000000000,
    };
  }

  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (body != null) fail('Unexpected action $path');
    if (project != 'nlp') {
      return super.request(path, project: project, query: query);
    }
    switch (path) {
      case 'files/collections/browse':
        return {
          'items': <Json>[
            for (final e in entries)
              {
                'id': e.$1,
                'specification': {'title': e.$2},
                'status': <String, dynamic>{},
              },
          ],
        };
      case 'files/retrieve':
        final id = query['id']!;
        if (query.length == 1) {
          if (id != '/2') throw Problem('Unavailable');
          return {'id': id, 'status': status(1)};
        }
        expectSync(query['includeTimestamps'], 'true');
        expectSync(query['includeSizes'], 'true');
        return {'id': id, 'status': status(int.parse(id.substring(1)) - 1)};
      case 'files/browse':
        expectSync(query['path'], '/2');
        expectSync(query['includeTimestamps'], 'true');
        expectSync(query['includeSizes'], 'true');
        pages.add(query['next']);
        final first = query['next'] == null;
        return {
          'items': <Json>[
            for (final i in first ? [0, 1] : [2, 3, 4])
              {
                'id': '/2/item-${entries[i].$2}',
                'status': status(i, folder: i.isEven),
              },
          ],
          if (first) 'next': 'page-two',
        };
    }
    return super.request(path, project: project, query: query);
  }
}

class WorkspaceActions extends SortedStorage {
  bool stale = false, failedRefresh = false;
  final shared = <Json>[];
  bool awaitingApproval = false;
  final sent = <String>[];
  Json? metadata;
  Json reservation(String network) => {
    'id': '77',
    'specification': {'network': network},
    'permissions': {
      'myself': ['EDIT'],
    },
    'status': {'ipAddress': '192.0.2.7'},
  };
  @override
  Future<void> removeResource(String type, String? project, String id) async {
    sent.add('$type/$project/$id');
  }

  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    switch (path) {
      case 'jobs/retrieve':
        expectSync(query['id'], '42');
        expectSync(project, 'nlp');
        return Preview.job('42', 'Selected fixture', 'Ubuntu', 'SUCCESS')
          ..['owner']['project'] = stale ? 'other' : 'nlp';
      case 'projects/v2/browseInvites':
        if (sent.contains('shares/links/accept') && failedRefresh == false) {
          failedRefresh = true;
          throw Problem('Fixture refresh failed');
        }
        return {'items': <Json>[]};
      case 'hpc/workflows/browse':
        expectSync(query['filterApplicationName'], 'example');
        return {
          'items': <Json>[
            for (final valid in [true, false])
              {
                'status': {'path': valid ? 'Batch example' : 'Wrong app'},
                'specification': <String, dynamic>{
                  'applicationName': valid ? 'example' : 'other',
                  'job': 'echo batch',
                  'inputs': <Json>[],
                },
              },
          ],
        };
      case 'files/metadata/browse':
        return {
          'items': <Json>[
            if (metadata != null)
              {
                'path': metadata!['fileId'],
                'metadata': {'id': 'favorite-id'},
              },
          ],
        };
      case 'shares':
        expectSync(project, 'nlp');
        shared.add(body!['items'].single);
        return {};
      case 'projects/v2/retrieveLink':
      case 'shares/links/retrieve':
        expectSync(project, isNull);
        return {
          'project': {
            'specification': {'title': 'Fixture project'},
          },
          'path': '/2/fixture',
          'sharedBy': 'friend',
          if (stale) 'expires': 1,
        };
      case 'projects/v2/acceptInviteLink':
      case 'shares/links/accept':
        expectSync(project, isNull);
        expectSync(body, {'token': 'fixture'});
        sent.add(path);
        return {};
      case 'private-networks/browse':
        return {
          'items': <Json>[
            {
              'id': '22',
              'specification': {'name': 'Fixture LAN'},
              'status': {'cidrBlock': '192.0.2.0/24'},
            },
          ],
        };
      case 'private-network-ips/browse':
        return {
          'items': <Json>[reservation('22'), reservation('other')],
        };
      case 'private-network-ips/retrieve':
        expectSync(project, 'nlp');
        expectSync(query['id'], '77');
        return reservation(stale ? 'other' : '22');
      case 'files/metadataTemplates/browse':
        return {
          'items': <Json>[
            {
              'id': '9',
              'specification': {'name': query['filterName']},
            },
          ],
        };
      case 'files/retrieve' when query['includeMetadata'] == 'true':
        return {
          'id': query['id'],
          'specification': {
            'product': {'provider': 'ucloud'},
          },
          'permissions': {
            'myself': ['EDIT'],
          },
          'status': {
            'metadata': {
              'metadata': <String, dynamic>{
                '9': <Json>[
                  if (stale || awaitingApproval)
                    {
                      'id': '11',
                      'status': {
                        'approval': {
                          'type': awaitingApproval ? 'pending' : 'approved',
                        },
                      },
                    },
                ],
              },
            },
          },
        };
      case 'files/metadata':
        expectSync(project, 'nlp');
        metadata = body!['items'].single;
        sent.add(path);
        return {};
    }
    final result = await super.request(
      path,
      project: project,
      body: body,
      query: query,
    );
    if (path == 'files/browse' && project == 'nlp') {
      for (final row in result['items']) {
        row['status']['resolvedSupport'] = {
          'support': {
            'files': {'sharesSupported': true, 'openInTerminal': true},
          },
        };
        row['specification'] = {
          'product': {'provider': 'ucloud'},
        };
        row['permissions'] = {
          'myself': ['EDIT'],
        };
      }
    }
    return result;
  }
}

class FixtureProfile extends Preview {
  @override
  bool get demo => false;
  final updates = <Json>[];
  bool changed = false;
  @override
  Future<Json> accountInfo({required bool research, Json? changes}) async {
    expectSync(research, isFalse);
    if (changes != null) updates.add(changes);
    return {
      'firstNames': 'Test',
      'lastName': changed ? 'Changed' : 'User',
      'email': 'old@example.invalid',
      ...?updates.lastOrNull,
    };
  }
}
