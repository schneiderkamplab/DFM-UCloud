import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/agent.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/connections.dart';

final source = Preview.job('41', 'Example', 'terminal-ubuntu', 'RUNNING');
final view = AgentView(
  'Lab',
  true,
  [source],
  [],
  DateTime.utc(2026),
  connections: {
    '41': JobConnections(source, [
      {
        'status': {
          'ipAddress': '192.0.2.3',
          'boundTo': ['41'],
        },
        'specification': {
          'firewall': {
            'openPorts': [
              {'start': 443, 'protocol': 'TCP'},
            ],
          },
        },
      },
    ]).agentData,
  },
);
Json call(AgentJobs access, String tool, Json args) => dispatch(
  {
    'id': 1,
    'method': 'tools/call',
    'jsonrpc': '2.0',
    'params': {'name': tool, 'arguments': args},
  },
  view,
  access,
)!;
Json result(Json reply) => jsonDecode(reply['result']['content'].first['text']);
void main() {
  testWidgets(
    'Machine type and GPUs per node select an exact catalog product',
    (t) async {
      final api = Preview();
      Json? selected;
      final products = <Json>[
        for (final count in [1, 4])
          {
            'category': {'provider': 'ucloud', 'name': 'gpu'},
            'gpuModel': 'NVIDIA B200',
            'gpu': count,
            'name': 'B200-$count',
          },
      ];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: StatefulBuilder(
                builder: (c, update) => MachinePicker(
                  api: api,
                  project: null,
                  products: products,
                  selected: selected,
                  replicas: '2',
                  onNodes: (_) {},
                  onSelected: (v) => update(() => selected = v),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(String label) async {
        await t.tap(find.text(label).last);
        await t.pumpAndSettle();
      }

      await tap('Machine type');
      await tap('ucloud / gpu · NVIDIA B200');
      await t.tap(find.byType(DropdownButtonFormField<int>));
      await t.pumpAndSettle();
      await tap('4');
      expect(selected?['name'], 'B200-4');
      expect(find.textContaining('8 GPUs'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  test('Cancellation stays final on a repeated agent request', () async {
    var opens = 0;
    final access = AgentJobs(
      open: (r) async {
        opens++;
        return null;
      },
    );
    final args = <String, dynamic>{
      'requestId': 'once',
      'application': 'terminal-ubuntu',
    };
    call(access, AgentJobs.start, args);
    await Future<void>.delayed(Duration.zero);
    expect(result(call(access, AgentJobs.start, args))['state'], 'cancelled');
    expect(opens, 1);
  });

  test('Job details require scoped permission, return structured ports and exclude raw job data', () {
    source['logs'] = 'private';
    expect(
      call(AgentJobs(), AgentJobs.detail, {'jobId': '41'})['error'],
      isNotNull,
    );
    final scope = AgentJobs(details: true);
    expect(
      call(scope, AgentJobs.detail, {'jobId': '42'})['result']['isError'],
      true,
    );
    final data = result(call(scope, AgentJobs.detail, {'jobId': '41'}));
    expect(data['connections']['ports']['WEB'], 8888);
    expect(data['connections']['sshPort'], 22441);
    expect(data['connections']['publicIps'].single['address'], '192.0.2.3');
    expect(data['connections']['publicIps'].single['openPorts'], ['443/TCP']);
    for (final excluded in ['private', 'updates', 'threads', 'logs']) {
      expect(jsonEncode(data), isNot(contains(excluded)));
    }
    expect(
      call(scope, AgentJobs.clone, {'jobId': '41', 'requestId': '1'})['error'],
      isNotNull,
    );
  });
  test('Agent requests have one review, reject workspace overrides, and report resulting ID', () async {
    final pending = Completer<String?>();
    int opened = 0;
    final scope = AgentJobs(
      open: (r) {
        opened++;
        return pending.future;
      },
    );
    final args = <String, dynamic>{
      'requestId': 'r1',
      'jobId': '41',
      'nodes': 2,
    };
    for (final bad in [
      {'project': 'other'},
      {'nodes': 0},
      {'allowDuplicateJob': true},
      {
        'parameters': {
          'x': {'type': 'file'},
        },
      },
    ]) {
      expect(
        call(scope, AgentJobs.clone, {...args, ...bad})['error'],
        isNotNull,
      );
    }
    expect(
      call(scope, AgentJobs.clone, {
        ...args,
        'jobId': 'x',
      })['result']['isError'],
      true,
    );
    for (var i = 0; i < 2; i++) {
      expect(
        result(call(scope, AgentJobs.clone, args))['state'],
        'pending_review',
      );
    }
    expect(opened, 1);
    expect(
      call(scope, AgentJobs.clone, {...args, 'nodes': 3})['error'],
      isNotNull,
    );
    expect(
      call(scope, AgentJobs.start, {
        'application': 'terminal-ubuntu',
        'requestId': 'r2',
      })['result']['isError'],
      true,
    );
    pending.complete('demo-id');
    await pending.future;
    expect(
      result(call(scope, AgentJobs.status, {'requestId': 'r1'}))['jobId'],
      'demo-id',
    );
  });
  for (final clone in [false, true]) {
    testWidgets(
      'MCP ${clone ? "clone" : "start"} review in demo checks authorization before submit',
      (t) async {
        final api = Preview();
        var active = true;
        final proposal = JobRequest(clone ? AgentJobs.clone : AgentJobs.start, {
          'requestId': 'ticket',
          'name': 'Agent test',
          'nodes': 2,
          'hours': 3,
          'ssh': true,
          if (clone) ...{
            'jobId': '41',
            'parameters': {'threads': 9},
          } else ...{
            'application': 'terminal-ubuntu',
            'version': 'Nov2026',
          },
          'product': {'provider': 'ucloud', 'category': 'uc', 'id': 'uc-4'},
        });
        await t.pumpWidget(
          MaterialApp(
            home: Launch(
              api,
              null,
              'Lab',
              proposal: proposal,
              sourceId: proposal.arguments['jobId'],
              authorized: () => active,
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('Agent test'), findsOneWidget);
        expect(find.text('ucloud / uc / uc-4'), findsOneWidget);
        if (clone) {
          expect(find.text('9'), findsOneWidget);
        } else {
          expect(find.textContaining('Nov2026'), findsOneWidget);
        }
        final review = find.text('Review launch');
        await t.ensureVisible(review);
        await t.pumpAndSettle();
        await t.tap(review);
        await t.pumpAndSettle();
        expect(find.textContaining('Approve agent job'), findsOneWidget);
        expect(api.jobs, isEmpty);
        active = clone;
        await t.tap(find.text('Confirm'));
        await t.pumpAndSettle();
        if (clone) {
          expect(api.jobs.single['specification']['name'], 'Agent test');
        } else {
          expect(api.jobs, isEmpty);
          expect(find.textContaining('Agent access ended'), findsOneWidget);
        }
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'Drive name changes preserve the relative mount and write an ID path',
    (t) async {
      final item = <String, dynamic>{'path': '/1/data'};
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DrivePath(item, const {
              '1': 'Research',
              '2': 'Results',
            }, 'Folder'),
          ),
        ),
      );
      expect(find.text('data'), findsOneWidget);
      await t.tap(find.textContaining('Research'));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('Results').last);
      await t.pumpAndSettle();
      expect(item['path'], '/2/data');
      await t.enterText(find.byType(TextFormField), 'other');
      expect(item['path'], '/2/other');
    },
  );
}
