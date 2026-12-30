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
  bool staggered = false, ambiguous = false, sharedGpu = false;
  bool linked = false, missing = false, multiple = false;
  Json? extraPeriod;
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
          if (linked) 'id': 'A$time',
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
                if (ambiguous)
                  {
                    'grantGiver': 'other',
                    if (sharedGpu) ...{
                      'provider': 'alpha',
                      'category': 'GPU',
                      'balanceRequested': 600000,
                    },
                  },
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
            if (multiple)
              for (final time in [3, 4, 5, 6])
                item('nlp', 'APPROVED', 'other', time),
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
                'activeQuota': linked && i == 1
                    ? multiple
                          ? 1500000
                          : 1200000
                    : [1800000, 1500000, 50000, 50000000000, 0][i],
                'activeUsage': 700,
                'allocationGroups': [
                  {
                    'group': {
                      'allocations': [
                        if (linked && i == 1) ...[
                          {
                            'grantedIn': 'A1',
                            'quota': 600000,
                            'startDate': 1,
                            'endDate': expiry.millisecondsSinceEpoch + 86400000,
                          },
                          if (multiple)
                            {
                              'grantedIn': 'A2',
                              'quota': 300000,
                              'startDate': 1,
                              'endDate':
                                  expiry.millisecondsSinceEpoch + 86400000,
                            },
                          {
                            'grantedIn': 'A2',
                            'quota': 600000,
                            'startDate': 1,
                            if (!missing)
                              'endDate': expiry.millisecondsSinceEpoch,
                          },
                        ] else ...[
                          if (i == 0 && extraPeriod != null) extraPeriod!,
                          {
                            'startDate': 1,
                            'endDate':
                                expiry.millisecondsSinceEpoch +
                                (i == 0 ? (staggered ? 86400000 : -1) : 0),
                          },
                        ],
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

class _RenewalHome extends Preview {
  final fixture = _Renewal();
  bool stale = false, wrongScope = false, legacyOnly = false;
  bool v2 = true;
  final reportRequests = <Json>[];
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'features/retrieveEnabled') {
      return {
        'items': [if (v2) 'usage-v2'],
      };
    }
    if (project == 'nlp' && path.startsWith('accounting/v2/usage/')) {
      final category = fixture.categories[1];
      final group = <String, dynamic>{
        'title': 'Compute report',
        'key': 'gpu',
        'accountingModel': 'CONSUMPTION',
        'productType': 'COMPUTE',
        'unitAndFrequency': {
          'unit': category['accountingUnit'],
          'frequency': 'PERIODIC_MINUTE',
        },
      };
      if (path.endsWith('/retrieveOverview')) {
        expect(v2, isTrue);
        if (legacyOnly) throw Problem('V2 unavailable');
        return {
          'unitGroups': [group],
        };
      }
      if (path.endsWith('/retrieve')) {
        return {
          'reports': [
            {
              'title': 'Legacy compute',
              'accountingModel': 'CONSUMPTION',
              'unitAndFrequency': group['unitAndFrequency'],
              'productsCovered': [
                {'name': 'GPU', 'provider': 'alpha'},
              ],
              'kpis': {
                'activeQuotaAtStart': 1500000,
                'activeQuotaAtEnd': 0,
                'totalUsageAtStart': 60,
                'totalUsageAtEnd': 180,
              },
              'subProjectHealth': {
                'subProjectCount': 2,
                'atRisk': 1,
                'idle': 0,
              },
              'usageOverTime': {
                'absolute': [
                  {'timestamp': 1, 'usage': 90, 'utilizationPercent100': 25},
                ],
              },
            },
          ],
        };
      }
      expect(path, 'accounting/v2/usage/detail');
      reportRequests.add(body!);
      return {
        ...group,
        'unitGroupKey': 'gpu',
        'productsCovered': [
          if (body['products'].isEmpty || wrongScope) fixture.categories.first,
          category,
        ],
        'dailyActivity': [
          {'timestamp': body['start'], 'usageChange': 0},
        ],
        'kpis': {
          'periodUsage': 120,
          'activeQuotaAtEnd': 1500000,
          'activeUsageAtEnd': 700,
          'maxUsableAtEnd': 1499300,
          'nextMeaningfulExpiration': fixture.expiry.millisecondsSinceEpoch,
          'nextQuotaDrop': {
            'timestamp': fixture.expiry.millisecondsSinceEpoch,
            'quotaBefore': 1500000,
            'quotaAfter': 0,
            'wouldExceed': true,
          },
        },
      };
    }
    if (project == 'nlp' &&
        {
          'projects/v2/retrieve',
          'grants/v2/retrieveGrantGivers',
          'grants/v2/browse',
          'accounting/v2/browseWallets',
        }.contains(path)) {
      final result = await fixture.request(
        path,
        project: project,
        query: query,
        body: body,
      );
      if (stale &&
          reportRequests.isNotEmpty &&
          path == 'accounting/v2/browseWallets') {
        result['items'][1]['activeQuota'] = 123;
      }
      if (path == 'projects/v2/retrieve') {
        return {
          ...await super.request(path, project: project, query: query),
          'status': result['status'],
        };
      }
      return result;
    }
    if (body != null) fail('Unexpected write');
    return super.request(path, project: project, query: query);
  }
}

void main() {
  Future<void> tapLabel(WidgetTester t, String label) async {
    final f = find.text(label).last;
    await t.ensureVisible(f);
    // The workspace activity bar continues animating behind modal dialogs.
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(f);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
  }

  Future<_RenewalHome> begin(
    WidgetTester t, {
    bool missing = false,
    bool multiple = false,
  }) async {
    final api = _RenewalHome();
    api.fixture
      ..linked = true
      ..multiple = multiple
      ..missing = missing;
    await t.pumpWidget(MaterialApp(home: Home(api, () {})));
    await t.pumpAndSettle();
    final dynamic home = t.state(find.byType(Home));
    home.goSpace('nlp', 'Orchard', 4);
    await t.pumpAndSettle();
    await tapLabel(t, 'Prepare renewal');
    expect(find.text('Choose an application'), findsOneWidget);
    expect(find.text('Application #A1'), findsOneWidget);
    expect(find.text('Application #A2'), findsOneWidget);
    expect(find.text('Application #A9'), findsNothing);
    return api;
  }

  testWidgets(
    'Find an older grant and remove a single overlapping period before drafting',
    (t) async {
      final api = await begin(t, multiple: true);
      final search = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextFormField),
      );
      await t.enterText(search, '#A2');
      await t.pump();
      expect(find.text('Application #A1'), findsNothing);
      await tapLabel(t, 'Application #A2');
      final checkboxes = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(CheckboxListTile),
      );
      expect(checkboxes, findsNWidgets(2));
      await tapLabel(t, 'Choose date');
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Open draft'),
            )
            .onPressed,
        isNull,
      );
      final day = api.fixture.expiry.toIso8601String().substring(0, 10);
      await tapLabel(t, '$day UTC');
      expect(find.textContaining('overlaps a selected'), findsOneWidget);
      await tapLabel(t, 'Back');
      await t.tap(checkboxes.first);
      await t.pump();
      await tapLabel(t, 'Choose date');
      await tapLabel(t, 'Open draft');
      final draft = t
          .widget<GrantApplication>(find.byType(GrantApplication))
          .renewal!;
      expect(draft['amounts'], {'alpha/GPU': 10000});
      expect(draft['sourceId'], 'A2');
      expect(draft['start'], api.fixture.expiry.toIso8601String());
      expect(api.fixture.reads, isNot(contains('grants/v2/submitRevision')));
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'A renewal takes only the selected grant and keeps the editor editable',
    (t) async {
      final api = await begin(t);
      await tapLabel(t, 'Application #A1');
      await tapLabel(t, 'Back');
      await tapLabel(t, 'Application #A2');
      expect(find.text('alpha/GPU'), findsOneWidget);
      await tapLabel(t, 'Choose date');
      final date = api.fixture.expiry.toIso8601String().substring(0, 10);
      expect(find.text('Start · $date UTC'), findsOneWidget);
      await tapLabel(t, 'Open draft');
      final draft = t
          .widget<GrantApplication>(find.byType(GrantApplication))
          .renewal!;
      expect(draft['sourceId'], 'A2');
      expect(draft['amounts'], {'alpha/GPU': 10000});
      expect(draft['start'], api.fixture.expiry.toIso8601String());
      expect(draft['comparison'].single['quota'], 20000);
      final field = find.byKey(const ValueKey(('amount', _fund, 1)));
      await t.ensureVisible(field);
      await t.enterText(field, '8000');
      await t.pumpAndSettle();
      expect(find.text('8000'), findsOneWidget);
      expect(api.fixture.reads, isNot(contains('grants/v2/submitRevision')));
      await t.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.all(),
  );
  testWidgets(
    'Missing expiry waits for a custom date and cancellation sends nothing',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(375, 780);
      addTearDown(t.view.reset);
      final api = await begin(t, missing: true);
      await tapLabel(t, 'Application #A2');
      expect(find.textContaining('No expiry reported'), findsWidgets);
      await tapLabel(t, 'Choose date');
      await t.pump(const Duration(seconds: 12));
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Open draft'),
            )
            .onPressed,
        isNull,
      );
      await tapLabel(t, 'Custom start date');
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tapLabel(t, 'OK');
      expect(find.textContaining('Start ·'), findsWidgets);
      await tapLabel(t, 'Cancel');
      expect(find.byType(GrantApplication), findsNothing);
      expect(api.fixture.reads, isNot(contains('grants/v2/submitRevision')));
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Invalid drive path stays in its input dialog for correction', (
    t,
  ) async {
    await t.pumpWidget(MaterialApp(home: Home(Preview(), () {})));
    await t.pumpAndSettle();
    final dynamic home = t.state(find.byType(Home));
    home.goSpace('nlp', 'Orchard', 5);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('File tools'));
    await t.pumpAndSettle();
    await t.tap(find.text('Go to path'));
    await t.pumpAndSettle();
    final field = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextFormField),
    );
    await t.enterText(field, 'relative');
    await tapLabel(t, 'Continue');
    expect(find.text('Enter an absolute UCloud path.'), findsOneWidget);
    expect(find.text('relative'), findsOneWidget);
    await t.enterText(field, '/folder');
    await t.pumpAndSettle();
    expect(find.text('Enter an absolute UCloud path.'), findsNothing);
    await tapLabel(t, 'Cancel');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Renewal lets a user narrow a staggered grant and choose a funder',
    (t) async {
      final api = _RenewalHome();
      api.fixture
        ..ambiguous = true
        ..staggered = true;
      await t.pumpWidget(MaterialApp(home: Home(api, () {})));
      await t.pumpAndSettle();
      final dynamic home = t.state(find.byType(Home));
      home.goSpace('nlp', 'Orchard', 4);
      await t.pumpAndSettle();
      await t.tap(find.text('Prepare renewal'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      for (final name in ['Core', 'storage', 'inference']) {
        expect(find.text('Renew alpha/$name through'), findsOneWidget);
        await t.tap(find.text('Another fund').last);
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        await t.pump(const Duration(milliseconds: 400));
      }
      await t.tap(find.textContaining('alpha/GPU').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Compare renewal with current usage'));
      await t.pumpAndSettle();
      expect(find.textContaining('alpha/Core'), findsNothing);
      expect(find.textContaining('alpha/GPU'), findsWidgets);
      expect(find.textContaining('alpha/storage'), findsWidgets);
      expect(api.fixture.reads, isNot(contains('grants/v2/submitRevision')));
    },
  );
  testWidgets(
    'Direct renewal compares the prior application without sending it',
    (t) async {
      final api = _RenewalHome();
      await t.pumpWidget(MaterialApp(home: Home(api, () {})));
      await t.pumpAndSettle();
      final dynamic home = t.state(find.byType(Home));
      home.goSpace('nlp', 'Orchard', 4);
      await t.pumpAndSettle();
      await t.tap(find.text('Prepare renewal'));
      await t.pumpAndSettle();
      await t.tap(find.text('Compare renewal with current usage'));
      await t.pumpAndSettle();
      expect(find.textContaining('Previously requested'), findsWidgets);
      expect(find.textContaining('Remaining ·'), findsWidgets);
      expect(find.textContaining('excluded content'), findsNothing);
      expect(api.fixture.reads, isNot(contains('grants/v2/submitRevision')));
      await t.pumpWidget(const SizedBox());
    },
  );
  test('Outlook respects parent caps, expiry and capacity and never turns absent observations into zero', () {
    const day = Duration.millisecondsPerDay;
    final k = <String, dynamic>{
      'activeQuotaAtEnd': 100,
      'activeUsageAtEnd': 30,
      'quotaAtEnd': 130,
      'retiredUsageAtEnd': 10,
      'periodUsage': 20,
      'maxUsableAtEnd': 40,
      'nextMeaningfulExpiration': 4 * day,
      'nextQuotaDrop': {
        'timestamp': 4 * day,
        'quotaBefore': 100,
        'quotaAfter': 0,
      },
    };
    Map<String, String> run([String model = 'CONSUMPTION']) => usageOutlook(
      {'kpis': k, 'accountingModel': model},
      0,
      day * 2,
      (v) => '$v',
    );
    expect(run()['Expired unused quota'], '20');
    expect(run()['Usable balance'], '40');
    expect(run()['Estimated unused at expiry'], '20.0');
    expect(run('CAPACITY').containsKey('Estimated unused at expiry'), false);
    k['activeUsageAtEnd'] = 110;
    expect(run()['Above active quota'], '10');
    k.remove('activeUsageAtEnd');
    expect(run(), isEmpty);
  });
  for (final enabled in [false, true]) {
    testWidgets(
      'Legacy usage without a successful v2 report · enabled $enabled',
      (t) async {
        final api = _RenewalHome()
          ..legacyOnly = true
          ..v2 = enabled;
        await t.pumpWidget(MaterialApp(home: Home(api, () {})));
        await t.pumpAndSettle();
        final dynamic home = t.state(find.byType(Home));
        home.goSpace('nlp', 'Orchard', 4);
        await t.pumpAndSettle();
        for (final label in [
          'Usage',
          if (enabled) 'Legacy reports',
          'Legacy compute',
          'Usage and utilization',
        ]) {
          final target = find.text(label).first;
          await t.ensureVisible(target);
          await t.pumpAndSettle();
          await t.tap(target);
          await t.pumpAndSettle();
        }
        expect(find.textContaining('25% utilized'), findsOneWidget);
        expect(find.textContaining('1 at risk'), findsOneWidget);
        expect(api.reportRequests, isEmpty);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  for (final mode in ['current', 'stale', 'wrong product', 'split']) {
    testWidgets('Quota drop to scoped renewal · $mode', (t) async {
      final api = _RenewalHome()
        ..stale = mode == 'stale'
        ..wrongScope = mode == 'wrong product';
      api.fixture
        ..ambiguous = mode == 'split'
        ..sharedGpu = mode == 'split';
      await t.pumpWidget(MaterialApp(home: Home(api, () {})));
      await t.pumpAndSettle();
      final dynamic state = t.state(find.byType(Home));
      state.goSpace('nlp', 'Orchard', 4);
      await t.pumpAndSettle();
      Future<void> tap(String label) async {
        final f = label == 'Usage'
            ? find.text(label).first
            : find.text(label).last;
        expect(f, findsOneWidget, reason: label);
        await t.ensureVisible(f);
        await t.pump(const Duration(milliseconds: 400));
        await t.tap(f);
        // A pending funder choice keeps the dashboard progress bar active.
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        await t.pump(const Duration(milliseconds: 400));
      }

      await tap('Usage');
      await tap('Compute report');
      expect(
        find.textContaining('Quota falls by 25 000 GPU-hours'),
        findsOneWidget,
      );
      expect(find.text('11.67 GPU-hours'), findsOneWidget);
      expect(find.text('2 GPU-hours'), findsOneWidget);
      expect(find.text('Balance and outlook'), findsOneWidget);
      expect(find.text('Renew alpha/GPU'), findsNothing);
      await tap('Filter products');
      await tap('Core');
      await tap('Show selected (1)');
      final selected = [
        {'provider': 'alpha', 'name': 'GPU'},
      ];
      expect(api.reportRequests.last['products'], selected);
      if (api.wrongScope) {
        expect(find.text('Renew alpha/GPU'), findsNothing);
        expect(api.reportRequests, hasLength(2));
      } else {
        await tap('Compare periods and forecast');
        expect(api.reportRequests.last['products'], selected);
        expect(api.reportRequests.last['end'], api.reportRequests[1]['start']);
        await tap('Close');
        await tap('Renew alpha/GPU');
        if (api.stale) {
          expect(find.text('Compare renewal with current usage'), findsNothing);
          expect(
            find.textContaining('allocation or expiry changed'),
            findsWidgets,
          );
        } else {
          if (mode == 'split') {
            await tap('Split quota between funders');
            final fields = find.descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            );
            expect(fields, findsNWidgets(2));
            await t.enterText(fields.first, '10000');
            await t.enterText(fields.last, '14999');
            await t.pump();
            expect(
              t
                  .widget<FilledButton>(
                    find.widgetWithText(FilledButton, 'Use split'),
                  )
                  .onPressed,
              isNull,
            );
            await t.enterText(fields.last, '15000');
            await t.pump();
            await tap('Use split');
          }
          await tap('Compare renewal with current usage');
          if (mode == 'split') {
            for (final amount in ['10 000', '15 000']) {
              expect(
                find.textContaining('Proposed for funder · $amount'),
                findsOneWidget,
              );
            }
          }
          expect(find.textContaining('alpha/GPU'), findsWidgets);
          expect(find.textContaining('alpha/Core'), findsNothing);
          expect(find.textContaining('Remaining ·'), findsWidgets);
        }
      }
      expect(api.fixture.reads, isNot(contains('grants/v2/submitRevision')));
      await t.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.all(excluding: {TargetPlatform.fuchsia}));
  }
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
        final end = api.expiry.millisecondsSinceEpoch;
        for (final entry in [
          (start: 1, reason: 'single active expiry'),
          (start: end, reason: 'future allocation'),
        ]) {
          api.extraPeriod = {
            'startDate': entry.start,
            'endDate': end + 86400000,
            'quota': 100,
          };
          final additional = await chat.invoke(AgentProjects.renew, {
            'projectId': 'nlp',
          });
          expect(additional['error'], contains(entry.reason));
        }
        api.extraPeriod = null;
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
