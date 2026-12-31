import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/ucx.dart';

import 'workspace_fixture.dart';
import 'provider_codec.dart' as codec;

class _FirewallFixture extends WorkspaceFixture {
  final bool change;
  _FirewallFixture(this.change);
  Json? update;
  Json item(String job) => {
    'id': '71',
    'specification': {
      'firewall': {
        'openPorts': [
          {'start': 443, 'end': 443, 'protocol': 'TCP'},
        ],
      },
    },
    'permissions': {
      'myself': ['EDIT'],
    },
    'status': {
      'ipAddress': '192.0.2.1',
      'boundTo': [job],
      'resolvedSupport': {
        'support': {
          'firewall': {'enabled': true},
        },
      },
    },
  };
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'networkips/browse') {
      return {
        'items': [item('23')],
      };
    }
    if (path == 'networkips/retrieve') return item(change ? '24' : '23');
    if (path == 'networkips/firewall') {
      expect(project, 'nlp');
      expect(update, isNull);
      update = body!['items'].single;
      return {
        'responses': [{}],
      };
    }
    return super.request(path, project: project, query: query, body: body);
  }
}

class _StackGrant extends WorkspaceFixture {
  final bool change;
  _StackGrant(this.change);
  int checks = 0;
  Json? grant;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'projects/v2/retrieve' &&
        query['includeGroups'] == 'true' &&
        project == 'nlp') {
      return {
        'id': 'nlp',
        'status': {
          'groups': [
            {
              'id': 'g',
              'specification': {
                'project': 'nlp',
                'title': ++checks > 1 && change ? 'Renamed' : 'Researchers',
              },
            },
          ],
        },
      };
    }
    if (path == 'jobs/stacks/updateAcl') {
      expect(project, 'nlp');
      grant = body!['items'].single;
      return {
        'responses': [{}],
      };
    }
    return super.request(path, project: project, body: body, query: query);
  }
}

class _Providers extends WorkspaceFixture {
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'accounting/v2/browseWallets') {
      return {
        'items': [
          for (final name in ['east', 'west', 'down', 'invalid'])
            {
              'paysFor': {
                'name': 'Inference',
                'provider': name,
                'productType': 'INFERENCE',
              },
              'activeQuota': 100,
              'activeUsage': 1,
            },
        ],
      };
    }
    if (path == 'jobs/inference/retrieveModels') {
      final name = query['providerId'];
      if (name == 'down') throw Problem('Offline');
      return {
        'providerId': name,
        'models': [
          {
            'name': 'Shared model',
            'page': {
              'benchmarkScores': {'fixture': name == 'east' ? '15%' : '36%'},
            },
          },
          if (name == 'invalid') {'name': 'Shared model'},
        ],
      };
    }
    return super.request(path, project: project, query: query, body: body);
  }
}

class _ParticipationFixture extends WorkspaceFixture {
  final grantReads = <String?>[];
  Completer<Json>? incoming;
  String role = 'USER';
  bool permitDeparture = false;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'grants/v2/retrieve') {
      grantReads.add(project);
      expectSync(query['id'], '17');
      if (incoming != null) return incoming!.future;
      return {
        'id': '17',
        'currentRevision': {
          'document': {
            'recipient': {'type': 'existingProject', 'id': 'nlp'},
          },
        },
        'status': {
          'comments': [
            {'username': 'alex', 'comment': 'Fixture comment'},
          ],
        },
      };
    }
    if (path == 'projects/v2/retrieve' && project == 'nlp') {
      return {
        'id': project,
        'specification': {'title': 'Test workspace'},
        'status': {
          'myRole': role,
          'members': [
            {'username': user, 'role': role},
          ],
        },
      };
    }
    if (path == 'projects/v2/deleteMember') {
      if (!permitDeparture) fail('A changed role must block the write.');
      expect(project, 'nlp');
      expect(body?['items'], [
        {'username': user},
      ]);
      writes.add(path);
      return {};
    }
    if (path == 'accounting/v2/browseWallets' && project == 'nlp') {
      return {
        'items': [
          {
            'paysFor': {
              'name': 'Inference',
              'provider': 'fixture',
              'productType': 'INFERENCE',
            },
            'activeQuota': 100,
            'activeUsage': 1,
            'allocationGroups': [
              {
                'group': {
                  'allocations': [
                    {
                      'grantedIn': 17,
                      'startDate': 1,
                      'endDate': 2,
                      'quota': 20,
                    },
                  ],
                },
              },
            ],
          },
        ],
      };
    }
    return super.request(path, project: project, query: query, body: body);
  }
}

