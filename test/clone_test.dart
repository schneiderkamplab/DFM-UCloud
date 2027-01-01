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
    expectSync(project, 'lab');
    if (path == 'jobs/retrieve') {
      source['specification']['application']['version'] = 'Nov2026';
      source['specification']['resources'] = <Json>[
        {'type': 'file', 'path': '/1/data', 'readOnly': false},
      ];
      source['status']['resolvedApplication']['invocation']['parameters'] =
          <Json>[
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
      expectSync(body?['application'], {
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
      expectSync(path, 'jobs');
      creates.add((body['items'] as List).single);
      if (creates.length == 1) throw DuplicateJob();
      return {
        'responses': [
          {'id': 'synthetic'},
        ],
      };
    }
    return super.request(path, project: project, query: query);
  }
}

class _NetworkClone extends CloneApi {
  bool occupied = false;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'networkips/retrieve' || path == 'ingresses/retrieve') {
      expectSync(project, 'lab');
      final id = query['id'];
      return {
        'id': id,
        'owner': {'project': project},
        'specification': {
          'product': {'provider': 'ucloud'},
        },
        'status': {
          'state': 'READY',
          'boundTo': [
            if (id == 'busy' || (id == 'free' && occupied)) 'another',
          ],
        },
      };
    }
    final result = await super.request(
      path,
      project: project,
      body: body,
      query: query,
    );
    if (path == 'jobs/retrieve') {
      result['specification']['resources'].addAll(<Json>[
        {'type': 'network', 'id': 'free'},
        {'type': 'network', 'id': 'busy'},
      ]);
      result['specification']['parameters']['link'] = {
        'type': 'ingress',
        'id': 'domain',
      };
      result['status']['resolvedApplication']['invocation']['parameters'].add(
        <String, dynamic>{
          'name': 'link',
          'type': 'ingress',
          'title': 'Public link',
          'optional': true,
        },
      );
    }
    return result;
  }
}

void main() {
  for (final occupied in [false, true]) {
    testWidgets(
      'Clone retains free IP and link, omits occupied IP and rechecks before launch (changed: $occupied)',
      (t) async {
        final api = _NetworkClone();
        await t.pumpWidget(
          MaterialApp(home: Launch(api, 'lab', 'Example lab', sourceId: '1')),
        );
        await t.pumpAndSettle();
        Future<void> tap(String label) async {
          final f = find.text(label).last;
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        expect(find.textContaining('Public IP (unavailable)'), findsWidgets);
        await tap('Review launch');
        api.occupied = occupied;
        await tap('Start job');
        if (occupied) {
          expect(api.creates, isEmpty);
          expect(
            find.textContaining('Public IP no longer available'),
            findsWidgets,
          );
        } else {
          final request = api.creates.single;
          expect(request['parameters']['link']['id'], 'domain');
          expect(
            rows(request['resources'])
                .where((v) => v['type'] == 'network')
                .map((v) => v['id']),
            ['free'],
          );
        }
      },
    );
  }
  cloneSubmissionTests();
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
      await tap('Edit');
      await tap('Read only');
      await tap('Save folder');
      await tap('Review launch');
      expect(api.creates, isEmpty);
      await tap('Start job');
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

void cloneSubmissionTests() {
  for (final (flag, fallback, host) in <(bool?, bool?, String?)>[
    (true, false, 'train-01'),
    (false, true, 'train-02'),
    (null, true, null),
    (null, null, null),
  ]) {
    testWidgets(
      'Clone preserves name, hostname and SSH ($flag, export $fallback)',
      (t) async {
        final api = CloneApi();
        final spec = api.source['specification'] as Json;
        if (host != null) spec['hostname'] = host;
        if (flag == null) {
          spec.remove('sshEnabled');
        } else {
          spec['sshEnabled'] = flag;
        }
        api.source['status']['jobParametersJson'] = {
          'request': {'sshEnabled': fallback},
        };
        final enabled = flag ?? fallback ?? false;
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      cloneJob(context, api, 'lab', 'Fixture', api.source),
                  child: const Text('Clone'),
                ),
              ),
            ),
          ),
        );
        Future<void> tap(String caption) async {
          await t.tap(find.text(caption));
          await t.pumpAndSettle();
        }

        await tap('Clone');
        expect(find.text('Example'), findsOneWidget);
        expect(
          t
              .widget<SwitchListTile>(
                find.widgetWithText(SwitchListTile, 'Enable SSH'),
              )
              .value,
          enabled,
        );
        await tap('Review launch');
        expect(
          find.textContaining('SSH ${enabled ? 'on' : 'off'}'),
          findsOneWidget,
        );
        if (host != null) {
          expect(find.textContaining('Hostname · $host'), findsOneWidget);
        }
        expect(api.creates, isEmpty);
        await tap('Start job');
        expect(api.creates, hasLength(1));
        await tap('Confirm');
        expect(api.creates, hasLength(2));
        for (final item in api.creates) {
          expect(item['name'], 'Example');
          expect(item.containsKey('hostname'), host != null);
          expect(item['hostname'], host);
          expect(item['sshEnabled'], enabled);
        }
        expect(api.creates.last, {
          ...api.creates.first,
          'allowDuplicateJob': true,
        });
        await t.pumpWidget(const SizedBox());
        api.close();
      },
    );
  }
}
