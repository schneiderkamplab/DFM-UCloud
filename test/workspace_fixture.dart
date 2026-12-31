import 'provider_codec.dart' show fixtureMap, count, text;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';

class WorkspaceFixture extends Preview {
  @override
  Future<List<Json>> workspaceProjects() async => [
    ...await super.workspaceProjects(),
    {
      'id': 'b',
      'specification': {'title': 'Other'},
    },
  ];

  @override
  Future<List<Json>> userSessions() async => [
    {
      'userAgent': 'Fixture tablet',
      'ipAddress': '192.0.2.1',
      'createdAt': 100000,
    },
  ];
  bool locked = false;
  final writes = <String>[];
  final channels = <StreamController<dynamic>>[];
  final events = <String>[];
  String address = 'https://example.invalid/inference/playground';
  final chatState = <String, dynamic>{};
  final inputBodies = <List<int>>[];
  @override
  Future<ProviderChannel> providerChannel(Json session) async {
    final stream = StreamController<dynamic>();
    channels.add(stream);
    stream.add('OK');
    return (
      events: stream.stream,
      close: () {
        stream.close();
      },
      send: (frame) async {
        if (frame.first == 1) {
          stream.add([
            18,
            ...List.filled(16, 0),
            ...text('test'),
            ...text(''),
            ...text(''),
            ...count(0),
            ...text(''),
            0,
            ...count(0),
            ...fixtureMap({
              'chat.modelId': 'Fixture model',
              'currentThreadId': 'test',
              'threads': [
                {'id': 'test', 'title': 'Test conversation'},
              ],
              ...chatState,
            }),
          ]);
        } else if (frame.first == 17 || frame.first == 20) {
          // Input frames also carry a sequence before the node name.
          if (frame.first == 20) inputBodies.add(frame.sublist(25));
          final offset = frame.first == 20 ? 25 : 17;
          final length = frame[offset];
          if (length >= 128) {
            throw StateError('Unexpected fixture event length');
          }
          events.add(
            utf8.decode(frame.sublist(offset + 1, offset + 1 + length)),
          );
        }
      },
    );
  }

  void patch(Json changes) {
    channels.last.add([19, ...List.filled(16, 0), ...fixtureMap(changes)]);
  }

  void permission(String thread) => patch({
    'chat.internetPermission': {
      'active': true,
      'threadId': thread,
      'url': 'https://fixture.invalid/',
    },
  });

  Json reportSettings = {'toggled': false, 'sampleRateValue': null};
  int stackReads = 0;
  bool machines = false;
  int dependencyReads = 0;
  int reads = 0;
  @override
  Future<List<int>> fileBytes(
    String? project,
    String path, {
    int limit = 1048576,
  }) async {
    expect(project, 'nlp');
    expect(path, '/1/report.txt');
    return utf8.encode(reads++ == 0 ? 'initial' : 'changed outside editor');
  }

  @override
  Future<void> removeResource(String type, String? project, String id) async {
    writes.add('delete');
  }

