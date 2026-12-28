import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/agent.dart';
import 'package:ucloud_app/chat_engine.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/embedded_chat.dart';

class _History extends Preview {
  int submissions = 0, options = 1, historyReads = 0;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'grants/v2/submitRevision') {
      submissions++;
      expectSync(project, 'nlp');
      return {'id': 'fixture-receipt'};
    }
    if (path == 'grants/v2/retrieveGrantGivers' && options > 1) {
      final data = await super.request(
        path,
        project: project,
        body: body,
        query: query,
      );
      final giver = rows(data['grantGivers']).single;
      return {
        'grantGivers': [
          for (var i = 1; i <= options; i++)
            {...giver, 'id': 'giver-$i', 'title': 'Provider $i'},
        ],
      };
    }
    if (path != 'grants/v2/browse') {
      return super.request(path, project: project, body: body, query: query);
    }
    historyReads++;
    expectSync(query['filter'], 'SHOW_ALL');
    expectSync(project, 'nlp');
    expectSync(query['includeOutgoingApplications'], 'true');
    expectSync(query['includeIngoingApplications'], 'false');
    expectSync(body, isNull);
    Json previous(String id, String text) => {
      'currentRevision': {
        'document': {
          'recipient': {'type': 'existingProject', 'id': id},
          'form': {
            'answerForms': [
              {
                'answerFields': [
                  {
                    'field': {'title': 'Goals'},
                    'answer': text,
                  },
                ],
              },
            ],
          },
        },
      },
      'status': {
        'comments': ['confidential comment'],
        'overallState': 'APPROVED',
      },
    };
    if (query['next'] == null) {
      return {
        'items': [previous('elsewhere', 'wrong workspace')],
        'next': 'second',
      };
    }
    return {
      'items': [previous('nlp', 'Corpus research')],
    };
  }
}