class _PrivateFixture extends WorkspaceFixture {
  bool enabled = true, offline = false;
  int flags = 0;
  bool shared = true;
  final edits = <(String, Json)>[];
  final saved = <Json>[];
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'features/retrieveEnabled') {
      expect(project, 'nlp');
      flags++;
      if (offline) throw Problem('Unavailable');
      return {
        'items': [if (enabled) 'custom-applications'],
      };
    }
    if (!path.startsWith('hpc/apps/')) {
      return super.request(path, project: project, query: query, body: body);
    }
    expect(project, 'nlp');
    switch (path) {
      case 'hpc/apps/retrieveLandingPage':
        return {
          'newApplications': [
            {
              'metadata': {
                'name': 'custom-test',
                'title': 'Shared sample',
                'version': '1',
              },
            },
          ],
        };
      case 'hpc/apps/browseCustomGroups':
        return {'items': <Json>[]};
      case 'hpc/apps/createCustomGroup':
      case 'hpc/apps/createCustomCategory':
      case 'hpc/apps/updateCustom':
      case 'hpc/apps/deleteCustom':
        edits.add((path, body!));
        return {};
      case 'hpc/apps/retrieveEditorEligibility':
        return {
          'providers': [
            {'eligible': true, 'provider': 'example'},
          ],
        };
      case 'hpc/apps/retrieveEditorSource':
        expect(query, {
          'kind': 'CUSTOM',
          'serviceProvider': 'example',
          'name': 'custom-test',
          'version': '1',
          'intent': 'EDIT',
        });
        return {
          'kind': 'CUSTOM',
          'source': '''application: v2
name: custom-test
version: "1"
software: {type: Container, image: demo}''',
          'custom': {
            'serviceProvider': 'example',
            'groupId': 8,
            'categoryId': 9,
            'flavorName': 'Small',
            'publishedToProject': shared,
          },
        };
      case 'hpc/apps/editorValidate':
        expect(body?['custom']?['publishedToProject'], false);
        return {'application': <String, dynamic>{}};
      case 'hpc/apps/createCustom':
        saved.add(body!);
        return {};
      default:
        throw StateError(path);
    }
  }
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  Future<dynamic> home(
    WidgetTester t,
    WorkspaceFixture api, {
    bool phone = false,
  }) async {
    await t.binding.setSurfaceSize(
      phone ? const Size(375, 812) : const Size(1180, 800),
    );
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(home: Home(api, () {})));
    await t.pumpAndSettle();
    final dynamic state = t.state(find.byType(Home));
    state.goSpace('nlp', 'Test workspace', 5);
    await t.pumpAndSettle();
    return state;
  }

  Future<void> tap(WidgetTester t, String label) async {
    final text = find.text(label).first;
    await t.ensureVisible(text);
    await t.pumpAndSettle();
    await t.tap(text);
    await t.pumpAndSettle();
  }

  for (final change in [false, true]) {
    testWidgets('Firewall review rechecks attached jobs · changed $change', (
      t,
    ) async {
      final api = _FirewallFixture(change);
      final state = await home(t, api);
      state.navigate(4);
      await t.pumpAndSettle();
      await tap(t, 'Networking');
      await tap(t, 'IP addresses');
      await tap(t, '192.0.2.1');
      await tap(t, 'Edit firewall');
      await tap(t, 'SSH · 22');
      await tap(t, 'Review rules');
      expect(find.textContaining('Applies to jobs 23'), findsOneWidget);
      expect(
        find.textContaining('Before\nTCP 443\nAfter\nTCP 443\nTCP 22'),
        findsOneWidget,
      );
      expect(api.update, isNull);
      await tap(t, 'Replace open ports');
      if (change) {
        expect(api.update, isNull);
        expect(find.textContaining('attached jobs, firewall'), findsOneWidget);
      } else {
        expect(api.update, {
          'id': '71',
          'firewall': {
            'openPorts': [
              {'protocol': 'TCP', 'start': 443, 'end': 443},
              {'protocol': 'TCP', 'start': 22, 'end': 22},
            ],
          },
        });
      }
      await t.pumpWidget(const SizedBox());
    });

    testWidgets(
      'Stack access reviews the same group before grant · changed $change',
      (t) async {
        final api = _StackGrant(change);
        final state = await home(t, api);
        state.navigate(1);
        await t.pumpAndSettle();
        await tap(t, 'Stacks');
        await tap(t, 'Fixture stack');
        api.checks = 0;
        await tap(t, 'Stack permissions');
        expect(find.text('Researchers'), findsOneWidget);
        await t.tap(find.byTooltip('Actions').last);
        await t.pumpAndSettle();
        expect(find.text('Read only'), findsNothing);
        await tap(t, 'Use stack');
        await t.tap(find.widgetWithText(FilledButton, 'Use stack'));
        await t.pumpAndSettle();
        if (change) {
          expect(api.grant, isNull);
          expect(
            find.textContaining('selected project group changed'),
            findsOneWidget,
          );
        } else {
          expect(api.grant, {
            'id': 'A',
            'deleted': [],
            'added': [
              {
                'entity': {
                  'type': 'project_group',
                  'projectId': 'nlp',
                  'group': 'g',
                },
                'permissions': ['READ', 'EDIT'],
              },
            ],
          });
        }
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'Grant comment confirms recipient, preserves page and drops a late response after sign-out',
    (t) async {
      final api = _ParticipationFixture();
      final state = await home(t, api);
      state.goSpace(null, 'My workspace', 0);
      await t.pumpAndSettle();
      const item = <String, dynamic>{
        'type': 'GRANT_NEW_COMMENT',
        'meta': <String, dynamic>{'appId': 17, 'projectId': 'nlp'},
      };
      Future<void> trigger() async {
        state.routeNotification(item);
      }

      await trigger();
      await t.pumpAndSettle();
      await tap(t, 'Cancel');
      expect(api.grantReads, isEmpty);
      await trigger();
      await t.pumpAndSettle();
      await tap(t, 'Confirm');
      expect(api.grantReads, ['nlp']);
      expect(find.text('alex · Fixture comment'), findsOneWidget);
      await tap(t, 'Close');
      expect(state.project, isNull);
      expect(state.tab, 0);
      final initialUser = api.user;
      await trigger();
      await t.pumpAndSettle();
      api.user = 'other-fixture-account';
      await tap(t, 'Confirm');
      expect(api.grantReads, ['nlp']);
      expect(find.text('alex · Fixture comment'), findsNothing);
      api.user = initialUser;
      api.incoming = Completer<Json>();
      await trigger();
      await t.pumpAndSettle();
      await t.tap(find.text('Confirm'));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      final replacement = _ParticipationFixture()..user = 'second-fixture-user';
      final other = await home(t, replacement);
      api.incoming!.complete({
        'id': '17',
        'currentRevision': {
          'document': {
            'recipient': {'type': 'existingProject', 'id': 'nlp'},
          },
        },
        'status': {
          'comments': [
            {'username': 'alex', 'comment': 'Previous account only'},
          ],
        },
      });
      await t.pumpAndSettle();
      expect(other.project, 'nlp');
      expect(find.textContaining('Previous account only'), findsNothing);
      expect(replacement.grantReads, isEmpty);
      await t.pumpAndSettle();
      expect(api.grantReads, ['nlp', 'nlp']);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Reader sees layers and pull instructions without push rights', (
    t,
  ) async {
    final api = WorkspaceFixture();
    final state = await home(t, api);
    state.navigate(1);
    await t.pumpAndSettle();
    await tap(t, 'Applications');
    await tap(
      t,
      find.text('Repositories').evaluate().isEmpty ? 'Repos' : 'Repositories',
    );
    await tap(t, 'synthetic');
    await tap(t, 'image v1');
    expect(find.textContaining('layer-A'), findsOneWidget);
    await tap(t, 'Connect Docker');
    expect(
      find.text('docker pull registry.invalid/synthetic/image:v1'),
      findsOneWidget,
    );
    expect(find.textContaining('docker push'), findsNothing);
    await t.tap(find.text('Close').hitTestable());
    await t.pumpAndSettle();
    await tap(t, 'Close');
    await t.tap(find.byTooltip('Connect Docker'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('docker pull registry.invalid/'),
      findsOneWidget,
    );
    expect(find.textContaining('docker push'), findsNothing);
    expect(api.writes, isEmpty);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Feature failure keeps the public catalog usable and retries safely',
    (t) async {
      final api = _PrivateFixture()..offline = true;
      final state = await home(t, api);
      state.navigate(1);
      await t.pumpAndSettle();
      await tap(t, 'Applications');
      expect(find.text('My apps'), findsNothing);
      expect(find.text('Shared sample'), findsOneWidget);
      api.offline = false;
      await tap(t, 'Private tools unavailable · Retry feature check');
      expect(find.text('My apps'), findsOneWidget);
      expect(api.flags, 2);
      expect(api.saved, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Disabled authoring hides creation and keeps repositories reachable',
    (t) async {
      final api = _PrivateFixture()..enabled = false;
      final state = await home(t, api);
      state.navigate(1);
      await t.pumpAndSettle();
      await tap(t, 'Applications');
      expect(find.text('My apps'), findsNothing);
      await tap(t, 'Shared sample');
      expect(find.text('New private version'), findsNothing);
      await tap(t, 'Close');
      await tap(t, 'Repositories');
      expect(find.text('Create repository'), findsOneWidget);
      expect(api.saved, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
  Future<void> catalog(WidgetTester t, _PrivateFixture api) async {
    final state = await home(t, api);
    state.navigate(1);
    await t.pumpAndSettle();
    await tap(t, 'Applications');
  }

  for (final kind in ['group', 'category']) {
    testWidgets('Review a new private application $kind before creating it', (
      t,
    ) async {
      final api = _PrivateFixture();
      await catalog(t, api);
      await tap(t, 'My apps');
      await tap(t, 'New $kind');
      await t.tap(find.text('Create $kind').last);
      await t.pumpAndSettle();
      expect(find.text('Enter a title.'), findsOneWidget);
      await t.enterText(find.byType(TextFormField).first, 'Draft');
      await t.enterText(find.byType(TextFormField).last, 'Project tools');
      await t.enterText(find.byType(TextFormField).first, 'Analysis');
      await t.pumpAndSettle();
      expect(api.edits, isEmpty);
      expect(find.textContaining('Project tools'), findsWidgets);
      await t.tap(find.text('Create $kind').last);
      await t.pumpAndSettle();
      expect(
        api.edits.single.$1,
        kind == 'group'
            ? 'hpc/apps/createCustomGroup'
            : 'hpc/apps/createCustomCategory',
      );
      expect(api.edits.single.$2, {
        'specification': {'title': 'Analysis', 'description': 'Project tools'},
      });
    });
  }

  for (final changed in [false, true]) {
    testWidgets(
      'Preview, reject incorrect deletion name and recheck version before unsharing · changed $changed',
      (t) async {
        final api = _PrivateFixture();
        await catalog(t, api);
        await tap(t, 'Shared sample');
        await tap(t, 'Manage existing version');
        await tap(t, 'Preview version');
        expect(find.text('Local preview only'), findsOneWidget);
        await tap(t, 'Close');
        await tap(t, 'Delete version');
        await t.enterText(find.byType(TextFormField).last, 'different-app');
        await tap(t, 'Continue');
        expect(api.edits, isEmpty);
        await tap(t, 'Make private');
        expect(api.edits, isEmpty);
        api.shared = !changed;
        await t.tap(find.text('Make private').last);
        await t.pumpAndSettle();
        if (changed) {
          expect(api.edits, isEmpty);
          expect(
            find.textContaining('original version changed'),
            findsOneWidget,
          );
        } else {
          expect(api.edits.single.$1, 'hpc/apps/updateCustom');
          expect(api.edits.single.$2, {
            'name': 'custom-test',
            'version': '1',
            'serviceProvider': 'example',
            'publishedToProject': false,
          });
        }
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  for (final revoked in [true, false]) {
    testWidgets(
      'Custom version keeps placement, stays private and needs review · revoked $revoked',
      (t) async {
        final api = _PrivateFixture();
        final state = await home(t, api);
        state.navigate(1);
        await t.pumpAndSettle();
        await tap(t, 'Applications');
        await tap(t, 'Shared sample');
        await tap(t, 'New private version');
        await tap(t, 'Validate source');
        expect(find.textContaining('enter a new version'), findsOneWidget);
        final input = find.byWidgetPredicate(
          (w) =>
              w is TextField && w.decoration?.labelText == 'Application YAML',
        );
        await t.enterText(
          input,
          t
              .widget<TextField>(input)
              .controller!
              .text
              .replaceFirst('"1"', '"2"'),
        );
        await t.pumpAndSettle();
        await tap(t, 'Validate source');
        await t.tap(find.text('Review private application'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 450));
        await t.tap(find.text('Cancel'));
        await t.pumpAndSettle();
        expect(api.saved, isEmpty);
        await t.tap(find.text('Review private application'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 450));
        api.enabled = !revoked;
        await t.tap(find.text('Create private application'));
        await t.pumpAndSettle();
        if (revoked) {
          expect(api.saved, isEmpty);
          expect(find.textContaining('no longer enabled'), findsOneWidget);
          await t.pumpWidget(const SizedBox());
          return;
        }
        final saved = api.saved.single;
        expect(saved['groupId'], 8);
        expect(saved['categoryId'], 9);
        expect(saved['flavorName'], 'Small');
        expect(saved['version'], '2');
        expect(saved['name'], 'custom-test');
        expect(saved['publishedToProject'], false);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'Cancel leaves the resource alone and a new dependency blocks release',
    (t) async {
      final api = WorkspaceFixture();
      final state = await home(t, api);
      state.navigate(4);
      await t.pumpAndSettle();
      await tap(t, 'Licenses');
      for (final button in ['Cancel', 'Release']) {
        await tap(t, 'Model solver');
        await tap(t, 'Release');
        expect(find.text('Release?'), findsOneWidget);
        await tap(t, button);
        expect(api.dependencyReads, button == 'Cancel' ? 0 : 1);
        expect(api.writes, isEmpty);
      }
      expect(find.textContaining('Resource changed or in use'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final platform in [
    TargetPlatform.macOS,
    TargetPlatform.iOS,
    TargetPlatform.android,
    TargetPlatform.linux,
    TargetPlatform.windows,
  ]) {
    testWidgets(
      'Funding drill-down and changed membership prevent departure $platform',
      (t) async {
        final api = _ParticipationFixture();
        final state = await home(
          t,
          api,
          phone:
              platform == TargetPlatform.android ||
              platform == TargetPlatform.iOS,
        );
        state.navigate(4);
        await t.pumpAndSettle();
        await tap(t, 'Funding periods');
        expect(find.textContaining('Application #17'), findsOneWidget);
        expect(find.textContaining('Expired'), findsOneWidget);
        await t.pageBack();
        await t.pumpAndSettle();
        state.navigate(2);
        await t.pumpAndSettle();
        await tap(t, 'Project settings');
        await tap(t, 'Leave project');
        expect(find.text('Leave project?'), findsOneWidget);
        api.role = 'PI';
        await t.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Leave project'),
          ),
        );
        await t.pumpAndSettle();
        expect(
          find.textContaining('Membership or project changed'),
          findsOneWidget,
        );
        expect(api.writes, isEmpty);
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(platform),
    );
    testWidgets(
      'Successful departure returns to the personal workspace $platform',
      (t) async {
        final api = _ParticipationFixture()..permitDeparture = true;
        final state = await home(t, api);
        state.navigate(2);
        await t.pumpAndSettle();
        await tap(t, 'Project settings');
        await tap(t, 'Leave project');
        await t.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Leave project'),
          ),
        );
        await t.pumpAndSettle();
        expect(api.writes, ['projects/v2/deleteMember']);
        expect(state.project, isNull);
        expect(state.priorPages, isEmpty);
        expect(state.laterPages, isEmpty);
        expect(state.tab, 0);
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(platform),
    );
    testWidgets('Stack recovery and VM deletion safeguards $platform', (
      t,
    ) async {
      final api = WorkspaceFixture()..machines = true;
      final state = await home(
        t,
        api,
        phone:
            platform == TargetPlatform.android ||
            platform == TargetPlatform.iOS,
      );
      state.navigate(1);
      await t.pumpAndSettle();
      await tap(t, 'Stacks');
      await tap(t, 'Fixture stack');
      await tap(t, 'Start disaster recovery');
      await tap(t, 'Start disaster recovery');
      expect(api.stackReads, 2);
      expect(
        find.textContaining('Stack or permissions changed'),
        findsOneWidget,
      );
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await tap(t, 'Virtual machines');
      await tap(t, 'Fixture VM');
      await tap(t, 'Stop and delete VM');
      await t.enterText(find.byType(TextFormField), '41');
      await t.pumpAndSettle();
      await tap(t, 'Review deletion');
      expect(find.textContaining('ID did not match'), findsOneWidget);
      expect(api.writes, isEmpty);
      await t.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(platform));
    testWidgets('Quick find, account and usage detail $platform', (t) async {
      final api = WorkspaceFixture();
      final state = await home(
        t,
        api,
        phone:
            platform == TargetPlatform.android ||
            platform == TargetPlatform.iOS,
      );
      Future<void> jump(String label) async {
        if (find.byTooltip('Quick find').hitTestable().evaluate().isEmpty) {
          t.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
          await t.pumpAndSettle();
        }
        await t.tap(find.byTooltip('Quick find').hitTestable().first);
        await t.pumpAndSettle();
        await t.enterText(
          find
              .descendant(
                of: find.byType(Dialog),
                matching: find.byType(TextField),
              )
              .first,
          label,
        );
        await t.pumpAndSettle();
        if (label == 'Job reports') {
          final tiles = find.descendant(
            of: find.byType(Dialog),
            matching: find.byType(ListTile),
          );
          await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await t.pumpAndSettle();
          expect(t.widget<ListTile>(tiles.at(1)).selected, isTrue);
          await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
          await t.pumpAndSettle();
          expect(t.widget<ListTile>(tiles.first).selected, isTrue);
          await t.testTextInput.receiveAction(TextInputAction.done);
        } else {
          await t.tap(find.widgetWithText(ListTile, label).hitTestable().first);
        }
        await t.pumpAndSettle();
      }

      await jump('Job reports');
      await tap(t, 'Enable job reports');
      await tap(t, 'Review changes');
      await tap(t, 'Cancel');
      expect(api.writes, isEmpty);
      await tap(t, 'Review changes');
      await tap(t, 'Confirm');
      expect(api.writes, ['jobs/settings']);
      expect(api.reportSettings, {'toggled': true, 'sampleRateValue': null});
      api.writes.clear();
      await tap(t, 'Enable job reports');
      api.reportSettings['sampleRateValue'] = '0ms';
      await tap(t, 'Review changes');
      await tap(t, 'Confirm');
      expect(api.writes, isEmpty);
      expect(find.text('Reload'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await jump('Sign-in sessions');
      expect(find.text('Fixture tablet'), findsOneWidget);
      expect(find.textContaining('192.0.2.1'), findsOneWidget);
      expect(
        find.textContaining('does not identify the current device'),
        findsOneWidget,
      );
      await t.pageBack();
      await t.pumpAndSettle();
      await jump('Background tasks');
      await tap(t, 'Finished');
      expect(find.textContaining('No matching updates'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await jump('Products & pricing');
      expect(find.textContaining('Price unavailable'), findsOneWidget);
      expect(find.textContaining('Free'), findsWidgets);
      await jump('Providers');
      expect(find.text('Fixture provider'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await jump('Usage');
      expect(state.tab, 4);
      await tap(t, 'Usage history');
      expect(find.text('Fixture renderer'), findsOneWidget);
      expect(find.text('Example LLM'), findsOneWidget);
      expect(find.text('Video charges include estimates.'), findsOneWidget);
      await tap(t, 'Estimated charges over time');
      for (final part in [
        'input · 3 units',
        'output · 1 units',
        'cached input · 0 units',
        'image · 7 units',
        'audio · 2 units',
        'video · 5 units',
      ]) {
        expect(find.textContaining(part), findsOneWidget);
      }
      expect(find.textContaining('998 units'), findsNothing);
      expect(find.text('Estimated 18 units'), findsOneWidget);
      await tap(t, 'Example multimodal');
      for (final count in [
        '11 cached input tokens',
        '500000 pixels',
        '2 images',
        '2020 ms audio',
        '1.5 s video',
      ]) {
        expect(find.textContaining(count), findsOneWidget);
      }
      expect(
        find.textContaining('Cost estimates are incomplete'),
        findsOneWidget,
      );
      await tap(t, 'Close');
      expect(api.writes, isEmpty);
      await t.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(platform));
    testWidgets('Independent model catalogs and provider failures $platform', (
      t,
    ) async {
      final api = _Providers();
      final state = await home(t, api);
      state.navigate(4);
      await t.pumpAndSettle();
      await tap(t, 'AI');
      expect(find.text('down unavailable'), findsOneWidget);
      expect(find.text('invalid unavailable'), findsOneWidget);
      expect(find.text('Shared model'), findsNWidgets(2));
      await tap(t, 'Shared model');
      await tap(t, 'Compare models');
      expect(find.text('15%'), findsOneWidget);
      expect(find.text('36%'), findsOneWidget);
      expect(api.writes, isEmpty);
      await t.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(platform));
    testWidgets(
      'Workspace chat reload does not replay pending prompt $platform',
      (t) async {
        final api = WorkspaceFixture();
        final state = await home(
          t,
          api,
          phone:
              platform == TargetPlatform.android ||
              platform == TargetPlatform.iOS,
        );
        state.navigate(4);
        await t.pumpAndSettle();
        await tap(t, 'AI');
        await tap(t, 'Workspace chat');
        await tap(t, 'Test conversation');
        await tap(t, 'Open workspace chat');
        expect(api.events, ['openThread']);
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        await t.tap(find.byTooltip('Attach file'));
        await t.pumpAndSettle();
        await tap(t, 'Drives');
        await tap(t, 'Research data');
        await tap(t, 'Load more');
        expect(find.text('report.txt'), findsOneWidget);
        await t.tap(find.text('report.txt'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
        await t.tap(find.text('Confirm'));
        await t.pumpAndSettle();
        expect(find.text('report.txt'), findsOneWidget);
        expect(api.events, ['openThread']);
        await t.enterText(find.byType(TextField).last, 'Synthetic prompt');
        await t.tap(find.byTooltip('Send'));
        await t.pump();
        expect(api.events.last, 'chatComposer');
        api.channels.single.close();
        await t.pumpAndSettle();
        await tap(t, 'Disconnected · Reload without resending');
        await tap(t, 'Reconnect');
        expect(api.events, ['openThread', 'chatComposer', 'openThread']);
        await tap(t, 'Delivery unknown · Review previous prompt');
        expect(find.textContaining('report.txt'), findsWidgets);
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        await tap(t, 'Restore text');
        expect(find.text('Synthetic prompt'), findsOneWidget);
        expect(api.events.where((v) => v == 'chatComposer'), hasLength(1));
        await t.tap(find.byTooltip('Actions').last);
        await t.pumpAndSettle();
        await tap(t, 'Save text locally');
        await tap(t, 'Confirm');
        await t.enterText(find.byType(TextField).last, '');
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Actions').last);
        await t.pumpAndSettle();
        await tap(t, 'Saved prompt');
        await tap(t, 'Restore text');
        expect(find.text('Synthetic prompt'), findsOneWidget);
        expect(api.events.where((v) => v == 'chatComposer'), hasLength(1));
        api.permission('another thread');
        await t.pumpAndSettle();
        expect(find.text('Deny'), findsNothing);
        api.permission('test');
        await t.pumpAndSettle();
        expect(
          find.textContaining('including future requests'),
          findsOneWidget,
        );
        await tap(t, 'Allow');
        expect(api.events.last, 'internetPermissionResponse');
        final prior = api.events.length;
        await t.tap(find.byTooltip('Actions').last);
        await t.pumpAndSettle();
        await tap(t, 'Block internet access');
        await tap(t, 'Cancel');
        expect(api.events, hasLength(prior));
        await t.tap(find.byTooltip('Actions').last);
        await t.pumpAndSettle();
        await tap(t, 'Block internet access');
        await tap(t, 'Confirm');
        expect(api.events, hasLength(prior + 1));
        expect(api.events.last, 'internetPermissionResponse');
        api.permission('test');
        await t.pumpAndSettle();
        expect(find.text('Allow'), findsNothing);
        await tap(t, 'Deny');
        expect(api.events.last, 'internetPermissionResponse');
        await t.tap(find.byTooltip('Actions').last);
        await t.pumpAndSettle();
        expect(find.text('Delete'), findsNothing);
        await tap(t, 'Rename');
        await t.enterText(
          find
              .descendant(
                of: find.byType(AlertDialog),
                matching: find.byType(TextField),
              )
              .first,
          'Renamed fixture',
        );
        await tap(t, 'Continue');
        await tap(t, 'Cancel');
        expect(api.events, isNot(contains('renameThreadFromMenu')));
        expect(find.text('Allow'), findsNothing);
        expect(find.text('Synthetic prompt'), findsOneWidget);
        final before = List.of(api.events);
        api.patch({
          'chat.messages': [
            {
              'role': 'assistant',
              'parts': [
                {
                  'kind': 'future-kind',
                  'url': 'https://fixture.invalid/api/inference/item',
                  'text': 'Unknown content',
                },
              ],
            },
          ],
        });
        await t.pumpAndSettle();
        expect(
          find.text('Part of this reply cannot be displayed'),
          findsOneWidget,
        );
        expect(find.text('Draft in Assistant'), findsNothing);
        expect(find.text('Open file'), findsNothing);
        api.patch({
          'chat.messages': [
            {'role': 'user', 'content': 'Unrelated message'},
            {
              'role': 'assistant',
              'content': 'Check the queue for Training',
              'parts': [
                {
                  'kind': 'tool',
                  'toolName': 'fixture',
                  'output': 'Unselected tool output',
                },
              ],
            },
          ],
        });
        await t.pumpAndSettle();
        await tap(t, 'Draft in Assistant');
        final review = find.byType(AlertDialog);
        final entry = find.descendant(
          of: review,
          matching: find.byType(TextField),
        );
        expect(
          t.widget<TextField>(entry).controller!.text,
          'Check the queue for Training',
        );
        expect(
          find.text('Only this excerpt moves. No automatic send.'),
          findsOneWidget,
        );
        await t.enterText(entry, 'Explain the wait for Training');
        await tap(t, 'Use draft');
        expect(find.text('Explain the wait for Training'), findsOneWidget);
        expect(find.text('Unrelated message'), findsNothing);
        expect(api.events, before);
        await t.pageBack();
        await t.pumpAndSettle();
        expect(find.text('Synthetic prompt'), findsOneWidget);
        expect(api.writes, isEmpty);
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(platform),
    );
    testWidgets('Folder links protect expired invitations $platform', (
      t,
    ) async {
      final api = WorkspaceFixture();
      await home(
        t,
        api,
        phone:
            platform == TargetPlatform.android ||
            platform == TargetPlatform.iOS,
      );
      await tap(t, 'Research data');
      final menu = find.descendant(
        of: find.widgetWithText(Card, 'dataset'),
        matching: find.byTooltip('Actions'),
      );
      await t.ensureVisible(menu);
      await t.pumpAndSettle();
      await t.tap(menu);
      await t.pumpAndSettle();
      await tap(t, 'Invitation links');
      expect(find.text('Copy link'), findsOneWidget);
      expect(find.textContaining('expired-example'), findsNothing);
      expect(find.text('Allow editing'), findsNothing);
      await tap(t, 'Make read only');
      await tap(t, 'Cancel');
      expect(api.writes, isEmpty);
      await t.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(platform));

    testWidgets('Concurrent edit keeps unsaved text $platform', (t) async {
      final api = WorkspaceFixture();
      await home(
        t,
        api,
        phone:
            platform == TargetPlatform.android ||
            platform == TargetPlatform.iOS,
      );
      await tap(t, 'Research data');
      final menu = find.descendant(
        of: find.widgetWithText(Card, 'report.txt'),
        matching: find.byTooltip('Actions'),
      );
      await t.ensureVisible(menu);
      await t.pumpAndSettle();
      await t.tap(menu);
      await t.pumpAndSettle();
      await tap(t, 'Edit text');
      await t.tap(find.byTooltip('Wrap lines'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byType(TextField).last,
        'first token${' ' * 200}last token',
      );
      await t.pumpAndSettle();
      final modifier =
          platform == TargetPlatform.macOS || platform == TargetPlatform.iOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await t.sendKeyDownEvent(modifier);
      await t.sendKeyEvent(LogicalKeyboardKey.keyF);
      await t.sendKeyUpEvent(modifier);
      await t.pumpAndSettle();
      final fields = find.byType(TextField);
      expect(t.widget<TextField>(fields.first).focusNode!.hasFocus, isTrue);
      await t.enterText(fields.first, 'token');
      await t.tap(find.byTooltip('Next match'));
      await t.pumpAndSettle();
      final editor = t.widget<TextField>(fields.last).controller!;
      expect(editor.selection.start, 6);
      await t.tap(find.byTooltip('Previous match'));
      await t.pumpAndSettle();
      expect(editor.selection.start, editor.text.lastIndexOf('token'));
      await t.tap(find.byTooltip('Wrap lines'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).last, 'unsaved changes');
      await t.pumpAndSettle();
      await tap(t, 'Save changes');
      await tap(t, 'Confirm');
      expect(find.textContaining('This file changed'), findsOneWidget);
      expect(find.text('unsaved changes'), findsOneWidget);
      await tap(t, 'Compare versions');
      expect(find.text('changed outside editor'), findsOneWidget);
      await tap(t, 'Back to editor');
      expect(api.reads, 2);
      expect(api.writes, isEmpty);
      await t.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(platform));
    testWidgets('Workspace navigation and isolation $platform', (t) async {
      final api = WorkspaceFixture();
      final state = await home(
        t,
        api,
        phone:
            platform == TargetPlatform.android ||
            platform == TargetPlatform.iOS,
      );
      await tap(t, 'Research data');
      expect(api.folders, ['nlp', 'nlp']);
      expect(find.text('dataset'), findsOneWidget);
      expect(find.text('report.txt'), findsOneWidget);
      expect(find.text('private'), findsNothing);
      expect(find.text('bad'), findsNothing);
      await tap(t, 'New folder');
      await t.enterText(find.byType(TextFormField), 'Folder');
      await t.pumpAndSettle();
      await tap(t, 'Continue');
      expect(find.text('/1/Folder'), findsOneWidget);
      await tap(t, 'Cancel');
      state.goSpace('b', 'Other', 5);
      await t.pumpAndSettle();
      expect(find.text('Other drive'), findsOneWidget);
      state.goSpace('nlp', 'Test workspace', 5);
      await t.pumpAndSettle();
      expect(find.text('dataset'), findsOneWidget);
      await tap(t, 'Shared');
      await tap(t, 'Shared by me');
      await tap(t, 'Shared with me');
      state.navigate(1);
      await t.pumpAndSettle();
      await tap(t, 'Applications');
      expect(find.text('Example tool'), findsOneWidget);
      await tap(t, 'Favorites');
      await tap(t, 'Discover');
      expect(find.text('All categories'), findsOneWidget);
      await tap(t, 'Stacks');
      expect(find.text('Fixture stack'), findsOneWidget);
      state.navigate(4);
      await t.pumpAndSettle();
      await tap(t, 'Networking');
      await tap(t, 'IP addresses');
      await tap(
        t,
        find.text('Networks').evaluate().isEmpty
            ? 'Private networks'
            : 'Networks',
      );
      await tap(t, 'Usage');
      expect(find.text('Usage history'), findsOneWidget);
      await tap(t, '30 days');
      expect(find.text('Usage history'), findsOneWidget);
      await tap(t, 'Allocations');
      await tap(t, 'Choose model');
      expect(find.text('Fixture model'), findsOneWidget);
      await tap(t, 'Licenses');
      expect(find.text('Model solver'), findsOneWidget);
      await tap(t, 'AI');
      await tap(t, 'Fixture model');
      await tap(t, 'Compare models');
      expect(find.text('Grounded answers'), findsOneWidget);
      expect(
        find.text('Correct replies in a synthetic corpus.'),
        findsOneWidget,
      );
      expect(find.text('87%'), findsOneWidget);
      expect(find.text('0.00012 credits'), findsNWidgets(2));
      await t.ensureVisible(find.text('Input per million'));
      await t.pumpAndSettle();
      expect(find.text('0.00015 credits'), findsNWidgets(2));
      expect(find.text('0 credits'), findsOneWidget);
      expect(find.text('Unavailable'), findsWidgets);
      expect(find.textContaining('NaN'), findsNothing);
      expect(find.text('0%'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Fixture model'), findsOneWidget);
      await tap(t, 'Workspace chat');
      expect(find.text('Test conversation'), findsOneWidget);
      expect(api.writes, isEmpty);
      await t.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(platform));
  }
  testWidgets(
    'Workspace chat round-trips typed settings and clears the system prompt',
    (t) async {
      final api = WorkspaceFixture();
      final options = [
        {
          'name': 'Fixture model',
          'reasoningEfforts': [
            {'name': 'Fast', 'value': 'low'},
          ],
        },
      ];
      api.chatState.addAll({
        'models': options,
        'chat.systemPrompt': 'Previous prompt',
      });
      final state = await home(t, api, phone: true);
      state.navigate(4);
      await t.pumpAndSettle();
      for (final label in [
        'AI',
        'Workspace chat',
        'Test conversation',
        'Open workspace chat',
      ]) {
        await tap(t, label);
      }
      Future<void> settings({bool advanced = false}) async {
        await t.tap(find.byTooltip('Actions').last);
        await t.pumpAndSettle();
        await tap(t, 'Settings');
        if (advanced) await tap(t, 'Advanced settings');
      }

      const fields = [
        ('streaming', 'Stream replies', true),
        ('maxCompletionTokens', 'Output tokens', 812),
        ('topP', 'Top P', 0.8),
        ('temperature', 'Temperature (0–2)', 0.0),
        ('systemPrompt', 'System prompt', ''),
        ('reasoningEffort', 'Reasoning', 'low'),
        ('presencePenalty', 'Presence penalty (−2 to 2)', -1.0),
        ('frequencyPenalty', 'Frequency penalty (−2 to 2)', 0.5),
        ('logprobs', 'Log probabilities', true),
        ('topLogprobs', 'Top log probabilities (0–20)', 6),
      ];
      for (final (i, (field, label, value)) in fields.indexed) {
        final key = 'chat.$field';
        await settings(advanced: i >= 6);
        await tap(t, label);
        if (field == 'reasoningEffort') {
          api.patch({'models': []});
          await t.pumpAndSettle();
          await tap(t, 'Fast');
          expect(api.inputBodies, hasLength(i));
          api.patch({'models': options});
          await t.pumpAndSettle();
          await settings();
          await tap(t, label);
          await tap(t, 'Fast');
        } else if (value is! bool) {
          await t.enterText(find.byType(TextFormField).last, '$value');
          await t.pumpAndSettle();
          await tap(t, 'Continue');
        }
        expect(api.inputBodies, hasLength(i + 1), reason: field);
        expect(api.inputBodies.last, [
          ...codec.text(key),
          ...codec.text(key),
          ...codec.encodeFixture(value),
        ], reason: field);
        api.chatState[key] = value;
        api.patch({key: value});
        await t.pumpAndSettle();
      }
      api.channels.last.close();
      await t.pumpAndSettle();
      await tap(t, 'Disconnected · Reload without resending');
      await tap(t, 'Reconnect');
      await settings(advanced: true);
      for (final (field, label, value) in fields) {
        if (value is bool) {
          expect(
            t
                .widget<SwitchListTile>(
                  find.widgetWithText(SwitchListTile, label),
                )
                .value,
            value,
          );
        } else if (field == 'systemPrompt') {
          expect(find.text('Previous prompt'), findsNothing);
        } else {
          expect(find.text('$value'), findsWidgets, reason: field);
        }
      }
      expect(api.inputBodies, hasLength(fields.length));
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Late folder response cannot follow workspace changes', (
    t,
  ) async {
    final api = WorkspaceFixture()..deferred = Completer<Json>();
    final state = await home(t, api);
    await t.tap(find.text('Research data'));
    await t.pump();
    state.goSpace('b', 'Other', 5);
    await t.pumpAndSettle();
    api.deferred!.complete({
      'items': [
        {
          'id': '/1/stale',
          'status': {'type': 'FILE'},
        },
      ],
    });
    await t.pumpAndSettle();
    expect(find.text('Other drive'), findsOneWidget);
    expect(find.text('stale'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Workspace advanced settings reject stale changes and send a fresh toggle once',
    (t) async {
      final api = WorkspaceFixture();
      final state = await home(t, api, phone: true);
      state.navigate(4);
      await t.pumpAndSettle();
      for (final label in [
        'AI',
        'Workspace chat',
        'Test conversation',
        'Open workspace chat',
      ]) {
        await tap(t, label);
      }
      Future<void> settings() async {
        await t.tap(find.byTooltip('Actions').last);
        await t.pumpAndSettle();
        await tap(t, 'Settings');
        expect(find.text('Log probabilities'), findsNothing);
        await tap(t, 'Advanced settings');
      }

      await settings();
      api.channels.last.add([
        19,
        ...List.filled(16, 0),
        0,
        0,
        0,
        1,
        ...codec.text('chat.logprobs'),
        1,
        1,
      ]);
      await t.pumpAndSettle();
      await tap(t, 'Log probabilities');
      expect(api.events, ['openThread']);
      await settings();
      await tap(t, 'Log probabilities');
      expect(api.events, ['openThread', 'chat.logprobs']);
      await t.pumpWidget(const SizedBox());
    },
  );
  test('UCX mount, streaming patch, deletion, ping and malformed frames', () {
    final session = UcxSession();
    List<int> frame(int type) => [type, ...List.filled(16, 0)];
    final count = codec.count, text = codec.text;
    expect(session.hello().first, 1);
    session.receive([
      ...frame(18),
      ...text('test'),
      ...text(''),
      ...text(''),
      ...count(0),
      ...text(''),
      0,
      ...count(0),
      ...count(1),
      ...text('chat.modelId'),
      4,
      ...text('demo'),
    ]);
    expect(session.ready, isTrue);
    expect(session.model['chat.modelId'], 'demo');
    session.receive([
      ...frame(19),
      ...count(1),
      ...text('chat.streaming'),
      1,
      1,
    ]);
    expect(session.model['chat.streaming'], true);
    session.receive([...frame(19), ...count(1), ...text('chat.streaming'), 0]);
    expect(session.model.containsKey('chat.streaming'), false);
    expect(session.receive(frame(2))!.first, 3);
    expect(session.input('chat.modelId', 'demo').first, 20);
    expect(
      session.click('chatComposer', {
        'prompt': 'Hello',
        'attachments': [],
      }).first,
      17,
    );
    expect(() => session.receive([19, 0]), throwsFormatException);
  });
  test('Workspace streaming preference does not block sending or replace other threads', () {
    final session = UcxSession();
    session.model.addAll({
      'chat.streaming': true,
      'currentThreadId': 'first',
      'chat.messages': [
        {'role': 'user', 'content': 'question'},
        {'role': 'assistant', 'messageIndex': 1, 'content': 'answer'},
      ],
    });
    expect(session.generating, isFalse);
    session.model.addAll({
      'chat.streamingThreadId': 'second',
      'chat.streamingMessages': [
        {'role': 'assistant', 'messageIndex': 1, 'content': 'partial'},
      ],
    });
    expect(session.messages.last['content'], 'answer');
    session.model['chat.streamingThreadId'] = 'first';
    expect(session.generating, isTrue);
    expect(session.messages.map((e) => e['content']), ['question', 'partial']);
  });
}