  Completer<Json>? deferred;
  final folders = <String?>[];
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'jobs/settings/retrieve') return {...reportSettings};
    if (path == 'jobs/settings') {
      expect(project, isNull);
      writes.add(path);
      reportSettings = {...body!};
      return {};
    }
    if (path == 'jobs/inference/openPlayground') {
      expect(project, 'nlp');
      expect(body, {'providerId': 'fixture'});
      return {'connectTo': address};
    }
    if (path == 'accounting/v2/usage/detail') {
      expect(project, 'nlp');
      expect(body?['unitGroupKey'], 'credits');
      expect(body?['end'], greaterThan(body?['start']));
      return {
        'unitGroupKey': 'credits',
        'jobBreakdown': {
          'available': true,
          'applications': [
            {
              'application': 'Fixture renderer',
              'estimatedHours': 5,
              'outcomes': {'completed': 4},
            },
          ],
          'products': [
            {
              'product': 'gpu',
              'jobs': 1,
              'queueSamples': 0,
              'estimatedHours': 1,
              'requestedHours': 2,
            },
          ],
        },
        'inferenceBreakdown': {
          'available': true,
          'hasUnpricedModels': true,
          'hasVideoEstimate': true,
          'timeline': [
            {
              'timestamp': 1700000000000,
              'byModel': [
                {
                  'model': 'omni',
                  'estimatedCost': {
                    'input': 3,
                    'cachedInput': 0,
                    'output': 1,
                    'image': 7,
                    'audio': 2,
                    'video': 5,
                  },
                },
                {
                  'model': 'unpriced',
                  'estimatedCost': {'audio': 998},
                },
              ],
            },
          ],
          'models': [
            {
              'model': 'omni',
              'title': 'Example multimodal',
              'priced': true,
              'estimatedCost': 18,
              'tokens': {'input': 30, 'cachedInput': 11, 'output': 10},
              'imagePixels': 500000,
              'imageCount': 2,
              'audioMilliseconds': 2020,
              'videoSeconds': 1.5,
            },

            {
              'model': 'unpriced',
              'title': 'Example LLM',
              'priced': false,
              'tokens': {'input': 40, 'output': 1, 'cachedInput': 0},
            },
          ],
        },
      };
    }
    if (path == 'providers/integration/browse') {
      return {
        'items': [
          {
            'provider': 'test',
            'providerTitle': 'Fixture provider',
            'connected': true,
          },
        ],
      };
    }
    if (body != null) writes.add(path);
    switch (path) {
      case 'products/v2/browse':
        return {
          'items': [
            for (final name in ['Trial', 'Unpriced'])
              {
                'name': name,
                'category': {
                  'name': 'sample',
                  'productType': 'STORAGE',
                  'provider': 'fixture',
                  'freeToUse': name == 'Trial',
                  'accountingFrequency': 'ONCE',
                  'accountingUnit': {'name': 'GB'},
                },
              },
          ],
        };
      case 'containerRepositories/browse':
        return {
          'items': [
            {
              'id': 'r',
              'specification': {
                'name': 'synthetic',
                'product': {
                  'provider': 'example',
                  'id': 'repo',
                  'category': 'registry',
                },
              },
              'permissions': {
                'myself': ['READ'],
              },
            },
          ],
        };
      case 'containerRepositories/browseImages':
        return {
          'items': [
            {
              'kind': 'TAG',
              'name': 'image v1',
              'tag': 'v1',
              'repository': 'synthetic/image',
              'sizeInBytes': 512,
              'layers': [
                {'digest': 'layer-A', 'sizeInBytes': 512},
              ],
            },
          ],
        };
      case 'containerRepositories/retrieveProducts':
        return {
          'productsByProvider': {
            'example': [
              {
                'product': {
                  'name': 'repo',
                  'category': {'name': 'registry', 'provider': 'example'},
                },
                'support': {
                  'containerRepositories': {
                    'enabled': true,
                    'server': 'registry.invalid',
                  },
                },
              },
            ],
          },
        };
      case 'shares/links/browse':
        expect(query['path'], '/1/dataset');
        expect(project, 'nlp');
        return {
          'items': [
            {
              'expires': 1,
              'token': 'expired-example',
              'permissions': ['READ'],
            },
            {
              'expires': DateTime.now()
                  .add(const Duration(days: 2))
                  .millisecondsSinceEpoch,
              'token': 'active-example',
              'permissions': ['READ', 'EDIT'],
            },
          ],
        };
      case 'files/browse':
        folders.add(project);
        if (deferred != null) return deferred!.future;
        if (query['next'] == null) {
          return {
            'items': [
              for (final id in ['/1/dataset', '/2/private', '/1/../bad'])
                {
                  'id': id,
                  'permissions': {
                    'myself': ['EDIT'],
                  },
                  'status': {
                    'type': 'DIRECTORY',
                    'resolvedSupport': {
                      'support': {
                        'files': {'sharesSupported': true},
                      },
                    },
                  },
                },
            ],
            'next': 'page2',
          };
        }
        return {
          'items': [
            {
              'id': '/1/report.txt',
              'status': {'type': 'FILE', 'sizeInBytes': 1234},
              'permissions': {
                'myself': ['EDIT'],
              },
            },
          ],
        };
      case 'files/collections/browse':
        if (project == 'b') {
          return {
            'items': [
              {
                'id': '20',
                'specification': {'title': 'Other drive'},
              },
            ],
          };
        }
      case 'licenses/retrieve':
        dependencyReads++;
        return {
          'id': '42',
          'permissions': {
            'myself': ['ADMIN'],
          },
          'status': {
            'boundTo': ['81'],
          },
        };
      case 'licenses/browse':
        return {
          'items': [
            {
              'id': '42',
              'permissions': {
                'myself': ['ADMIN'],
              },
              'specification': {
                'product': {'provider': 'Test center', 'id': 'Model solver'},
              },
              'status': {'state': 'READY', 'boundTo': []},
            },
          ],
        };
      case 'accounting/v2/usage/retrieveOverview':
        return {
          'unitGroups': [
            {
              'title': 'Usage history',
              'key': 'credits',
              'periodUsage': 1,
              'activeQuota': 20,
              'productsCovered': [
                {'name': 'Inference', 'provider': 'fixture'},
              ],
              'kpis': {'totalUsageAtStart': 1, 'totalUsageAtEnd': 2},
              'unitAndFrequency': {
                'unit': {'name': 'units'},
                'frequency': 'ONCE',
              },
            },
          ],
        };
      case 'accounting/v2/browseWallets':
        return {
          'items': [
            {
              'paysFor': {
                'name': 'Inference',
                'provider': 'fixture',
                'productType': 'INFERENCE',
              },
              'locked': locked,
              'activeQuota': 100,
              'activeUsage': 1,
            },
          ],
        };
      case 'jobs/inference/retrieveModels':
        return {
          'providerId': 'fixture',
          'benchmarks': [
            {
              'id': 'qa',
              'title': 'Grounded answers',
              'description': 'Correct replies in a synthetic corpus.',
            },
          ],
          'models': [
            {
              'name': 'Comparison model',
              'pricePerMillion': {
                'input': 120,
                'output': 150,
                'cachedInput': 0,
              },
              'page': {
                'benchmarkScores': {'qa': '87%'},
              },
            },
            {
              'name': 'Fixture model',
              'pricePerMillion': {'input': 120, 'output': 150},
              'page': {
                'benchmarkScores': {'qa': '0%'},
              },
              'capabilities': ['TextGeneration'],
              'contextWindow': 4096,
            },
          ],
        };
      case 'jobs/inference/retrievePlaygroundThreads':
        return {
          'threads': [
            {'title': 'Test conversation', 'id': 'test'},
          ],
        };
      case 'hpc/apps/retrieveLandingPage':
        return {
          'newApplications': [
            {
              'metadata': {
                'name': 'tool',
                'title': 'Example tool',
                'version': '1',
              },
            },
          ],
        };
      case 'jobs/stacks/retrieve':
        expect(query['id'], 'A');
        return {
          'id': 'A',
          'permissions': {
            'myself': ['ADMIN', 'EDIT'],
          },
          'status': {'jobs': [], 'disasterRecoveryDeclared': ++stackReads == 1},
        };
      case 'jobs/browse':
        if (machines && query['filterState'] == 'SUSPENDED') {
          return {
            'items': [
              {
                'id': '42',
                'owner': {'project': 'nlp'},
                'specification': {
                  'name': 'Fixture VM',
                  'product': {'provider': 'test', 'id': 'sample'},
                  'resources': [],
                },
                'permissions': {
                  'myself': ['EDIT'],
                },
                'status': {
                  'state': 'SUSPENDED',
                  'resolvedApplication': {
                    'invocation': {
                      'tool': {
                        'tool': {
                          'description': {'backend': 'VIRTUAL_MACHINE'},
                        },
                      },
                    },
                  },
                },
              },
            ],
          };
        }
        break;
      case 'jobs/stacks/browse':
        return {
          'items': [
            {'id': 'A', 'type': 'Fixture stack'},
          ],
        };
    }
    return super.request(path, project: project, query: query, body: body);
  }
}
