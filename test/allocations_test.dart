import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/allocation.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';

import 'fixture_controls.dart';

class _Fixture extends Preview {
  final sends = <Json>[];
  final scopes = <String?>[];
  bool fail = false;
  bool empty = false;
  bool timeout = false;
  bool multiple = false;
  Json? existing;
  bool applying = false;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'grants/v2/browse' && existing != null) {
      return {
        'items': [existing!],
      };
    }
    if (path == 'grants/v2/retrieve') {
      expect(query['id'], existing!['id']);
      return existing!;
    }
    if (path == 'accounting/v2/browseWallets') {
      if (fail) throw Problem('Offline');
      return {
        'items': [
          if (!empty)
            for (final r in [
              ('CPU', 'north', 100, 100),
              ('Storage', 'north', 94, 100),
              ('GPU', 'south', 1, 10),
              ('Archive', 'south', 5, null),
            ])
              {
                'paysFor': {
                  'name': r.$1,
                  'provider': r.$2,
                  'accountingUnit': {
                    'namePlural': r.$1 == 'Storage' ? 'GB' : 'hours',
                  },
                },
                'totalUsage': r.$3,
                'quota': r.$4,
              },
        ],
      };
    }
    if (path == 'grants/v2/deleteComment') {
      expect(project, isNull);
      sends.add(body!);
      return {};
    }
    if (path.startsWith('grants/')) {
      scopes.add(project);
      if (path == 'grants/v2/retrieveGrantGivers') {
        // Fixture callbacks can run while the native binding is pumping.
        // Validate the request without starting a second guarded test API.
        final expected = applying
            ? {'type': 'NewProject', 'title': 'Fieldwork'}
            : project == null
            ? {'type': 'PersonalWorkspace'}
            : {'type': 'ExistingProject', 'id': project};
        if (!mapEquals<String, dynamic>(body, expected)) {
          throw StateError('Unexpected fixture recipient');
        }
        if (multiple) {
          final response = await super.request(
            path,
            project: project,
            body: body,
          );
          final Json giver = response['grantGivers'].single;
          final Json template = giver['templates']['structured'];
          template['existingProject'] = [
            ...template['existingProject'],
            {
              'title': 'Storage plan',
              'name': 'storage',
              'rows': 3,
              'optional': false,
            },
            {'title': 'Additional notes', 'name': 'notes', 'optional': true},
          ];
          final Json cpu = giver['categories'].first;
          giver['categories'] = [
            for (final provider in ['North', 'South'])
              {...cpu, 'provider': provider},
          ];
          return response;
        }
      } else {
        expect(path, 'grants/v2/submitRevision');
        sends.add(body!);
        if (timeout) throw TimeoutException('lost response');
      }
    }
    return super.request(path, project: project, body: body, query: query);
  }
}

