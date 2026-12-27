import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/availability.dart';

Json product(String provider) => {
  'name': 'b200-2',
  'category': {'provider': provider, 'name': 'B200'},
  'cpu': 96,
  'gpu': 2,
  'gpuModel': 'NVIDIA B200',
  'memoryInGigs': 576,
};
Json queued(String id, int created, int count, {String provider = 'a'}) => {
  'id': id,
  'createdAt': created,
  'specification': {
    'product': {'provider': provider, 'category': 'B200', 'id': 'b200-2'},
    'replicas': count,
  },
  'status': {'state': 'IN_QUEUE', 'resolvedProduct': product(provider)},
};

class AvailabilityApi extends Preview {
  bool fail = false;
  int reads = 0;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    expect(project, 'lab');
    expect(body, isNull);
    if (fail) throw Problem('Offline');
    if (path == 'jobs/browse') {
      expect(query['filterState'], 'IN_QUEUE');
      return {
        'items': [queued('1', 1, 2), queued('2', 2, 1)],
      };
    }
    expect(path, 'jobs/retrieveProducts');
    expect(query['providers'], 'a,b,c');
    reads++;
    return {
      'productsByProvider': {
        for (final provider in ['a', 'b', 'c'])
          provider: [
            {
              'product': product(provider),
              'support': {
                'queueStatus': provider == 'a' ? 'BUSY' : 'AVAILABLE',
                if (provider == 'c')
                  'maintenance': {'availability': 'NO_SERVICE'},
              },
            },
          ],
      },
    };
  }
}

void main() {
  test('Earlier visible requests exclude self, ties, different sizes, providers and duplicates', () {
    final current = queued('current', 100, 2);
    final jobs = [
      current,
      queued('1', 99, 2),
      queued('1', 99, 2),
      queued('2', 100, 2),
      queued('3', 101, 2),
      queued('4', 90, 1),
      queued('5', 20, 2, provider: 'b'),
      queued('6', 50, 2)..['status'] = {'state': 'RUNNING'},
    ];
    final key = queuedMachine(current);
    final depth = QueueDepth.count(jobs, key, 2, current: current)!;
    expect(depth.sameMachine, 4);
    expect(depth.sameSize, 3);
    expect(depth.earlier, 1);
    expect(queuedHardware(current), contains('4 GPUs'));
    jobs[1].remove('createdAt');
    expect(QueueDepth.count(jobs, key, 2, current: current)!.earlier, isNull);
    jobs[1].remove('specification');
    expect(QueueDepth.count(jobs, key, 2, current: current), isNull);
  });
  test(
    'Provider-specific queue status, maintenance, MIG and large requests',
    () async {
      final statuses = await MachineStatus.fetch(AvailabilityApi(), 'lab', [
        for (final id in ['a', 'b', 'c']) product(id),
      ]);
      expect(
        statuses[machineKey(product('c'))]!.capacity,
        Capacity.maintenance,
      );
      expect(
        statuses[machineKey(product('b'))]!.guidance(3),
        contains('cannot confirm'),
      );
      expect(
        const MachineStatus(Capacity.full).guidance(1),
        contains('Expect to queue'),
      );
      expect(
        hardware(
          product('a')..['fraction'] = {'numerator': 1, 'denominator': 7},
          2,
        ),
        contains('4 MIG slices'),
      );
    },
  );
  testWidgets(
    'Node edits update queue and totals. Failed refresh clears old results.',
    (t) async {
      final api = AvailabilityApi();
      final products = [
        for (final id in ['a', 'b', 'c']) product(id),
      ];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MachinePicker(
                api: api,
                project: 'lab',
                products: products,
                selected: products.first,
                replicas: '1',
                onNodes: (_) {},
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.textContaining('Queue details'));
      await t.pumpAndSettle();
      expect(find.textContaining('Few machines'), findsOneWidget);
      await t.enterText(find.byType(TextFormField), '2');
      await t.pumpAndSettle();
      expect(find.textContaining('4 GPUs'), findsOneWidget);
      expect(find.textContaining('192 vCPUs'), findsOneWidget);
      expect(find.textContaining('1152 GB RAM'), findsOneWidget);
      expect(find.textContaining('likely to queue'), findsOneWidget);
      expect(find.textContaining('1 requesting 2 nodes'), findsOneWidget);
      await t.pump(const Duration(minutes: 1));
      await t.pumpAndSettle();
      expect(api.reads, 2);
      api.fail = true;
      await t.tap(find.byTooltip('Refresh availability'));
      await t.pumpAndSettle();
      expect(find.textContaining('likely to queue'), findsNothing);
      expect(find.textContaining('Queue count unavailable'), findsOneWidget);
      expect(find.text('Availability check failed'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
}
