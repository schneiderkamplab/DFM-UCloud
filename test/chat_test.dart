import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:ucloud_app/agent.dart';
import 'package:ucloud_app/chat_model.dart';
import 'package:ucloud_app/chat_engine.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';

Json response(String content, [List<Json> actions = const []]) => {
  'choices': <Json>[
    {
      'message': {'content': content, 'tool_calls': actions},
    },
  ],
};
Json tool(String name, Json args, [String id = 'call']) => {
  'id': id,
  'type': 'function',
  'function': {'name': name, 'arguments': jsonEncode(args)},
};
AgentProjects fixture({OpenJobReview? open, Set<String> waived = const {}}) =>
    AgentProjects(
      const {'a': 'Lab', 'b': 'Second'},
      read: (id, _) async => AgentView(
        id,
        true,
        [Preview.job('42', 'Example', 'Ubuntu', 'RUNNING')],
        [],
        DateTime.utc(2026),
      ),
      availability: (_, _) async => {},
      machines: (_) async => [],
      create: (_) => AgentJobs(open: open, waived: waived),
    );

class _Cloud extends Cloud {
  _Cloud() : super('') {
    user = 'tester';
  }
  bool mismatch = false;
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
          for (final type in ['INFERENCE', 'COMPUTE'])
            {
              'paysFor': {
                'name': 'resource',
                'provider': 'fixture',
                'productType': type,
              },
              'activeQuota': 10,
              'activeUsage': project == 'empty' ? 10 : 2,
            },
        ],
      };
    }
    if (path == 'jobs/inference/retrieveModels') {
      return {
        'providerId': 'fixture',
        'server': 'https://example.invalid/v1',
        'models': [
          {
            'name': 'chat',
            'capabilities': ['TextGeneration'],
          },
          {
            'name': 'other',
            'capabilities': ['TextGeneration'],
            'chatSettings': {'disableTools': true},
          },
        ],
      };
    }
    expect(path, 'tokens');
    expect(body!['requestedPermissions'], [
      {'name': 'inference', 'action': 'use'},
    ]);
    expect(project, 'lab');
    return {
      'owner': {'createdBy': user, 'project': project},
      'specification': body,
      'status': {
        'server': mismatch
            ? 'https://other.invalid'
            : 'https://example.invalid/v1',
        'token': 'synthetic',
      },
    };
  }
}

