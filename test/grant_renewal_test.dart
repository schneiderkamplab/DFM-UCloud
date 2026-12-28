import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/agent.dart';
import 'package:ucloud_app/chat_engine.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/embedded_chat.dart';

const _fund = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';

class _Renewal extends Preview {
  bool staggered = false, ambiguous = false;
  final reads = <String>[];
  final expiry = DateTime.utc(DateTime.now().year + 1, 5, 1);
  final categories = <Json>[
    for (final n in ['Core', 'GPU'])
      {
        'name': n,
        'provider': 'alpha',
        'productType': 'COMPUTE',
        'accountingFrequency': 'PERIODIC_MINUTE',
        'accountingUnit': {'name': n, 'displayFrequencySuffix': true},
      },
    for (final n in ['storage', 'inference', 'public-ip'])
      {
        'name': n,
        'provider': 'alpha',
        'accountingUnit': {
          'namePlural': n == 'storage' ? 'GB' : 'Credits',
          'floatingPoint': n == 'inference',
        },
      },
  ];
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    expectSync(project, 'nlp');
    reads.add(path);
    switch (path) {
      case 'projects/v2/retrieve':
        return {
          'status': {'myRole': 'PI'},
        };
      case 'grants/v2/retrieveGrantGivers':
        return {
          'grantGivers': [
            for (final id in ['other', _fund])
              {
                'id': id,
                'title': id,
                'description': id == _fund
                    ? 'Pick this if your primary affiliation is SCI at SDU.'
                    : 'Another fund',
                'categories': categories,
                'templates': {
                  'structured': {
                    'revisionNumber': 7,
                    'existingProject': [
                      {'title': 'Progress', 'maxLength': 1000},
                      {
                        'title': 'Plans',
                        'description': 'For large projects (needing more than 50.000 CPU-hours, 5.000 GPU-hours and/or 50TB of data every 6 months), check the national DeiC call. Large projects have a maximum duration of 6 months.',
                      },
                    ],
                  },
                },
              },
          ],
        };
      case 'grants/v2/browse':
        Json item(String recipient, String status, String giver, int time) => {
          'updatedAt': time,
          'status': {'overallState': status},
          'currentRevision': {
            'document': {
              'recipient': {'type': 'existingProject', 'id': recipient},
              'allocationPeriod': {
                'start': DateTime.utc(2024).millisecondsSinceEpoch,
                'end': DateTime.utc(2025).millisecondsSinceEpoch,
              },
              'allocationRequests': [
                {
                  'grantGiver': giver,
                  'provider': 'alpha',
                  'category': 'GPU',
                  'balanceRequested': 123,
                },
                if (ambiguous) {'grantGiver': 'other'},
              ],
              'form': {
                'text': recipient == 'nlp' && status == 'APPROVED'
                    ? 'Orchard progress. We trained an apple orchard segmentation prototype on drone images. Next we plan to evaluate across seasons.'
                    : 'excluded content',
              },
            },
          },
        };
        return {
          'items': [
            item('elsewhere', 'APPROVED', 'other', 10),
            item('nlp', 'REJECTED', 'other', 9),
            item('nlp', 'APPROVED', 'other', 1),
            item('nlp', 'APPROVED', _fund, 2),
          ],
        };
      case 'accounting/v2/browseWallets':
        return {
          'items': [
            for (final (i, c) in categories.indexed)
              {
                'paysFor': c,
                'activeQuota': [1800000, 1500000, 50000, 50000000000, 0][i],
                'activeUsage': 700,
                'allocationGroups': [
                  {
                    'group': {
                      'allocations': [
                        {
                          'startDate': 1,
                          'endDate':
                              expiry.millisecondsSinceEpoch +
                              (i == 0 ? (staggered ? 86400000 : -1) : 0),
                        },
                      ],
                    },
                  },
                ],
              },
          ],
        };
      default:
        fail('Unexpected request $path');
    }
  }
}