void registerGuidedGrant({bool native = false}) {
  testWidgets(
    'Guided application validates amounts and keeps answers through Back',
    (t) async {
      final api = _Fixture()..multiple = true;
      await _start(t, api, project: 'nlp');
      await _tap(t, 'Guided application');
      await _tap(t, 'Current workspace');
      await _tap(t, 'Research computing');
      await _tap(t, 'Set amounts');
      final amount = find.byKey(const ValueKey(('amount', 'demo-fund', 1)));
      await t.fillControl(amount, '-1');
      await _tap(t, 'Answer questions');
      expect(find.textContaining('Enter a positive amount'), findsOneWidget);
      await t.fillControl(amount, '12');
      await t.waitForControl(find.textContaining('CPU · 12 CPU-hours'));
      await _tap(t, 'Answer questions');
      final purpose = find.byKey(const ValueKey(('answer', 'demo-fund', 0)));
      await t.fillControl(purpose, 'Synthetic purpose');
      await _tap(t, 'Review application');
      expect(find.text('Required'), findsOneWidget);
      await _tap(t, 'Back');
      expect(find.text('12'), findsWidgets);
      await _tap(t, 'Answer questions');
      await t.waitForControl(purpose);
      expect(find.text('Synthetic purpose'), findsOneWidget);
      await t.fillControl(
        find.byKey(const ValueKey(('answer', 'demo-fund', 1))),
        'Plan',
      );
      await _tap(t, 'Review application');
      await t.waitForControl(find.text('CPU · South · 12 CPU-hours'));
      expect(find.text('CPU · South · 12 CPU-hours'), findsOneWidget);
      expect(api.sends, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
    variant: native
        ? const DefaultTestVariant()
        : TargetPlatformVariant.all(excluding: {TargetPlatform.fuchsia}),
  );
}

void main() {
  registerGuidedGrant();
  testWidgets('Guided application uses personal scope for new project', (
    t,
  ) async {
    final api = _Fixture()..applying = true;
    await _start(t, api);
    await _tap(t, 'Guided application');
    await _tap(t, 'New project');
    await t.enterText(
      find.widgetWithText(TextFormField, 'Project name'),
      'Fieldwork',
    );
    await _tap(t, 'Continue');
    expect(find.textContaining('New project · Fieldwork'), findsWidgets);
    expect(api.scopes, [null]);
    expect(api.sends, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  test(
    'Transfer capacity uses the lower usable balance in recognized byte units',
    () {
      int? capacity(
        String unit, {
        int used = 6,
        String type = 'STORAGE',
        int? limit,
      }) => Allocation.from({
        'paysFor': {
          'productType': type,
          'accountingUnit': {'name': unit},
        },
        'activeQuota': 10,
        'activeUsage': used,
        'maxUsable': ?limit,
      }).availableBytes;
      expect(capacity('GB'), 4000000000);
      expect(capacity('GiB', limit: 2), 2147483648);
      expect(capacity('GB', limit: 7), 4000000000);
      expect(capacity('B', used: 11), 0);
      expect(capacity('GB-days'), isNull);
      expect(capacity('GB', type: 'COMPUTE'), isNull);
    },
  );

  test(
    'upstream received wallet keeps small usage and exact available balance',
    () {
      final wallet = jsonDecode(
        File('test/fixtures/received_wallet.json').readAsStringSync(),
      ) as Json;
      final expiry = DateTime.now()
          .add(const Duration(days: 3))
          .millisecondsSinceEpoch;
      wallet['allocationGroups'][0]['group']['allocations'][0]['endDate'] =
          expiry;
      final allocation = Allocation.from(wallet);
      expect(allocation.description, '11.67 / 25 000 GPU-hours');
      expect(Allocation.format(allocation.maxUsable), '24 988.33');
      expect(allocation.nextExpiry?.millisecondsSinceEpoch, expiry);
    },
  );

  registerCommentReview();
  test(
    'Questions with repeated names preserve all answers and cannot hide status',
    () {
      final fields = grantDocumentFields({
        'form': {
          'answerForms': [
            for (final id in ['North', 'South'])
              {
                'allocatorId': id,
                'answerFields': [
                  for (final index in [1, 2])
                    {
                      'field': {'title': 'Status'},
                      'answer': '$id $index',
                    },
                ],
              },
          ],
        },
      });
      expect(fields.values, ['North 1', 'North 2', 'South 1', 'South 2']);
      expect(fields.containsKey('Status'), false);
    },
  );
  for (final applying in [false, true]) {
    for (final stale in [false, true]) {
      testWidgets(
        'Editing a returned application checks revision before resubmission · stale $stale · new project $applying',
        (t) async {
          final api = _Fixture()..applying = applying;
          final period = {
            'start': DateTime.utc(2035, 1).millisecondsSinceEpoch,
            'end': DateTime.utc(2035, 3).millisecondsSinceEpoch - 1,
          };
          final original = <String, dynamic>{
            'id': 'demo',
            'createdBy': api.user,
            'status': <String, dynamic>{'overallState': 'IN_PROGRESS'},
            'currentRevision': {
              'revisionNumber': 3,
              'document': {
                'recipient': applying
                    ? {'type': 'newProject', 'title': 'Fieldwork'}
                    : {'type': 'personalWorkspace', 'username': api.user},
                'allocationPeriod': period,
                'referenceIds': ['external'],
                'form': {
                  'type': 'structured',
                  'answerForms': [
                    {
                      'allocatorId': 'demo-fund',
                      'templateRevisionNumber': 1,
                      'answerFields': [
                        {
                          'field': {'name': 'purpose'},
                          'answer': 'Synthetic research',
                        },
                      ],
                    },
                  ],
                },
                'allocationRequests': [
                  {
                    'provider': 'ucloud',
                    'category': 'CPU',
                    'balanceRequested': 120,
                    'grantGiver': 'demo-fund',
                    'period': period,
                  },
                ],
              },
            },
          };
          api.existing = original;
          if (applying) {
            original['status']['revisions'] = [
              {
                'revisionNumber': 0,
                'document': {
                  'form': {'text': 'Earlier text'},
                },
              },
              {
                'revisionNumber': 2,
                'document': {
                  'form': {'text': 'Changed text'},
                },
              },
            ];
            await _start(t, api);
            await _tap(t, 'Grant applications');
            await _tap(t, 'Application #demo');
            await _tap(t, 'Revision 2');
            expect(
              find.textContaining('Before · Earlier text'),
              findsOneWidget,
            );
            expect(find.textContaining('After · Changed text'), findsOneWidget);
            await _tap(t, 'Edit application');
          } else {
            await t.pumpWidget(
              MaterialApp(
                home: GrantApplication(
                  api,
                  null,
                  'My workspace',
                  () => true,
                  revision: original,
                ),
              ),
            );
            await t.pumpAndSettle();
          }
          expect(find.text('Synthetic research'), findsOneWidget);
          await t.enterText(
            find.byKey(const ValueKey(('answer', 'demo-fund', 0))),
            'Updated research',
          );
          await _tap(t, 'Review application');
          await t.enterText(
            find.widgetWithText(TextFormField, 'Revision comment'),
            'Updated purpose',
          );
          await _tap(t, 'Review');
          expect(api.sends, isEmpty);
          if (stale) {
            api.existing = {
              ...original,
              'currentRevision': {
                ...(original['currentRevision'] as Json),
                'revisionNumber': 4,
              },
            };
          }
          await _tap(t, 'Simulate submission');
          if (stale) {
            expect(api.sends, isEmpty);
            expect(find.textContaining('Nothing sent'), findsOneWidget);
          } else {
            final body = api.sends.single;
            expect(
              body['revision']['recipient'],
              original['currentRevision']['document']['recipient'],
            );
            await _tap(t, 'Simulated application');
            expect(find.text('Updated research'), findsOneWidget);
            expect(body['applicationId'], 'demo');
            expect(body['revision']['referenceIds'], ['external']);
            expect(
              body['revision']['allocationRequests'].single['balanceRequested'],
              120,
            );
            expect(
              body['revision']['form']['answerForms']
                  .single['answerFields']
                  .single['answer'],
              'Updated research',
            );
          }
        },
      );
    }
  }
  testWidgets('Allocations and Overview share balances, scope and filters', (
    t,
  ) async {
    final api = _Fixture();
    await _start(t, api);
    expect(find.text('0 hours left'), findsOneWidget);
    expect(find.text('6 GB left'), findsOneWidget);
    expect(find.text('At limit'), findsOneWidget);
    await _tap(t, 'Unknown  1');
    expect(find.text('Quota unknown'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await _tap(t, 'Near limit  2');
    expect(find.text('Archive'), findsNothing);
    await _tap(t, 'All providers');
    await t.tap(find.text('south').last);
    await t.pumpAndSettle();
    await _tap(t, 'Clear filters');
    await t.enterText(find.byType(TextField).first, 'GPU');
    await t.pumpAndSettle();
    expect(find.text('9 hours left'), findsOneWidget);
    expect(find.text('6 GB left'), findsNothing);
    await _tap(t, 'Overview');
    expect(find.text('6 GB left'), findsOneWidget);
    expect(find.text('At limit'), findsOneWidget);
    expect(find.text('Archive'), findsNothing);
    await _tap(t, 'View all');
    expect(find.text('Archive'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Empty workspace can apply, failed reads retry, members cannot apply',
    (t) async {
      final api = _Fixture()..fail = true;
      await _start(t, api, project: 'vision');
      expect(find.text('Apply for resources'), findsNothing);
      api
        ..fail = false
        ..empty = true;
      await _tap(t, 'Retry allocations');
      expect(find.text('No allocations in this workspace.'), findsOneWidget);
      final dynamic home = t.state(find.byType(Home));
      home.goSpace('nlp', 'Language lab', 4);
      await t.pumpAndSettle();
      await _tap(t, 'Apply for resources');
      expect(api.scopes, ['nlp']);
      expect(api.sends, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Grant form keeps provider-specific amounts and required and optional answers separate',
    (t) async {
      final api = _Fixture()..multiple = true;
      await _start(t, api, project: 'nlp');
      await _tap(t, 'Apply for resources');
      await _tap(t, 'Research computing');
      expect(find.text('North'), findsOneWidget);
      expect(find.text('South'), findsOneWidget);
      await _tap(t, '3 months');
      await t.tap(find.text('6 months').last);
      await t.pumpAndSettle();
      expect(find.text('6 months'), findsOneWidget);
      expect(find.text('Additional notes (optional)'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey(('amount', 'demo-fund', 1))),
        '12',
      );
      await _tap(t, 'South');
      expect(find.text('CPU · 12 CPU-hours'), findsOneWidget);
      expect(
        find.byKey(const ValueKey(('amount', 'demo-fund', 1))),
        findsNothing,
      );
      await t.enterText(
        find.byKey(const ValueKey(('answer', 'demo-fund', 0))),
        'Fixture purpose',
      );
      await _tap(t, 'Review application');
      expect(find.text('Required'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey(('answer', 'demo-fund', 1))),
        'Fixture plan',
      );
      final north = find.byKey(const ValueKey(('amount', 'demo-fund', 0)));
      await t.enterText(north, '-1');
      await _tap(t, 'North');
      await _tap(t, 'Review application');
      expect(north.hitTestable(), findsOneWidget);
      await t.enterText(north, '');
      await _tap(t, 'Review application');
      expect(find.text('CPU · South · 12 CPU-hours'), findsOneWidget);
      expect(api.sends, isEmpty);
      await _tap(t, 'Simulate submission');
      final rev = api.sends.single['revision'];
      final item = rev['allocationRequests'].single;
      final startDate = DateTime.fromMillisecondsSinceEpoch(
        item['period']['start'],
        isUtc: true,
      );
      expect(
        item['period']['end'],
        DateTime.utc(
              startDate.year,
              startDate.month + 6,
            ).millisecondsSinceEpoch -
            1,
      );
      expect(item['provider'], 'South');
      expect(item['balanceRequested'], 720);
      expect(
        [
          for (final field in rev['form']['answerForms'].single['answerFields'])
            field['answer'],
        ],
        ['Fixture purpose', 'Fixture plan', ''],
      );
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final project in [null, 'nlp']) {
    testWidgets(
      'Grant application for $project validates, reviews, edits and sends once',
      (t) async {
        final api = _Fixture();
        await _start(t, api, project: project);
        await _tap(t, 'Apply for resources');
        await _tap(t, 'Research computing');
        await _tap(t, 'Review application');
        expect(find.text('Required'), findsOneWidget);
        await t.enterText(
          find.byKey(const ValueKey(('answer', 'demo-fund', 0))),
          'Fixture purpose',
        );
        final amount = find.byKey(const ValueKey(('amount', 'demo-fund', 0)));
        await t.enterText(amount, '1.5');
        await _tap(t, 'Review application');
        expect(api.sends, isEmpty);
        await _tap(t, 'Back to edit');
        await t.enterText(amount, '2');
        api.timeout = project == null;
        await _tap(t, 'Review application');
        await _tap(t, 'Simulate submission');
        expect(api.scopes, [project, project]);
        final rev = api.sends.single['revision'];
        expect(
          rev['recipient'],
          project == null
              ? {'type': 'personalWorkspace', 'username': 'alex'}
              : {'type': 'existingProject', 'id': project},
        );
        final request = rev['allocationRequests'].single;
        expect(request['balanceRequested'], 120);
        expect(request['period'], rev['allocationPeriod']);
        expect(request['period']['end'] % 86400000, 86399999);
        final form = rev['form']['answerForms'].single;
        expect(form['templateRevisionNumber'], 1);
        expect(form['answerFields'].single['answer'], 'Fixture purpose');
        expect(
          find.textContaining(
            api.timeout ? 'Submission unconfirmed' : 'Demo complete',
          ),
          findsOneWidget,
        );
        expect(find.text('Review application'), findsNothing);
        if (api.timeout) {
          api.existing = {
            'id': 'fixture-received',
            'createdBy': 'alex',
            'currentRevision': {'document': rev},
            'status': {'overallState': 'IN_PROGRESS'},
          };
          await _tap(t, 'Check sent applications');
          expect(find.text('Application #fixture-received'), findsOneWidget);
          await _tap(t, 'Application #fixture-received');
          expect(find.textContaining('Fixture purpose'), findsWidgets);
          expect(api.sends, hasLength(1));
        }
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  test('Grant units convert hours and microcredits without silently accepting nonpositive amounts', () {
    final scale = AccountingScale.from({
      'accountingUnit': {'floatingPoint': true, 'namePlural': 'credits'},
    });
    expect(scale.toRaw(1.0000001), 1000000);
    for (final n in [0.0, -1.0, double.nan, double.infinity]) {
      expect(() => scale.toRaw(n), throwsFormatException);
    }
  });

  testWidgets(
    'A blocked draft stays visible through another notice and retries the latest answers',
    (t) async {
      final api = _Fixture();
      await _start(t, api, project: 'nlp');
      await _tap(t, 'Apply for resources');
      await _tap(t, 'Research computing');
      final answer = find.byKey(const ValueKey(('answer', 'demo-fund', 0)));
      await t.enterText(answer, 'Fixture text containing the word password');
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      final warning = find.textContaining('Draft not saved');
      expect(warning, findsOneWidget);
      notice(t.element(answer), 'Another message');
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      expect(warning, findsOneWidget);
      await t.enterText(answer, 'Revised fixture answer');
      await t.pump();
      await _tap(t, 'Retry save');
      expect(warning, findsNothing);
      expect(find.text('Draft saved locally'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await _tap(t, 'Apply for resources');
      await _tap(t, 'Resume draft');
      expect(find.text('Revised fixture answer'), findsOneWidget);
      expect(api.sends, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Application autosave restores only in its original workspace and never submits',
    (t) async {
      final api = _Fixture();
      await _start(t, api, project: 'nlp');
      await _tap(t, 'Apply for resources');
      await _tap(t, 'Research computing');
      final answer = find.byKey(const ValueKey(('answer', 'demo-fund', 0)));
      await t.enterText(answer, 'Fixture purpose');
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.text('Draft saved locally'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await _tap(t, 'Apply for resources');
      await _tap(t, 'Resume draft');
      expect(find.text('Fixture purpose'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      final dynamic home = t.state(find.byType(Home));
      home.goSpace(null, 'Personal', 4);
      await t.pumpAndSettle();
      await _tap(t, 'Apply for resources');
      expect(find.text('Resume draft'), findsNothing);
      expect(api.sends, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
}

Future<void> _tap(WidgetTester t, String label) async {
  final control = find.text(label);
  await t.waitForControl(control);
  await t.tapControl(control.first);
}

Future<void> _start(WidgetTester t, _Fixture api, {String? project}) async {
  await t.pumpWidget(MaterialApp(home: Home(api, () {})));
  await t.pumpAndSettle();
  final dynamic home = t.state(find.byType(Home));
  home.goSpace(project, 'Test workspace', 4);
  await t.pumpAndSettle();
}

void registerCommentReview() {
  for (final mode in ['cancel', 'changed author', 'confirmed']) {
    testWidgets('Remove only my reviewed grant comment · $mode', (t) async {
      final api = _Fixture();
      final mine = {
        'id': '71',
        'username': 'alex',
        'comment': 'Fixture comment',
      };
      api.existing = {
        'id': '17',
        'createdBy': api.user,
        'status': {
          'overallState': 'APPROVED',
          'comments': [
            {'id': '70', 'username': 'another', 'comment': 'Another message'},
            mine,
          ],
        },
        'currentRevision': {
          'revisionNumber': 3,
          'document': {
            'recipient': {'type': 'personalWorkspace', 'username': api.user},
            'allocationRequests': [],
          },
        },
      };
      await _start(t, api);
      await _tap(t, 'Grant applications');
      await _tap(t, 'Application #17');
      await _tap(t, 'Remove my comment');
      expect(find.textContaining('Fixture comment'), findsOneWidget);
      expect(find.textContaining('Another message'), findsNothing);
      if (mode == 'changed author') {
        api.existing!['status'] = {
          'overallState': 'APPROVED',
          'comments': [
            {...mine, 'username': 'another'},
          ],
        };
      }
      await _tap(t, mode == 'cancel' ? 'Cancel' : 'Remove comment');
      expect(api.sends, [
        if (mode == 'confirmed') {'applicationId': '17', 'commentId': '71'},
      ]);
      await t.pumpWidget(const SizedBox());
    });
  }
}