void main() {
  for (final repeated in [false, true]) {
    test(
      'Invalid aggregate selection stays closed, repeat $repeated',
      () async {
        final seen = <String>[];
        final router = AgentProjects(
          const {'a': 'Lab', 'b': 'Second'},
          read: (id, _) async {
            seen.add(id);
            return AgentView(id, true, [], [], DateTime.utc(2026));
          },
          availability: (_, _) async => {},
          machines: (_) async => [],
          create: (_) => AgentJobs(),
        );
        int steps = 0;
        final chat = ChatEngine(
          router,
          'scripted',
          (payload) async {
            steps++;
            if (steps == 2) {
              expect(seen, isEmpty);
              expect(
                rows(payload['messages']).last['content'],
                contains('ucloud_projects'),
              );
            }
            if (steps > 2) return response('Done');
            return response('', [
              tool(AgentProjects.counts, {
                'projectIds': steps == 1 || repeated ? [] : ['b'],
              }),
            ]);
          },
          () => true,
          (_) {},
          embedded: true,
        );
        final result = chat.send('Count the jobs in Second.');
        if (repeated) {
          await expectLater(
            result,
            throwsA(
              isA<Problem>().having(
                (e) => e.text,
                'reason',
                contains('repeated'),
              ),
            ),
          );
          expect(seen, isEmpty);
        } else {
          expect(await result, 'Done');
          expect(seen, ['b']);
        }
      },
    );
  }
  test(
    'Local cards retain scoped job names without expanding basic model access',
    () async {
      final shown = <Json>[];
      final router = AgentProjects(
        const {'a': 'Lab', 'b': 'Team'},
        read: (id, _) async => AgentView(
          id,
          true,
          [
            Preview.job('42', 'Private title $id', 'Ubuntu', 'RUNNING'),
            Preview.job('43', 'Excluded', 'Ubuntu', 'IN_QUEUE'),
          ],
          [],
          DateTime.utc(2026),
        ),
        availability: (_, _) async => {},
        machines: (_) async => [],
        create: (_) => AgentJobs(),
      );
      var calls = 0;
      final chat = ChatEngine(
        router,
        'fixture',
        (payload) async {
          expect(jsonEncode(payload), isNot(contains('Private title')));
          if (++calls == 1) {
            return response('', [
              tool(AgentProjects.allJobs, {'state': 'RUNNING'}),
            ]);
          }
          return response('Done');
        },
        () => true,
        (_) {},
        onResult: (_, data) => shown.add(data),
      );
      await chat.send('List active jobs');
      await chat.send('Thanks');
      expect(shown.map((d) => rows(d['jobs']).single['name']), [
        'Private title a',
        'Private title b',
      ]);
      expect(shown.first['updatedAt'], isNotNull);
    },
  );

  test(
    'Outer answer tags are removed before follow-ups, examples stay literal',
    () async {
      const example = '```xml\n<final_answer>demo</final_answer>\n```';
      var calls = 0;
      final chat = ChatEngine(
        null,
        'fixture',
        (payload) async {
          if (++calls == 1) {
            return response(' <final_answer>\n**Done**\n</final_answer> ');
          }
          expect(payload['messages'][2]['content'], '**Done**');
          return response(example);
        },
        () => true,
        (_) {},
      );
      expect(await chat.send('Check'), '**Done**');
      expect(await chat.send('Example'), example);
    },
  );
  for (final forbidden in [false, true]) {
    test(
      'Truncated local batch gets one read-only retry (blocked write: $forbidden)',
      () async {
        var rounds = 0;
        final write = tool(AgentJobs.start, {
          'application': 'app',
          'requestId': 'no',
        });
        final chat = ChatEngine(
          fixture(open: (_) => fail('No writes')),
          'local',
          (payload) async {
            rounds++;
            final names = (payload['tools'] as List).map(
              (t) => t['function']['name'],
            );
            if (rounds == 1) {
              expect(names, contains(AgentJobs.start));
              final incomplete = response('', [write]);
              incomplete['choices'][0]['finish_reason'] = 'length';
              return incomplete;
            }
            expect(names, isNot(contains(AgentJobs.start)));
            expect(names, contains(AgentProjects.allJobs));
            if (rounds == 2) {
              return response('', [
                if (forbidden) write else tool(AgentProjects.allJobs, {}),
              ]);
            }
            return response('Done');
          },
          () => true,
          (_) {},
          embedded: true,
        );
        if (forbidden) {
          await expectLater(
            chat.send('List active jobs'),
            throwsA(isA<Problem>()),
          );
          expect(rounds, 2);
        } else {
          expect(await chat.send('List active jobs'), startsWith('Done'));
          expect(rounds, 3);
        }
        expect(chat.attemptedWrite, false);
      },
    );
  }
  test('Local truncation recovery stops after one retry', () async {
    var rounds = 0;
    final chat = ChatEngine(
      fixture(),
      'local',
      (_) async {
        rounds++;
        final incomplete = response('');
        incomplete['choices'][0]['finish_reason'] = 'length';
        return incomplete;
      },
      () => true,
      (_) {},
      embedded: true,
    );
    await expectLater(chat.send('List jobs'), throwsA(isA<Problem>()));
    expect(rounds, 2);
  });

  test('Allowance, tool-capable models and issuance are scoped to project and provider', () async {
    final api = _Cloud();
    addTearDown(api.close);
    final catalog = InferenceCatalog(api);
    final wallet = (await catalog.wallets({'empty': 'Empty', 'lab': 'Lab'}))
        .single;
    expect(wallet.balance, contains('8 raw units'));
    final info = await catalog.models(wallet);
    expect(info.models, ['chat']);
    final config = await catalog.issue(wallet, info.base, 'chat');
    expect(config.billing, 'Lab');
    api.mismatch = true;
    await expectLater(
      catalog.issue(wallet, info.base, 'chat'),
      throwsA(isA<Problem>()),
    );
  });
  test(
    'Model settings stay per account and enforce transport isolation',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      for (final url in [
        'http://example.invalid',
        'https://user@example.invalid',
        'https://example.invalid/?key=1',
        'https://example.invalid/#hash',
        'http://localhost.example',
      ]) {
        expect(() => modelBase(url), throwsA(isA<Problem>()));
      }
      final v = ChatProfile('http://127.0.0.1:51871/v1/', 'gemma', 'synthetic');
      await v.save('first');
      expect(
        (await ChatProfile.load('first'))!.base.toString(),
        'http://127.0.0.1:51871/v1',
      );
      expect(await ChatProfile.load('second'), isNull);
      await ChatProfile.forget('first');
      expect(await ChatProfile.load('first'), isNull);
    },
  );
  test('Cross-workspace counts distinguish owner, queue, missing data and revocation', () async {
    var active = true;
    final calls = <String>[];
    String? failure, revoke;
    final router = AgentProjects(
      const {'personal': 'Personal', 'a': 'Alpha', 'b': 'Beta'},
      read: (id, tool) async {
        calls.add(id);
        expect(tool, 'ucloud_jobs');
        if (id == failure) throw Problem('offline');
        if (id == revoke) active = false;
        return AgentView(
          id,
          true,
          [
            if (id == 'personal')
              Preview.job('41', 'Example', 'Ubuntu', 'IN_QUEUE'),
            if (id == 'a') Preview.job('23', 'Example', 'Ubuntu', 'RUNNING'),
            if (id == 'b') Preview.job('42', 'Example', 'Ubuntu', 'RUNNING'),
          ],
          [],
          DateTime.utc(2026),
          viewer: 'alex',
        );
      },
      availability: (_, _) async => {},
      machines: (_) async => [],
      create: (_) => AgentJobs(),
    );
    final chat = ChatEngine(
      router,
      'model',
      (_) async => response(''),
      () => active,
      (_) {},
    );
    final all = await chat.invoke(AgentProjects.counts, {});
    expect(all['totals'], {
      'running': 2,
      'runningMine': 1,
      'queued': 1,
      'queuedMine': 1,
    });
    expect(all['workspaces'], hasLength(3));
    expect(calls, ['personal', 'a', 'b']);
    expect(router.selected(chat.session), 'personal');
    expect(jsonEncode(all), isNot(contains('alex')));
    final job = (await chat.invoke('ucloud_jobs', {
      'projectId': 'a',
    }))['jobs'].single;
    expect(job['createdBy'], 'Nora');
    expect(job['mine'], false);
    failure = 'a';
    final partial = await chat.invoke(AgentProjects.counts, {});
    expect(partial['complete'], false);
    expect(partial['totals'], isNull);
    expect(partial['workspaces'][1]['error'], 'Unavailable');
    expect(partial['workspaces'][2]['runningMine'], 1);
    calls.clear();
    revoke = 'personal';
    await expectLater(
      chat.invoke(AgentProjects.counts, {}),
      throwsA(isA<Problem>()),
    );
    expect(calls, ['personal']);
  });

  test(
    'A follow-up sees approved names and the last read result only',
    () async {
      int turn = 0;
      final chat = ChatEngine(
        fixture(),
        'model',
        (payload) async {
          final messages = payload['messages'] as List;
          expect(messages.first['content'], contains('"b":"Second"'));
          if (turn++ == 0) {
            return response('', [tool(AgentProjects.counts, {})]);
          }
          final results = messages.where((m) => m['role'] == 'tool');
          if (turn <= 3) {
            final data = jsonDecode(results.single['content']);
            expect(data['totals']['running'], 2);
            expect(data['totals']['runningMine'], isNull);
          } else {
            expect(results, isEmpty);
          }
          return response('Done');
        },
        () => true,
        (_) {},
      );
      await chat.send('Count jobs');
      await chat.send('And in Second?');
      await chat.send('Thank you');
    },
  );
  test(
    'Model sees current tools, session selection and approved scope only',
    () async {
      final router = fixture();
      int turn = 0;
      final verified = <(String, String, Set<String>)>[];
      final chat = ChatEngine(
        router,
        'demo',
        (payload) async {
          expect(jsonEncode(payload), isNot(contains('synthetic-secret')));
          expect(
            jsonEncode(payload['tools']),
            isNot(contains(AgentJobs.start)),
          );
          if (turn++ == 0) {
            return response('', [
              tool(AgentProjects.select, {'projectId': 'b'}),
              tool('ucloud_jobs', {}, 'two'),
              tool('ucloud_allocations', {'projectId': 'outside'}, 'three'),
            ]);
          }
          expect(
            jsonEncode(payload['messages']),
            contains('Workspace not shared'),
          );
          expect(jsonEncode(payload['messages']), contains('Second'));
          return response('Done synthetic-secret');
        },
        () => true,
        (_) {},
        onResult: (tool, data) => verified.add((
          tool,
          data['projectId'],
          {for (final j in rows(data['jobs'])) j['id']},
        )),
        protected: ['synthetic-secret'],
      );
      expect(await chat.send('Check workspaces'), 'Done [redacted]');
      await expectLater(chat.send('synthetic-secret'), throwsA(isA<Problem>()));
      expect(verified.last.$1, 'ucloud_jobs');
      expect(verified.last.$2, 'b');
      expect(verified.last.$3, {'42'});
      expect(verified.any((r) => r.$2 == 'outside'), false);
      expect(turn, 2);
    },
  );
  test(
    'MCP owns approval, duplicate suppression and partial batches',
    () async {
      final requests = <JobRequest>[];
      final router = fixture(
        open: (request) async {
          requests.add(request);
          return requests.length == 1 ? '44' : null;
        },
      );
      final progress = <String>[];
      final chat = ChatEngine(
        router,
        'm',
        (_) async => response('', [
          for (final (i, id) in ['first', 'first', 'second', 'third'].indexed)
            tool(AgentJobs.start, {
              'application': 'app',
              'requestId': id,
            }, 'c$i'),
        ]),
        () => true,
        progress.add,
      );
      await expectLater(chat.send('Start three jobs'), throwsA(isA<Problem>()));
      expect(requests.map((r) => r.state), ['submitted', 'cancelled']);
      expect(requests.every((r) => !r.automatic), true);
      expect(progress.join(), contains('44'));
      expect(chat.attemptedWrite, isTrue);
    },
  );
  test('Revocation while model is responding blocks write', () async {
    bool active = true;
    final chat = ChatEngine(
      fixture(open: (_) => fail('Revoked')),
      'm',
      (_) async {
        active = false;
        return response('', [
          tool(AgentJobs.start, {'application': 'app', 'requestId': 'single'}),
        ]);
      },
      () => active,
      (_) {},
    );
    await expectLater(chat.send('start'), throwsA(isA<Problem>()));
  });
  test(
    'General chat sends no MCP descriptors and rejects unexpected tool calls',
    () async {
      int turn = 0;
      final chat = ChatEngine(
        null,
        'fixture',
        (payload) async {
          expect(payload.containsKey('tools'), false);
          return turn++ == 0
              ? response('Hello')
              : response('', [tool('ucloud_jobs', {})]);
        },
        () => true,
        (_) {},
      );
      expect(await chat.send('Hello'), 'Hello');
      await expectLater(chat.send('jobs'), throwsA(isA<Problem>()));
      expect(chat.attemptedWrite, isFalse);
    },
  );
  test(
    'Unknown outcome halts a batch and does not repeat submission',
    () async {
      int count = 0;
      final router = fixture(
        open: (r) async {
          count++;
          r.state = 'submitting';
          throw TimeoutException('lost reply');
        },
        waived: {AgentJobs.start},
      );
      final chat = ChatEngine(
        router,
        'model',
        (_) async => response('', [
          for (final id in ['one', 'two'])
            tool(AgentJobs.start, {'application': 'app', 'requestId': id}, id),
        ]),
        () => true,
        (_) {},
      );
      for (var i = 0; i < 2; i++) {
        await expectLater(chat.send('start'), throwsA(isA<Problem>()));
      }
      expect(count, 1);
      expect(
        (await chat.invoke(AgentJobs.status, {'requestId': 'one'}))['state'],
        'outcome_unknown',
      );
    },
  );
  for (final mode in [
    'cancel',
    'session ended',
    'identity changed',
    'too long',
  ]) {
    testWidgets('Assistant handoff leaves no draft after $mode', (t) async {
      final api = Preview();
      await t.pumpWidget(
        MaterialApp(
          home: AssistantChat(
            api,
            {'a': 'Lab'},
            'a',
            null,
            (_, _, _) => fail('A draft must not submit'),
            draft: 'Selected fixture excerpt',
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Selected fixture excerpt'), findsOneWidget);
      expect(
        find.text('Only this excerpt moves. No automatic send.'),
        findsOneWidget,
      );
      if (mode == 'identity changed') api.user = 'another';
      if (mode == 'session ended') api.closed = true;
      if (mode == 'too long') {
        await t.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          ),
          'Selected fixture excerpt${"x" * 16000}',
        );
        await t.pumpAndSettle();
      }
      await t.tap(find.text(mode == 'cancel' ? 'Cancel' : 'Use draft'));
      await t.pumpAndSettle();
      expect(find.textContaining('Selected fixture excerpt'), findsNothing);
      if (mode == 'too long') {
        expect(find.textContaining('exceeds 16,000'), findsOneWidget);
      }
      expect(api.jobs, isEmpty);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets('Agent grants check role in the target project', (t) async {
    final api = Preview();
    late AgentProjects router;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            router = buildMcpRouter(
              c,
              api,
              {'other': 'Lab', 'nlp': 'NLP'},
              details: false,
              launches: false,
              stops: false,
              grants: true,
              waived: {},
              live: () => true,
              onSubmitted: (_, _, _) => fail('Only reading grant forms'),
            );
            return const Scaffold();
          },
        ),
      ),
    );
    final chat = ChatEngine(
      router,
      'fixture',
      (_) async => response(''),
      () => true,
      (_) {},
    );
    expect(
      await chat.invoke(AgentJobs.forms, {'projectId': 'other'}),
      contains('error'),
    );
    final data = await chat.invoke(AgentJobs.forms, {'projectId': 'nlp'});
    expect(data['givers'][0]['resources'][0]['resourceKey'], 'ucloud/CPU');
  });
  testWidgets(
    'Grant request opens an editable draft by default and cancels without sending',
    (t) async {
      final api = Preview();
      late AgentProjects router;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              router = buildMcpRouter(
                c,
                api,
                {personalId: 'Personal'},
                details: false,
                launches: false,
                stops: false,
                grants: true,
                waived: {},
                live: () => true,
                onSubmitted: (_, _, _) => fail('Cancelled'),
              );
              return const Scaffold();
            },
          ),
        ),
      );
      final chat = ChatEngine(
        router,
        'fixture',
        (_) async => response(''),
        () => true,
        (_) {},
      );
      final request = chat.invoke(AgentJobs.apply, {
        'requestId': 'grant',
        'giverId': 'demo-fund',
        'revision': 1,
        'months': 3,
        'answers': {'0': 'Draft purpose'},
        'amounts': {'ucloud/CPU': 2},
      });
      await t.pumpAndSettle();
      expect((await request)['state'], 'pending_review');
      expect(find.text('Draft purpose'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(
        (await chat.invoke(AgentJobs.status, {'requestId': 'grant'}))['state'],
        'cancelled',
      );
    },
  );
  testWidgets(
    'Assistant setup, MCP controls and credential rejection across platforms',
    (t) async {
      await t.binding.setSurfaceSize(const Size(340, 720));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = Preview();
      await t.pumpWidget(
        MaterialApp(
          home: AssistantChat(
            api,
            const {personalId: 'Personal'},
            personalId,
            null,
            (_, _, _) {},
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(String caption) async {
        final f = find.text(caption).last;
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap('Configure model');
      await t.enterText(
        find.byType(TextField).first,
        'https://model.invalid/v1',
      );
      await t.pumpAndSettle();
      await tap('Models');
      await t.enterText(find.byType(TextField), 'fixture');
      await tap('Configuration');
      await t.enterText(find.byType(TextField).last, 'synthetic');
      await tap('Use model');
      await t.tap(find.byTooltip('Example prompts'));
      await t.pumpAndSettle();
      expect(find.text('Plan a job'), findsOneWidget);
      expect(find.text('Workspace briefing'), findsNothing);
      await tap('Close');
      await tap('Configure MCP access');
      await tap('Enable access');
      expect(find.text('Personal'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Keep this draft');
      await t.tap(find.byTooltip('Example prompts'));
      await t.pumpAndSettle();
      expect(find.text('Alerts'), findsNothing);
      expect(find.text('Grants'), findsOneWidget);
      await tap('Workspace briefing');
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        startsWith('Keep this draft\nCount running'),
      );
      expect(find.byType(ChatToolTile), findsNothing);
      await t.enterText(find.byType(TextField), 'synthetic');
      final platform = Theme.of(t.element(find.byType(TextField))).platform;
      final field = t.widget<TextField>(find.byType(TextField)).controller!;
      if (platform == TargetPlatform.iOS ||
          platform == TargetPlatform.android) {
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        expect(field.text, 'synthetic');
        await t.tap(find.byTooltip('Send'));
      } else {
        field.selection = const TextSelection(baseOffset: 3, extentOffset: 5);
        await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        expect(field.text, 'syn\netic');
        await t.enterText(find.byType(TextField), 'synthetic');
        field.value = field.value.copyWith(
          composing: const TextRange(start: 0, end: 9),
        );
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pump();
        expect(find.text('Remove credentials before sending.'), findsNothing);
        field.clearComposing();
        await t.sendKeyEvent(
          platform == TargetPlatform.macOS
              ? LogicalKeyboardKey.numpadEnter
              : LogicalKeyboardKey.enter,
        );
      }
      await t.pumpAndSettle();
      expect(find.text('Remove credentials before sending.'), findsOneWidget);
      await tap('Stop access');
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        'synthetic',
      );
      expect(find.textContaining('New context'), findsOneWidget);
      expect(find.textContaining('MCP off'), findsOneWidget);
      expect(find.text('Earlier messages excluded'), findsOneWidget);
      await tap('Edit summary');
      await t.enterText(
        find.byType(TextFormField).last,
        'Continue reviewing the fixture.',
      );
      await tap('Insert into draft');
      expect(field.text, 'Continue reviewing the fixture.\nsynthetic');
      expect(find.textContaining('MCP off'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.iOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.android,
    }),
  );
  test(
    'Untrusted output stays data and disabled tool calls cannot write',
    () async {
      final router = fixture();
      final chat = ChatEngine(
        router,
        'model',
        (_) async => response('', [
          tool(AgentJobs.stop, {'requestId': 'stop', 'jobId': '42'}),
        ]),
        () => true,
        (_) {},
      );
      await expectLater(chat.send('Summarize'), throwsA(isA<Problem>()));
      expect(router.completion('stop'), isNull);
    },
  );
  test(
    'Linked access shares tickets without sharing selected project',
    () async {
      int calls = 0;
      final one = fixture(
        open: (r) async {
          calls++;
          return '44';
        },
      );
      final two = AgentProjects(
        one.allowed,
        read: one.read,
        availability: one.availability,
        machines: one.machines,
        create: one.create,
        linked: one,
      );
      for (final router in [one, two]) {
        final m = ChatEngine(
          router,
          'm',
          (_) async => response(''),
          () => true,
          (_) {},
        );
        await m.invoke(AgentJobs.start, {
          'application': 'app',
          'requestId': 'same',
        });
        await router.completion('same');
        if (router == one) {
          await m.invoke(AgentProjects.select, {'projectId': 'b'});
        } else {
          expect(router.selected(m.session), 'a');
        }
      }
      expect(calls, 1);
    },
  );
  testWidgets('MCP waiver is opt-in and separately warned', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SharingOptions('Lab', false, internal: true)),
      ),
    );
    await t.pumpAndSettle();
    Future<void> tap(String label) async {
      final button = find.text(label).last;
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pumpAndSettle();
    }

    expect(find.text('Start jobs'), findsOneWidget);
    expect(
      t
          .widgetList<SwitchListTile>(find.byType(SwitchListTile))
          .every((v) => v.value),
      true,
    );
    await tap('Start jobs');
    await tap('Cancel');
    expect(
      t
          .widgetList<SwitchListTile>(find.byType(SwitchListTile))
          .every((v) => v.value),
      true,
    );
    await tap('Start jobs');
    await tap('Confirm');
    expect(
      t
          .widgetList<SwitchListTile>(find.byType(SwitchListTile))
          .map((v) => v.value),
      [false, true, true, true],
    );
  });
  testWidgets('Changing endpoint clears previous key and model', (t) async {
    await t.binding.setSurfaceSize(const Size(380, 780));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        home: ModelSettings(
          Preview(),
          {},
          ChatProfile('https://example.invalid/v1', 'first', 'synthetic'),
        ),
      ),
    );
    await t.enterText(
      find.byType(TextField).first,
      'http://localhost:11434/v1',
    );
    await t.pumpAndSettle();
    for (final section in ['Models', 'Configuration']) {
      await t.ensureVisible(find.text(section));
      await t.pumpAndSettle();
      await t.tap(find.text(section));
      await t.pumpAndSettle();
      final field = t.widget<TextField>(find.byType(TextField));
      expect(
        field.decoration!.labelText,
        section == 'Models' ? 'Model ID' : 'API key if required',
      );
      expect(field.controller!.text, isEmpty);
      expect(field.obscureText, section == 'Configuration');
    }
  });
  for (final name in AgentJobs.actions.keys) {
    testWidgets('Waived $name uses the existing editor and only a fixture', (
      t,
    ) async {
      final api = Preview();
      late AgentProjects router;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              router = buildMcpRouter(
                c,
                api,
                {personalId: 'Personal'},
                details: false,
                launches: true,
                stops: true,
                runtime: true,
                grants: true,
                waived: {name},
                live: () => true,
                onSubmitted: (_, _, _) {},
              );
              return const Scaffold();
            },
          ),
        ),
      );
      final chat = ChatEngine(
        router,
        'm',
        (_) async => response(''),
        () => true,
        (_) {},
      );
      final args = <String, dynamic>{
        'requestId': 'one',
        if (AgentJobs.isRuntime(name)) ...{
          'jobId': '41',
          'hours': name == AgentJobs.extend ? 1 : -1,
        },
        if (name == AgentJobs.apply) ...{
          'giverId': 'demo-fund',
          'revision': 1,
          'months': 3,
          'answers': {'0': 'Synthetic research'},
          'amounts': {'ucloud/CPU': 2},
        },
        if (name == AgentJobs.start) 'application': 'terminal-ubuntu',
        if (name == AgentJobs.clone || name == AgentJobs.stop) 'jobId': '41',
        if (name == AgentJobs.clone || name == AgentJobs.start)
          'product': {'provider': 'ucloud', 'category': 'uc', 'id': 'uc-4'},
      };
      if (name == AgentJobs.apply) {
        expect((await chat.invoke(AgentJobs.forms, {}))['givers'], isNotEmpty);
      }
      final request = chat.invoke(name, args);
      await t.pumpAndSettle();
      expect((await request)['state'], 'pending_review');
      final status = await chat.invoke(AgentJobs.status, {'requestId': 'one'});
      expect(status['state'], 'submitted');
      expect(
        status[name == AgentJobs.apply ? 'applicationId' : 'jobId'],
        isNotNull,
      );
    });
  }

  testWidgets(
    'Saved history is display only and deletion removes it from secure storage',
    (t) async {
      FlutterSecureStorage.setMockInitialValues({});
      final api = _Cloud();
      final key = '${ChatProfile.key(api.user)}.history';
      await ChatProfile.storage.write(
        key: key,
        value: jsonEncode({
          'updated': DateTime.now().toIso8601String(),
          'lines': [
            {'role': 'You', 'text': 'Earlier question'},
          ],
        }),
      );
      await t.pumpWidget(
        MaterialApp(
          home: AssistantChat(api, {'a': 'Lab'}, 'a', null, (_, _, _) {}),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Earlier question'), findsOneWidget);
      expect(find.textContaining('Restored for viewing'), findsOneWidget);
      await t.tap(find.byTooltip('Local conversation history'));
      await t.pumpAndSettle();
      await t.tap(find.text('Delete and turn off'));
      await t.pumpAndSettle();
      expect(await ChatProfile.storage.read(key: key), isNull);
    },
  );
}
