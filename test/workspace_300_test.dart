import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/ucx.dart';

class _Fixture extends Preview {
  final writes = <String>[];
  int dependencyReads = 0;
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
    if (body != null) writes.add(path);
    switch (path) {
      case 'files/browse':
        folders.add(project);
        if (deferred != null) return deferred!.future;
        if (query['next'] == null) {
          return {
            'items': [
              for (final id in ['/1/dataset', '/2/private', '/1/../bad'])
                {
                  'id': id,
                  'status': {'type': 'DIRECTORY'},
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
      case 'accounting/v2/usage/retrieve':
        return {
          'reports': [
            {
              'title': 'Usage history',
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
              'activeQuota': 100,
              'activeUsage': 1,
            },
          ],
        };
      case 'jobs/inference/retrieveModels':
        return {
          'providerId': 'fixture',
          'models': [
            {
              'name': 'Fixture model',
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

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  Future<dynamic> home(
    WidgetTester t,
    _Fixture api, {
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

  testWidgets(
    'Cancel leaves the resource alone and a new dependency blocks release',
    (t) async {
      final api = _Fixture();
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
    testWidgets('Workspace navigation and isolation $platform', (t) async {
      final api = _Fixture();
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
      expect(find.text('Fixture model'), findsOneWidget);
      await tap(t, 'Workspace chat');
      expect(find.text('Test conversation'), findsOneWidget);
      expect(api.writes, isEmpty);
      await t.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(platform));
  }
  testWidgets('Late folder response cannot follow workspace changes', (
    t,
  ) async {
    final api = _Fixture()..deferred = Completer<Json>();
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
  test('UCX mount, streaming patch, deletion, ping and malformed frames', () {
    final session = UcxSession();
    List<int> frame(int type) => [type, ...List.filled(16, 0)];
    List<int> count(int n) =>
        (ByteData(4)..setUint32(0, n)).buffer.asUint8List();
    List<int> text(String value) => [
      ...count(value.length),
      ...value.codeUnits,
    ];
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
