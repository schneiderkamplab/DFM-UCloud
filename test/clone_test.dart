import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/draft.dart';

class CloneApi extends Preview {
  final creates = <Json>[];
  final Json source = jsonDecode(
    jsonEncode(Preview.job('1', 'Example', 'terminal-ubuntu', 'RUNNING')),
  );
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    expect(project, 'lab');
    if (path == 'jobs/retrieve') {
      source['specification']['application']['version'] = 'Nov2026';
      source['specification']['resources'] = [
        {'type': 'file', 'path': '/1/data', 'readOnly': false},
      ];
      source['status']['resolvedApplication']['invocation']['parameters'] = [
        {
          'name': 'threads',
          'title': 'CPU threads',
          'type': 'integer',
          'min': 1,
          'max': 16,
        },
        {
          'name': 'debug',
          'title': 'Enable debugging',
          'optional': true,
          'type': 'boolean',
        },
      ];
      return source;
    }
    if (path == 'jobs/requestDynamicParameters') {
      expect(body?['application'], {
        'name': 'terminal-ubuntu',
        'version': 'Nov2026',
      });
      return {
        'parametersByProvider': {
          'ucloud': [
            {
              'name': 'mode',
              'title': 'Startup mode',
              'type': 'enumeration',
              'defaultValue': 'basic',
              'options': [
                {'name': 'Basic', 'value': 'basic'},
                {'name': 'Full', 'value': 'full'},
              ],
            },
          ],
        },
      };
    }
    if (body != null) {
      expect(path, 'jobs');
      creates.add((body['items'] as List).single);
      throw DuplicateJob();
    }
    return super.request(path, project: project, query: query);
  }
}

void main() {
  testWidgets(
    'Edit terminal clone and cancel after simulated duplicate without automatic retry',
    (t) async {
      final api = CloneApi();
      await t.pumpWidget(
        MaterialApp(home: Launch(api, 'lab', 'Example lab', sourceId: '1')),
      );
      await t.pumpAndSettle();
      Future<void> tap(String label) async {
        final f = find.text(label).last;
        await t.pumpAndSettle();
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      expect(find.text('CPU threads'), findsOneWidget);
      expect(find.text('Parameters (JSON)'), findsNothing);
      final field = find.byKey(const ValueKey('option-threads'));
      await t.enterText(field, '17');
      await tap('Review launch');
      expect(find.text('CPU threads must be at most 16.'), findsOneWidget);
      expect(api.creates, isEmpty);
      await t.enterText(field, '8');
      await tap('Basic');
      await tap('Full');
      await tap('Enable debugging');
      await tap('Enable debugging');
      await tap('Read only');
      await tap('Review launch');
      expect(api.creates, isEmpty);
      await tap('Confirm');
      expect(find.text('Start a duplicate job?'), findsOneWidget);
      await tap('Cancel');
      final spec = api.creates.single;
      expect(spec['allowDuplicateJob'], isNull);
      expect(spec['parameters']['threads']['value'], 8);
      expect(spec['parameters']['mode'], {'type': 'text', 'value': 'full'});
      expect(spec['parameters']['debug']['value'], true);
      expect(spec['resources'].single['readOnly'], true);
      expect(
        api.source['specification']['resources'].single['readOnly'],
        false,
      );
      expect(api.source['specification']['parameters']['threads']['value'], 4);
    },
  );
  test('Provider-specific inputs are isolated when changing machines', () {
    final opts = JobOptions()
      ..byProvider = {
        'a': [
          {'name': 'flag', 'type': 'boolean'},
        ],
      };
    opts.values['flag'] = {'type': 'boolean', 'value': true};
    final a = {
          'category': {'provider': 'a'},
        },
        b = {
          'category': {'provider': 'b'},
        };
    opts.changeMachine(a, b);
    expect(opts.validated(b), isEmpty);
    opts.changeMachine(b, a);
    expect(opts.validated(a)['flag']['value'], true);
  });
}
