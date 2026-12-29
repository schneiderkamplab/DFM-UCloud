import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/allocation.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/observations.dart';
import 'package:ucloud_app/provider_inputs.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/ucx.dart';

import 'provider_codec.dart' show count, header, text, mount;

List<int> frame(int revision, {bool snapshot = false, bool remove = false}) => [
  ...header(21),
  ...text('machines'),
  ...(ByteData(8)..setInt64(0, revision)).buffer.asUint8List(),
  snapshot ? 1 : 0,
  ...count(snapshot ? 1 : 0),
  if (snapshot) ...[...text('type'), ...text('Machine'), ...text(''), 0, 0],
  ...count(remove ? 0 : 1),
  if (!remove) ...[
    ...text('k'),
    ...text('group'),
    ...count(1),
    ...text('Value $revision'),
  ],
  ...count(remove ? 1 : 0),
  if (remove) ...text('k'),
  if (!remove) ...[
    1,
    ...count(1),
    ...count(1),
    ...text('open'),
    0,
    ...text('Disabled'),
    ...text('Open'),
    1,
    ...count(1),
    1,
  ],
];
void main() {
  test('Incomplete provider parts preserve valid neighbors and original stream indexing', () {
    final s = UcxSession();
    final audio = <String, dynamic>{'kind': 'audio', 'fileId': 'ok'};
    s.model.addAll({
      'currentThreadId': 'chat',
      'chat.streamingThreadId': 'chat',
      'chat.messages': [
        {'role': 'system', 'synthetic': true},
        {'role': 'assistant', 'content': 'old'},
      ],
      'chat.streamingMessages': [
        {
          'role': 'assistant',
          'messageIndex': 1,
          'content': 'partial',
          'parts': [
            false,
            {'kind': 'unknown'},
            audio,
            {'kind': 'text', 'text': 55},
          ],
        },
      ],
    });
    final item = s.messages.single;
    expect(item['content'], 'partial');
    expect(rows(item['parts']).map((v) => v['kind']), [
      'unavailable',
      'unavailable',
      'audio',
      'unavailable',
    ]);
    expect(identical(rows(item['parts'])[2], audio), isTrue);
    s.model['chat.streamingMessages'] = 'bad';
    expect(s.messages.single['content'], 'old');
    s.model['chat.messages'] = [
      null,
      {'content': false, 'parts': 45},
    ];
    for (final m in s.messages) {
      expect(rows(m['parts']).single['kind'], 'unavailable');
    }
  });

  test('an empty telemetry window explicitly states what is missing', () {
    final gpu = Observations().gpu('scope', 'job', DateTime.now());
    expect(gpu['ranks'], isEmpty);
    expect(gpu['missingEvidence'], contains('unknown'));
  });
  test(
    'provider cost mixes only identical units and never sums missing prices',
    () {
      final model = <String, dynamic>{
        'choice': {'provider': 'p', 'category': 'c', 'id': 's'},
        'nodes': 2,
      };
      final products = <Json>[
        {
          'name': 's',
          'price': 1,
          'category': {
            'provider': 'p',
            'name': 'c',
            'accountingFrequency': 'PERIODIC_DAY',
            'accountingUnit': {'name': 'credits'},
          },
        },
      ];
      final entry = {
        'title': 'Controller',
        'machineBindPath': 'choice',
        'countBindPath': 'nodes',
      };
      expect(
        providerCosts(
          {
            'entries': [entry],
          },
          model,
          products,
        ).last,
        'Total · 60 credits',
      );
      expect(
        providerCosts(
          {
            'entries': [
              entry,
              {...entry, 'machineBindPath': 'other'},
            ],
          },
          model,
          products,
        ).last,
        'Total unavailable',
      );
    },
  );
  test(
    'funding distinguishes future and expired grant periods from usable quota',
    () {
      final wallet = <String, dynamic>{
        'paysFor': {
          'provider': 'p',
          'name': 'c',
          'accountingUnit': {'name': 'credit', 'floatingPoint': true},
        },
        'allocationGroups': [
          {
            'parent': {'projectTitle': 'Lab'},
            'group': {
              'allocations': [
                for (final start in [0, 10, 20])
                  {
                    'grantedIn': 3,
                    'startDate': start,
                    'endDate': start + 10,
                    'quota': 500000,
                  },
                {'grantedIn': 4, 'startDate': 10, 'endDate': 20, 'quota': 9},
              ],
            },
          },
        ],
      };
      final now = DateTime.fromMillisecondsSinceEpoch(10);
      final periods = fundingPeriods([wallet], now, grant: '3');
      expect(periods.map((v) => v['state']), [
        'Upcoming',
        'Current period',
        'Expired',
      ]);
      expect(periods.first['quota'], '0.5 credit');
      expect(fundingPeriods([wallet], now, grant: '5'), isEmpty);
    },
  );
  test('review expires on a changed price, machine or billing unit', () {
    final category = {
      'accountingFrequency': 'PERIODIC_HOUR',
      'accountingUnit': {'name': 'credit'},
    };
    final p = {'price': 5, 'category': category, 'gpu': 2};
    expect(sameLaunchTerms(p, {...p, 'description': 'new'}), isTrue);
    for (final changed in [
      {...p, 'price': 6},
      {...p, 'gpu': 0},
      {
        ...p,
        'fraction': {'denominator': 2},
      },
      {
        ...p,
        'category': {...category, 'accountingFrequency': 'PERIODIC_MINUTE'},
      },
      {
        ...p,
        'category': {
          ...category,
          'accountingUnit': {'name': 'core'},
        },
      },
    ]) {
      expect(sameLaunchTerms(p, changed), isFalse);
    }
    final wallet = Allocation.from({
      'paysFor': category,
      'allocationGroups': [
        {
          'group': {
            'allocations': [
              {
                'endDate': DateTime.now()
                    .add(const Duration(hours: 2))
                    .millisecondsSinceEpoch,
              },
            ],
          },
        },
      ],
    });
    expect(launchImpact(p, 1, 3600, wallet), isNot(contains('expires')));
    expect(launchImpact(p, 1, 10800, wallet), contains('expires'));
  });
  test(
    'table preview handles quoted delimiters, newlines and plain formulas',
    () {
      expect(previewRows('a,"b,c","two\nlines"\r\n=1,"x""y",', ','), [
        ['a', 'b,c', 'two\nlines'],
        ['=1', 'x"y', ''],
      ]);
      expect(() => previewRows('a,"open', ','), throwsFormatException);
    },
  );
  test(
    'workspace chat locator isolates providers, accounts and workspaces',
    () async {
      final api = Preview();
      const wallet = (
        project: 'x',
        title: 'Demo',
        provider: 'a',
        balance: 'Free',
      );
      await rememberConversation(api, wallet, 'same');
      expect(await lastConversation(api, 'x'), ('a', 'same'));
      expect(await lastConversation(api, 'y'), isNull);
      await rememberConversation(api, (
        project: 'x',
        title: 'Demo',
        provider: 'b',
        balance: 'Free',
      ), 'same');
      expect(await lastConversation(api, 'x'), ('b', 'same'));
      api.user = 'next';
      expect(await lastConversation(api, 'x'), isNull);
    },
  );
  test(
    'internet approval needs an active, unexpired, unambiguous destination',
    () {
      final now = DateTime.utc(2026);
      final p = {
        'active': true,
        'url': 'https://example.invalid/path',
        'threadId': 'first',
      };
      expect(canApproveInternet(p, now), isTrue);
      expect(
        canApproveInternet({
          ...p,
          'expiresAt': now.millisecondsSinceEpoch,
        }, now),
        isFalse,
      );
      expect(canApproveInternet({...p, 'active': false}, now), isFalse);
      expect(
        canApproveInternet({...p, 'url': 'file:///not-allowed'}, now),
        isFalse,
      );
      expect(
        permissionKey(p),
        isNot(permissionKey({...p, 'threadId': 'other'})),
      );
    },
  );
  test('image paste detects content independently of clipboard labels', () {
    expect(
      pickedImageName(Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10])),
      'image.png',
    );
    expect(
      pickedImageName(Uint8List.fromList('not an image'.codeUnits)),
      isNull,
    );
  });
  test(
    'stack replacement is bound to the exact running machine and workspace',
    () {
      final controller = Preview.job('x', 'controller', 'demo', 'RUNNING');
      controller['owner'] = {'project': 'w'};
      final status = {
        'jobs': [controller],
        'ucxUiMode': 'Replacement',
        'ucxConnectJobId': 'x',
      };
      final stack = {'id': 's', 'status': status};
      expect(stackController(stack, 'w'), 'x');
      expect(stackInfo(stack)['resourceCount'], 1);
      expect(stackController(stack, 'other'), isNull);
      controller['status']['state'] = 'SUSPENDED';
      expect(stackController(stack, 'w'), isNull);
    },
  );

  test(
    'provider table frame snapshots, actions, stale changes and removals',
    () {
      final s = UcxSession(forms: true)
        ..receive(mount())
        ..receive(frame(1, snapshot: true));
      final table = s.tables['machines']!;
      expect(table.labels, ['Machine']);
      expect(table.rows['k']!.actions.single.enabled, isFalse);
      expect(table.rows['k']!.busy, isTrue);
      s.receive(frame(3));
      s.receive(frame(2));
      expect(s.tables['machines']!.rows['k']!.cells, ['Value 3']);
      final truncated = frame(4)..removeLast();
      expect(() => s.receive(truncated), throwsFormatException);
      expect(s.tables['machines']!.revision, 3);
      s.receive(frame(5, remove: true));
      expect(s.tables['machines']!.rows, isEmpty);
    },
  );
  test('pending tree is restricted to the chosen visible root', () {
    expect(validTransferName('Root/nested/a.txt', 'Root'), isTrue);
    for (final key in [
      'Root/../b',
      'Root//a',
      'Root/.hidden',
      'Other/a',
      r'Root/a\b',
      'Root/C:drive',
    ]) {
      expect(validTransferName(key, 'Root'), isFalse);
    }
    expect(validTransferName('Root/a.txt', null), isFalse);
  });
  test('renewal split preserves billable units', () {
    final scale = AccountingScale.from({
      'accountingUnit': {'name': 'credits', 'floatingPoint': true},
    });
    expect(quotaSplit({'a': '2,5', 'b': '7.5'}, 10, scale), {
      'a': 2.5,
      'b': 7.5,
    });
    for (final value in ['7', '8', '7.5000004', 'NaN', '-1', '']) {
      expect(quotaSplit({'a': '2.5', 'b': value}, 10, scale), isNull);
    }
  });
  test('report comparison needs identical billing scope and excludes capacity forecasts', () {
    final group = {
      'periodUsage': 5,
      'accountingModel': 'CONSUMPTION',
      'unitAndFrequency': {'frequency': 'ONCE'},
      'productsCovered': [
        {'name': 'credits', 'provider': 'fixture'},
      ],
    };
    final week = const Duration(days: 7).inMilliseconds;
    expect(forecastUsage(group, 14, week), 10);
    expect(
      forecastUsage({...group, 'accountingModel': 'CAPACITY'}, 14, week),
      isNull,
    );
    expect(forecastUsage(group, 14, 0), isNull);
    expect(sameUsageScope(group, group), isTrue);
    expect(
      sameUsageScope(group, {
        ...group,
        'productsCovered': [
          {'name': 'credits', 'provider': 'other'},
        ],
      }),
      isFalse,
    );
  });
}
