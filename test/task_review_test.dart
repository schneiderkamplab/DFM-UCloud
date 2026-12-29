import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/apple_transport.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/workspace_links.dart';

import 'workspace_fixture.dart';

class _Feed extends WorkspaceFixture {
  final streams = <StreamController<String>>[];
  final operations = <Json>[];
  @override
  Future<JobFeed> notifications() async {
    final stream = StreamController<String>();
    streams.add(stream);
    return (messages: stream.stream, close: stream.close);
  }

  void event(
    int revision, {
    String state = 'RUNNING',
    bool allowed = true,
    String scope = 'nlp',
  }) {
    streams.last.add(
      jsonEncode({
        'messages': [
          {
            'type': 'TASK',
            'task': {
              'taskId': 2,
              'createdBy': user,
              'modifiedAt': revision,
              'provider': 'fixture',
              'meta': {'workspaceProject': scope, 'jobId': '42'},
              'status': {
                'title': 'Copying folder',
                'state': state,
                'progressPercentage': revision,
              },
              'specification': {'canPause': allowed, 'canCancel': allowed},
            },
          },
        ],
      }),
    );
  }

  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path != 'tasks/pauseOrCancel') {
      return super.request(path, project: project, body: body, query: query);
    }
    expect(project, 'nlp');
    operations.add(body!);
    return {};
  }
}

void main() {
  test('Task navigation resolves only exact application versions or numeric job ids', () {
    Json task(String state, String version, String job) => {
      'status': {'state': state},
      'meta': {
        'jobId': job,
        'application': {'name': 'app', 'version': version},
      },
    };
    expect(taskDestination(task('RUNNING', '1', '42')), (
      Destination.job,
      '42',
    ));
    expect(taskDestination(task('SUCCESS', '1', '42')), (
      Destination.app,
      'app:1',
    ));
    expect(taskDestination(task('SUCCESS', '1?url', '/elsewhere')), isNull);
  });
  testWidgets(
    'A live task rechecks pause rights, rejects replay and waits for a new state',
    (t) async {
      final api = _Feed();
      await t.binding.setSurfaceSize(const Size(1180, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(home: Home(api, () {})));
      await t.pumpAndSettle();
      final dynamic home = t.state(find.byType(Home));
      home.goSpace('nlp', 'Test workspace', 5);
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.tap(f.first);
        await t.pumpAndSettle();
      }

      await tap(find.byTooltip('Quick find').hitTestable());
      await t.enterText(
        find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(TextField),
            )
            .first,
        'Background tasks',
      );
      await t.pumpAndSettle();
      await tap(find.widgetWithText(ListTile, 'Background tasks'));
      api.event(1, scope: 'other');
      await t.pumpAndSettle();
      expect(find.text('Copying folder'), findsNothing);
      api.event(2);
      await t.pumpAndSettle();
      await tap(find.text('Copying folder'));
      expect(find.text('View job'), findsOneWidget);
      await tap(find.text('Pause'));
      api.event(3, allowed: false);
      await t.pumpAndSettle();
      await tap(find.text('Pause task'));
      expect(api.operations, isEmpty);
      api.event(4);
      await t.pumpAndSettle();
      await tap(find.text('Pause'));
      await tap(find.text('Pause task'));
      api.event(5);
      await t.pumpAndSettle();
      expect(find.textContaining('Change unconfirmed'), findsOneWidget);
      expect(find.text('Pause'), findsNothing);
      api.event(6, state: 'SUSPENDED');
      await t.pumpAndSettle();
      expect(find.text('Resume'), findsOneWidget);
      await tap(find.text('Resume'));
      await api.streams.last.close();
      await t.pumpAndSettle();
      await tap(find.text('Resume task'));
      expect(api.operations, [
        {'id': 2, 'requestedState': 'SUSPENDED'},
      ]);
      expect(find.text('Disconnected · Retry'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
}