void main() {
  for (final cancel in [true, false]) {
    testWidgets(
      'Five providers: ${cancel ? "cancel before history" : "keep only chosen provider through follow-ups"}',
      (t) async {
        final api = _History()..options = 5;
        late AgentProjects router;
        await t.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (c) {
                router = buildMcpRouter(
                  waived: {},
                  onSubmitted: (_, _, _) => fail("Unexpected submission"),
                  c,
                  api,
                  {
                    'nlp': 'NLP',
                    for (var i = 0; i < 17; i++) 'other-$i': 'Other $i',
                  },
                  details: false,
                  launches: false,
                  stops: false,
                  grants: true,
                  assistant: true,
                  live: () => true,
                );
                return const Scaffold();
              },
            ),
          ),
        );
        var step = 0;
        final chat = ChatEngine(
          router,
          'fixture',
          (payload) async {
            step++;
            if (step == 1) {
              return embeddedCompletion('', [
                (
                  name: AgentProjects.brief,
                  args: <String, dynamic>{'projectId': 'nlp'},
                ),
              ]);
            }
            final prompt = jsonEncode(payload);
            expectSync(prompt, contains('Corpus research'));
            expectSync(prompt, contains('Provider 3'));
            expectSync(prompt, isNot(contains('Provider 1')));
            expectSync(prompt, isNot(contains('wrong workspace')));
            if (step == 2) {
              expectSync(payload.containsKey('tools'), false);
            } else {
              expectSync(prompt, contains('500 GPU hours'));
              final draft = rows(payload['tools']).singleWhere(
                (v) => v['function']['name'] == AgentProjects.draft,
              );
              expectSync(
                draft['function']['parameters']['properties']['giverId']['enum'],
                ['giver-3'],
              );
            }
            return embeddedCompletion('Draft created.\nWhich resources?', []);
          },
          () => true,
          (_) {},
          embedded: true,
        );
        final reply = chat.send('Draft application for NLP');
        await t.pumpAndSettle();
        expect(find.text('Choose grant provider'), findsOneWidget);
        expect(api.historyReads, 0);
        await t.tap(find.text(cancel ? 'Cancel' : 'Provider 3'));
        await t.pumpAndSettle();
        if (cancel) {
          expect(await reply, contains('cancelled'));
          expect(api.historyReads, 0);
        } else {
          expect(await reply, 'Which resources?');
          await chat.send('500 GPU hours');
          await chat.send('For six months');
          expect(step, 4);
          expect(api.historyReads, 2);
        }
        expect(api.submissions, 0);
      },
    );
  }

  for (final submit in [false, true]) {
    testWidgets(
      'Chat reads scoped history, waits for clarification, reviews then ${submit ? "confirms explicitly" : "saves without submission"}',
      (t) async {
        final api = _History();
        late AgentProjects router;
        Json? preview;
        await t.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (c) {
                router = buildMcpRouter(
                  c,
                  api,
                  {'nlp': 'NLP'},
                  details: false,
                  launches: false,
                  stops: false,
                  grants: true,
                  assistant: true,
                  onGrantPreview: (v) => preview = v,
                  waived: {AgentJobs.apply},
                  live: () => true,
                  onSubmitted: (_, _, id) {
                    expectSync(submit, true);
                    expectSync(id, 'fixture-receipt');
                  },
                );
                return const Scaffold();
              },
            ),
          ),
        );
        final draft = {
          'projectId': 'nlp',
          'giverId': 'demo-fund',
          'revision': 1,
          'months': 3,
          'answers': {'0': 'Draft purpose'},
          'amounts': {'ucloud/CPU': 2, 'ucloud/GPU': 0},
        };
        Json call(String name, Json args) => {
          'type': 'function',
          'id': 'one',
          'function': {'name': name, 'arguments': jsonEncode(args)},
        };
        int turn = 0;
        final chat = ChatEngine(
          router,
          'fixture',
          (payload) async {
            expectSync(
              jsonEncode(payload['tools']),
              isNot(contains(AgentJobs.apply)),
            );
            final last = payload['messages'].last;
            final message = <String, dynamic>{'content': ''};
            switch (turn++) {
              case 0:
                message['tool_calls'] = [
                  call(AgentProjects.brief, {'projectId': 'nlp'}),
                ];
              case 1:
                expectSync(last['content'], contains('Corpus research'));
                expectSync(last['content'], isNot(contains('wrong workspace')));
                expectSync(
                  last['content'],
                  isNot(contains('confidential comment')),
                );
                message['tool_calls'] = [call(AgentProjects.draft, draft)];
              case 2:
                expectSync(last['content'], contains('ask questions'));
                message['content'] = 'What changed?';
              case 3:
                message['tool_calls'] = [call(AgentProjects.draft, draft)];
              default:
                fail('Unexpected model request');
            }
            return {
              'choices': [
                {'message': message},
              ],
            };
          },
          () => true,
          (_) {},
        );
        expectSync(
          await chat.invoke(AgentJobs.apply, {
            ...draft,
            'requestId': 'blocked',
          }),
          contains('error'),
        );
        expectSync(
          await chat.invoke(AgentProjects.brief, {'projectId': 'other'}),
          contains('error'),
        );
        expectSync(
          await chat.send('Draft an application for NLP'),
          'What changed?',
        );
        final reply = chat.send('Two CPU hours for three months');
        await t.pumpAndSettle();
        expectSync(find.text('Draft purpose'), findsOneWidget);
        await t.tap(find.text('Review application'));
        await t.pumpAndSettle();
        expectSync(find.text('Review grant application'), findsOneWidget);
        expectSync(api.submissions, 0);
        if (submit) {
          await t.tap(find.text('Simulate submission'));
          await t.pumpAndSettle();
          expectSync(
            await reply,
            contains('submitted for review · #fixture-receipt'),
          );
          expectSync(api.submissions, 1);
          return;
        }
        await t.tap(find.text('Back to edit'));
        await t.pumpAndSettle();
        final answer = find.byWidgetPredicate(
          (w) => w is TextField && w.controller?.text == 'Draft purpose',
        );
        await t.enterText(answer, 'Edited purpose');
        await t.tap(find.text('Save local draft'));
        await t.pumpAndSettle();
        expectSync(await reply, contains('Nothing was submitted'));
        expectSync(jsonEncode(preview), contains('Edited purpose'));
        expectSync(api.submissions, 0);
        await t.pumpWidget(
          MaterialApp(home: GrantApplication(api, 'nlp', 'NLP', () => true)),
        );
        await t.pumpAndSettle();
        await t.tap(find.text('Resume draft'));
        await t.pumpAndSettle();
        expectSync(find.text('Edited purpose'), findsOneWidget);
        expectSync(api.submissions, 0);
      },
    );
  }
}