void main() {
  const path = String.fromEnvironment('GGUF_FIXTURE');
  for (final platform in [
    TargetPlatform.macOS,
    TargetPlatform.iOS,
    TargetPlatform.android,
    TargetPlatform.windows,
    TargetPlatform.linux,
  ]) {
    testWidgets(
      'Renew from one request, preserve scope, units, dates and terms on $platform',
      (t) async {
        final local = path.isNotEmpty && platform == TargetPlatform.macOS;
        final requests = <(Json, Completer<Json>)>[];
        final api = _Renewal();
        late AgentProjects router;
        Json? preview;
        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData(platform: platform),
            home: Builder(
              builder: (c) {
                router = buildMcpRouter(
                  c,
                  api,
                  {
                    for (var i = 1; i <= 17; i++)
                      '423a71b9-6092-4c09-95e3-${i.toString().padLeft(12, '0')}':
                          'Group $i',
                    'nlp': 'Orchard',
                  },
                  details: false,
                  launches: false,
                  stops: false,
                  grants: true,
                  assistant: true,
                  waived: {},
                  live: () => true,
                  onSubmitted: (_, _, _) => fail('no submissions'),
                  onGrantPreview: (p) => preview = p,
                );
                return const Scaffold();
              },
            ),
          ),
        );
        var calls = 0;
        final chat = ChatEngine(
          router,
          'fixture',
          (payload) async {
            calls++;
            if (local) {
              final reply = Completer<Json>();
              requests.add((payload, reply));
              return reply.future;
            }
            if (calls == 1) {
              return embeddedCompletion('', [
                (
                  name: AgentProjects.renew,
                  args: <String, dynamic>{'projectId': 'nlp'},
                ),
              ]);
            }
            expectSync(payload.containsKey('tools'), false);
            expectSync(jsonEncode(payload), contains('Orchard progress'));
            expectSync(
              jsonEncode(payload),
              isNot(contains('excluded content')),
            );
            return embeddedCompletion('Orchard answer $calls', []);
          },
          () => true,
          (_) {},
          embedded: true,
        );
        final result = chat.send('Draft a renewal application for Orchard.');
        await t.pumpAndSettle();
        if (local) {
          final engine = EmbeddedChat(path);
          try {
            for (var i = 0; requests.isNotEmpty && i < 6; i++) {
              final (payload, reply) = requests.removeAt(0);
              final response = await t.runAsync(() => engine.request(payload));
              reply.complete(response!);
              await t.pumpAndSettle();
            }
          } finally {
            await t.runAsync(engine.close);
          }
        }
        expect(find.text('Choose grant provider'), findsNothing);
        expect(find.textContaining('Maximum 6 months'), findsOneWidget);
        expect(find.text('SDU · SCI'), findsWidgets);
        expect(
          find.textContaining('Verify that the same application'),
          findsOneWidget,
        );
        expect(find.text('6 months'), findsOneWidget);
        if (!local && platform == TargetPlatform.macOS) {
          Future<void> period(String value) async {
            await t.tap(find.byType(DropdownButton<int>));
            await t.pumpAndSettle();
            await t.tap(find.text(value).last);
            await t.pumpAndSettle();
          }

          await period('12 months');
          await t.tap(find.text('Review application'));
          await t.pumpAndSettle();
          expect(find.text('Review grant application'), findsNothing);
          expect(
            find.textContaining('Choose at most 6 months'),
            findsOneWidget,
          );
          await period('6 months');
        }
        if (!local) {
          expect(find.text('Orchard answer 2'), findsOneWidget);
          expect(find.text('Orchard answer 3'), findsOneWidget);
        }
        await t.tap(find.text('Save local draft'));
        await t.pumpAndSettle();
        expect(await result, contains('saved locally'));
        expect(preview!['start'], api.expiry.toIso8601String());
        expect(
          preview!['end'],
          DateTime.utc(api.expiry.year, 10, 31).toIso8601String(),
        );
        final form = rows(preview!['forms']).single;
        expect(
          {for (final r in rows(form['resources'])) r['name']: r['amount']},
          {
            'alpha/Core': '30000',
            'alpha/GPU': '25000',
            'alpha/storage': '50000',
            'alpha/inference': '50000',
          },
        );
        for (final a in rows(form['answers'])) {
          expect(
            (a['answer'] as String).toLowerCase(),
            matches(RegExp('orchard|apple|segmentation|drone')),
          );
        }
        if (!local) {
          expect(calls, 3);
        }
        final earlierReads = api.reads.length;
        expect(
          (await chat.invoke(AgentProjects.renew, {
            'projectId': 'not-shared',
          }))['error'],
          isNotNull,
        );
        expect(api.reads, hasLength(earlierReads));
        api.staggered = true;
        expect(
          (await chat.invoke(AgentProjects.renew, {
            'projectId': 'nlp',
          }))['error'],
          contains('common expiry'),
        );
        api.ambiguous = true;
        expect(
          (await chat.invoke(AgentProjects.renew, {
            'projectId': 'nlp',
          }))['error'],
          contains('single eligible'),
        );
        expect(api.reads, isNot(contains('grants/v2/submitRevision')));
      },
    );
  }
}
