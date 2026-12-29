import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/allocation.dart';
import 'package:ucloud_app/cloud.dart';

class _Api extends Preview {
  final pair = <String, dynamic>{
    'product': {
      'name': 'addr',
      'price': 1500000,
      'category': {
        'name': 'ip',
        'provider': 'fixture',
        'accountingFrequency': 'PERIODIC_DAY',
        'accountingUnit': {'name': 'Credits', 'floatingPoint': true},
      },
    },
    'support': {'enabled': true},
  };
  String groupName = 'Lab members';
  String owner = 'lab';
  bool revoked = false;
  bool missingReceipt = false;
  final reads = <String?>[];
  final writes = <(String, String?, Json)>[];
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'files/move') {
      writes.add((path, project, body!['items'].single));
      return {
        'responses': [null],
      };
    }
    reads.add(project);
    if (path == 'networkips/retrieveProducts') {
      return {
        'productsByProvider': {
          'fixture': [pair],
        },
      };
    }
    if (path == 'projects/v2/retrieve') {
      return {
        'id': project,
        'status': {
          'groups': [
            {
              'id': 'a',
              'specification': {'project': project, 'title': groupName},
            },
            {
              'id': 'b',
              'specification': {'project': 'other', 'title': 'Not in project'},
            },
          ],
        },
      };
    }
    if (path == 'networkips/retrieve') {
      return {
        'id': query['id'],
        'owner': {'project': owner},
        'permissions': {
          'myself': ['ADMIN'],
          'others': [],
        },
        'specification': writes.first.$3,
      };
    }
    if (path == 'files/browse') return {'items': []};
    expect(path, 'files/retrieve');
    return {
      'id': query['id'],
      'status': {
        'type': query['id'] == '/2' ? 'DIRECTORY' : 'FILE',
        'modifiedAt': 1,
      },
      'permissions': {
        'myself': [if (!revoked || project != 'to') 'EDIT'],
      },
    };
  }

  @override
  Future<Json> bulk(String path, String? project, Json item) async {
    writes.add((path, project, item));
    return missingReceipt ? {} : {'id': '7'};
  }
}

void main() {
  test('IP capacity uses the provider unit and avoids a recurring charge', () {
    final api = _Api();
    final Json product = api.pair['product'];
    product['price'] = 1;
    product['category'].addAll({
      'accountingModel': 'CAPACITY',
      'accountingFrequency': 'ONCE',
      'accountingUnit': {
        'name': 'IP',
        'namePlural': 'IPs',
        'floatingPoint': false,
      },
    });
    expect(productRate(product), '1 IP of capacity');
    product['price'] = 2;
    expect(productRate(product), '2 IPs of capacity');
  });

  test('Per-second catalog estimates and displayed compute hours agree', () {
    final p = <String, dynamic>{
      'price': 1,
      'category': {
        'accountingFrequency': 'PERIODIC_SECOND',
        'productType': 'COMPUTE',
        'accountingUnit': {'name': 'GPU', 'displayFrequencySuffix': true},
      },
    };
    expect(estimatedCost(p, 2, 3600), closeTo(2, 0.000001));
    p['category']['accountingUnit'] = {
      'name': 'Credit',
      'namePlural': 'Credits',
      'floatingPoint': true,
    };
    p['price'] = 1500000;
    expect(productRate(p), '1.5 Credits per second');
    expect(estimatedCost(p, 1, 2), 3);
  });

  test('An ambiguous create cannot replay the same quote', () async {
    final api = _Api()..missingReceipt = true;
    final quote = ResourceQuote(api, 'lab', 'networkips', {
      'product': {'id': 'addr', 'provider': 'fixture', 'category': 'ip'},
    }, api.pair);
    for (final _ in [1, 2]) {
      await expectLater(quote.create(() => true), throwsA(isA<Problem>()));
    }
    expect(api.writes, hasLength(1));
    expect(quote.createdId, isNull);
  });
  for (final scenario in ['grant', 'renamed', 'ownership changed']) {
    testWidgets('Creation group review · $scenario', (tester) async {
      final api = _Api();
      final quote = ResourceQuote(api, 'lab', 'networkips', {
        'product': {'id': 'addr', 'provider': 'fixture', 'category': 'ip'},
      }, api.pair);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: quote.accessOptions)),
      );
      await tester.tap(find.text('Add group access'));
      await tester.pumpAndSettle();
      expect(find.text('Not in project'), findsNothing);
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Read and write'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review'));
      await tester.pumpAndSettle();
      expect(find.text('Lab members · Read and write'), findsOneWidget);
      expect(api.writes, isEmpty);
      if (scenario == 'renamed') {
        api.groupName = 'New team';
        await expectLater(quote.create(() => true), throwsA(isA<Problem>()));
        expect(api.writes, isEmpty);
      } else if (scenario == 'ownership changed') {
        api.owner = 'other';
        await expectLater(
          quote.create(() => true),
          throwsA(predicate((e) => message(e!).contains('Resource created'))),
        );
        expect(api.writes.single.$1, 'networkips');
      } else {
        await quote.create(() => true);
        expect(api.writes.map((e) => e.$1), [
          'networkips',
          'networkips/updateAcl',
        ]);
        expect(api.writes.last.$3, {
          'id': '7',
          'deleted': [],
          'added': [
            {
              'entity': {
                'type': 'project_group',
                'projectId': 'lab',
                'group': 'a',
              },
              'permissions': ['READ', 'EDIT'],
            },
          ],
        });
      }
    });
  }
  test(
    'Quoted rate and support must still match at resource creation',
    () async {
      final api = _Api();
      final spec = {
        'product': {'id': 'addr', 'provider': 'fixture', 'category': 'ip'},
      };
      ResourceQuote quote() =>
          ResourceQuote(api, 'lab', 'networkips', spec, api.pair);
      final initial = quote();
      expect(initial.summary, contains('1.5 Credits per day'));
      api.pair['product']['price'] = 2300000;
      await expectLater(initial.create(() => true), throwsA(isA<Problem>()));
      final next = quote();
      api.pair['support']['enabled'] = false;
      await expectLater(next.create(() => true), throwsA(isA<Problem>()));
      expect(api.writes, isEmpty);
      api.pair['support']['enabled'] = true;
      await quote().create(() => true);
      expect(api.writes.single.$3.keys, ['product']);
    },
  );
  test('Cross-workspace moves revalidate rights on both sides and stop on scope loss', () async {
    final api = _Api();
    Future<void> move(bool Function() valid) async {
      final reviews = await FilePlan.prepare([
        FilePlan(
          api,
          from: 'from',
          to: 'to',
          source: '/1/a',
          target: '/2/a',
          move: true,
          active: valid,
        ),
      ]);
      await reviews.single.send(FileDecision.keepBoth);
    }

    api.revoked = true;
    await expectLater(move(() => true), throwsA(isA<Problem>()));
    api.revoked = false;
    api.reads.clear();
    await expectLater(
      move(() => api.reads.length < 3),
      throwsA(isA<Problem>()),
    );
    expect(api.writes, isEmpty);
    api.reads.clear();
    await move(() => true);
    expect(api.reads, ['from', 'to', 'to', 'to', 'from', 'to', 'to', 'to']);
    expect(api.writes.single.$1, 'files/move');
    expect(api.writes.single.$2, 'to');
    expect(api.writes.single.$3['conflictPolicy'], 'RENAME');
  });
}
