import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/agent.dart';
import 'package:ucloud_app/allocation.dart';
import 'package:ucloud_app/chat_engine.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/observations.dart';
import 'package:ucloud_app/project_data.dart';
import 'package:ucloud_app/status.dart';

const spaces = {'personal': 'Personal', 'a': 'DFM', 'b': 'Mimir', 'c': 'Mimir'};
final expiry = DateTime.parse('2026-03-29T01:30:00+01:00');

class _Fixture extends Preview {
  @override
  bool get demo => false;
  final reads = <String?>[];
  String? unavailable;
  bool write = false;
  final category = {
    'name': 'uc',
    'productType': 'COMPUTE',
    'provider': 'ucloud',
    'accountingFrequency': 'PERIODIC_HOUR',
    'accountingUnit': {'name': 'credits'},
  };
  Json get drive => {
    'id': 'drive',
    'specification': {
      'title': 'Corpus',
      'product': {'provider': 'ucloud'},
    },
    'permissions': {
      'myself': ['READ'],
    },
  };
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (body != null) {
      write = true;
      throw const FormatException();
    }
    reads.add(project);
    if (unavailable != null && unavailable == project) {
      throw const FormatException();
    }
    final state = query['filterState'];
    final current = project == null ? 'IN_QUEUE' : 'RUNNING';
    Json job(String id, String state, String? owner) {
      final j = Preview.job(id, 'Training', 'Train', state);
      j['owner'] = {
        'project': owner,
        'createdBy': owner == 'b' ? 'lee' : 'alex',
      };
      j['status']['expiresAt'] = expiry.millisecondsSinceEpoch;
      return j;
    }

    return switch (path) {
      'jobs/browse' => {
        'items': [
          if (state == null) job('22', 'SUCCESS', project),
          if (project != 'c' && current == state)
            job(
              project == null
                  ? '41'
                  : project == 'a'
                  ? '23'
                  : '42',
              current,
              project,
            ),
          job('999', state ?? 'SUCCESS', 'unshared'),
        ],
        'next': state == null ? 'more' : null,
      },
      'products/v2/browse' => {
        'items': [
          for (final n in [1, 2])
            {
              'name': n == 1 ? 'uc-16' : 'slice',
              'category': category,
              'gpu': 4,
              'memoryInGigs': 512,
              'fraction': {'denominator': n},
              if (n == 1) 'price': 4,
            },
        ],
      },
      'accounting/v2/browseWallets' => {
        'items': [
          {'paysFor': category, 'quota': 100, 'totalUsage': 60},
        ],
      },
      'files/collections/browse' => {
        'items': [drive],
      },
      'files/collections/retrieve' => drive,
      'files/retrieve' => {'id': query['id']},
      _ => throw const FormatException(),
    };
  }
}

void main() {
  late _Fixture api;
  late ProjectData data;
  late ChatEngine chat;
  late bool live;
  setUp(() {
    api = _Fixture();
    data = ProjectData(api, spaces, true);
    live = true;
    final router = AgentProjects(
      spaces,
      read: data.read,
      availability: data.availability,
      machines: data.machines,
      inspectData: data.inspect,
      create: (_) => AgentJobs(details: true),
    );
    chat = ChatEngine(
      router,
      'fixture',
      (_) async => throw const FormatException(),
      () => live,
      (_) {},
    );
  });
  tearDown(() => expect(api.write, false));
  Future<Json> inspect(String section, [Json fields = const {}]) => chat.invoke(
    AgentProjects.inspect,
    {'projectId': 'a', 'section': section, ...fields},
  );
  test(
    'Job lists respect owners, subsets, failures and workspace boundaries',
    () async {
      final report = await chat.invoke(AgentProjects.allJobs, {
        'mine': true,
        'state': 'RUNNING',
      });
      expect(report['complete'], true);
      expect(report['workspacesChecked'], 4);
      final scope = rows(report['workspaces']).single;
      expect(scope['projectId'], 'a');
      expect(rows(scope['jobs']).single['id'], '23');
      api.unavailable = 'b';
      final partial = await chat.invoke(AgentProjects.allJobs, {
        'projectIds': ['b', 'c'],
      });
      expect(partial['complete'], false);
      expect(rows(partial['workspaces']).single['error'], 'Unavailable');
      api.reads.clear();
      for (final args in <Json>[
        {
          'projectIds': ['unshared'],
        },
        {'mine': 'true'},
        {'state': 'NEW'},
        {'projectId': 'a'},
      ]) {
        expect(
          (await chat.invoke(AgentProjects.allJobs, args))['error'],
          isNotNull,
        );
      }
      expect(api.reads, isEmpty);
    },
  );
  test('1–3. Overall counts, duplicate titles, explicit subset, partial and revoked access', () async {
    final report = await chat.invoke(AgentProjects.counts, {});
    expect(report['totals'], {
      'running': 2,
      'runningMine': 1,
      'queued': 1,
      'queuedMine': 1,
    });
    expect(report['workspaces'].last['running'], 0);
    api.unavailable = 'b';
    final partial = await chat.invoke(AgentProjects.counts, {});
    expect(partial['totals'], isNull);
    expect(partial['workspaces'][2]['attemptedAt'], isNotNull);
    api.unavailable = null;
    api.reads.clear();
    final retry = await chat.invoke(AgentProjects.counts, {
      'projectIds': ['b'],
    });
    expect(retry['totals']['runningMine'], 0);
    expect(api.reads.toSet(), {'b'});
    expect(
      (await chat.invoke(AgentProjects.counts, {
        'projectIds': ['unshared'],
      }))['error'],
      isNotNull,
    );
    live = false;
    await expectLater(
      chat.invoke(AgentProjects.counts, {}),
      throwsA(isA<Problem>()),
    );
  });
  test(
    '4–5. Extension across DST, available credit, missing prices and VRAM',
    () async {
      final result = await inspect('prices', {
        'jobId': '23',
        'until': '2026-03-29T03:30:00+02:00',
      });
      expect(result['seconds'], 3600);
      expect(result['products'].single['estimatedTotal'], 4);
      expect(result['products'].single['remaining'], 40);
      expect(
        (await inspect('prices', {
          'jobId': '23',
          'until': '2026-03-29T03:30:00',
        }))['error'],
        isNotNull,
      );
      final options = (await inspect('prices', {'hours': 6}))['products'];
      expect(options.first['estimatedTotal'], 24);
      expect(options.first['gpuMemoryGBPerDevice'], isNull);
      expect(options.last['fractional'], true);
      expect(options.last['estimatedTotal'], isNull);
    },
  );
  test('6, 14 and 15. Queue and provider evidence does not include raw job logs or connection strings', () async {
    final result = await chat.invoke('ucloud_jobs', {'projectId': 'personal'});
    final job = result['jobs'].single;
    expect(job['queuePosition'], isNull);
    expect(job['product']['provider'], 'ucloud');
    expect(result['updatedAt'], isNotNull);
    expect(jsonEncode(result), isNot(contains('gateway.example.org')));
    expect(jsonEncode(result), isNot(contains('999')));
    expect(
      serviceEvents(
        '<div id="events"><div class="month">Upcoming</div><div class="hist"><div><h2>ucloud</h2><p class="period">Tomorrow</p></div></div></div>',
      ).single.period,
      'Tomorrow',
    );
  });
  test(
    '7. Eight GPU histories distinguish zero from missing measurements',
    () async {
      final now = DateTime.now().millisecondsSinceEpoch.toDouble();
      final history = Observations.of(api);
      history.capture('a', '23', 0, [
        for (final t in [now - 4000000, now - 30000, now - 1000])
          [
            t,
            1,
            1,
            0,
            0,
            0,
            0,
            for (var i = 0; i < 8; i++) ...[
              i == 0
                  ? 0
                  : i == 1
                  ? double.nan
                  : 95,
              1073741824,
            ],
          ],
      ]);
      final rank = (await inspect('gpu', {'jobId': '23'}))['ranks'].single;
      expect(rank['samples'], 2);
      final recent = await inspect('gpu', {'jobId': '23', 'hours': 0.005});
      expect(recent['ranks'].single['samples'], 1);
      expect(
        (await inspect('gpu', {
          'jobId': '23',
          'hours': 1,
        }))['ranks'].single['samples'],
        2,
      );
      for (final bad in [2, -1, 0, '1', null]) {
        expect(
          (await inspect('gpu', {'jobId': '23', 'hours': bad}))['error'],
          isNotNull,
        );
      }
      final devices = rank['devices'];
      expect(devices, hasLength(8));
      expect(devices[0]['computePercent']['max'], 0);
      expect(devices[1]['computePercent']['readings'], 0);
      expect(devices[7]['memoryGiB']['mean'], 1);
      expect((await inspect('gpu', {'jobId': '42'}))['error'], isNotNull);
    },
  );
  test(
    '8–9. No unsupported attribution or extrapolation across accounting resets',
    () async {
      final h = Observations.of(api);
      Allocation balance(int usage) => Allocation.from({
        'paysFor': api.category,
        'quota': 100,
        'totalUsage': usage,
      });
      for (var i = 0; i < 3; i++) {
        h.record('a', [balance(10 + i)], DateTime.utc(2026, 1, 1, i));
      }
      expect(h.trend('a', balance(12))['observedUsePerHour'], {
        'low': 1,
        'high': 1,
      });
      h.record('a', [balance(1)], DateTime.utc(2026, 1, 1, 3));
      expect(h.trend('a', balance(1))['observedUsePerHour'], isNull);
      expect(
        (await inspect('balances'))['scope'],
        contains('No historical attribution'),
      );
    },
  );
  test('10. Recent scoped sources support reviewed reruns without exposing parameters', () async {
    final past = await inspect('past');
    expect(past['partial'], true);
    expect(past['jobs'].single['id'], '22');
    expect(jsonEncode(past), isNot(contains('threads')));
    final view = await data.read('a', AgentJobs.clone);
    JobRequest? review;
    final jobs = AgentJobs(
      waived: {AgentJobs.clone},
      open: (r) async {
        review = r;
        return null;
      },
    );
    jobs.call(AgentJobs.clone, {'jobId': '22', 'requestId': 'rerun'}, view);
    expect(review!.rerun, true);
    expect(review!.automatic, false);
  });
  testWidgets(
    '11. Check both workspaces, compute credential, provider and access mode',
    (t) async {
      late BuildContext context;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const Scaffold();
            },
          ),
        ),
      );
      final router = buildMcpRouter(
        context,
        api,
        spaces,
        assistant: true,
        details: true,
        launches: true,
        grants: false,
        stops: false,
        waived: {},
        live: () => true,
        onSubmitted: (_, _, _) => fail('preview'),
      );
      final engine = ChatEngine(
        router,
        'fixture',
        (_) async => {},
        () => true,
        (_) {},
      );
      Future<Json> mount(String source, bool readOnly) =>
          engine.invoke(AgentProjects.storage, {
            'projectId': 'a',
            'sourceProjectId': source,
            'provider': 'ucloud',
            'path': '/drive/corpus',
            'readOnly': readOnly,
          });
      expect((await mount('b', true))['verified'], true);
      expect(api.reads, ['b', 'a', 'a']);
      expect((await mount('b', false))['verified'], false);
      expect((await mount('outside', true))['error'], isNotNull);
    },
  );
  test('12. Batch estimates and duplicate paths are read only', () async {
    final preview = await inspect('prices', {
      'hours': 1,
      'copies': 8,
      'outputPaths': [for (var i = 0; i < 8; i++) '/out/${i % 7}'],
    });
    expect(preview['products'].first['estimatedTotal'], 32);
    expect(preview['duplicatePaths'], ['/out/0']);
    expect(preview['existingFilesChecked'], false);
  });

  test('Truncation preserves verified scoped reads without accepting an incomplete action', () async {
    var count = 0;
    final engine = ChatEngine(
      chat.router,
      'fixture',
      (payload) async => {
        'choices': [
          if (count++ == 0)
            {
              'message': {
                'tool_calls': [
                  {
                    'type': 'function',
                    'id': 'read',
                    'function': {
                      'name': AgentProjects.counts,
                      'arguments': '{"projectIds":["b"]}',
                    },
                  },
                ],
              },
            }
          else
            {
              'finish_reason': 'length',
              'message': {'content': 'guess'},
            },
        ],
      },
      () => true,
      (_) {},
    );
    final reply = await engine.send('Count running jobs');
    expect(reply, contains('Mimir (b): 1 running (0 mine)'));
    expect(reply, isNot(contains('guess')));
    expect(api.reads.toSet(), {'b'});
  });
}
