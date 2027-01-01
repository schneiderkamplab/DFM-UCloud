import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart' show Json, TemporaryFailure, Problem;
import 'package:ucloud_app/storage_scan.dart';
import 'package:ucloud_app/scan_estimates.dart';

StorageScan total(int size) =>
    (bytes: size, files: 1, folders: 1, trashBytes: null);
Json observation(int stamp, int bytes, {String path = '/1'}) => {
  'lastUpdatedAt': stamp,
  'complete': true,
  'entries': [
    {'path': path, 'type': 'DIRECTORY', 'sizeInBytes': bytes},
  ],
};

void main() {
  test('Persist matching drive roots and partial readings without duplicating descendants', () async {
    final folder = await Directory.systemTemp.createTemp('usage-coverage-');
    addTearDown(() => folder.delete(recursive: true));
    Future<ScanEstimates> reopen() async {
      final store = ScanEstimates();
      await store.restore('demo', 'tester', 'project', directory: folder);
      return store;
    }

    final store = await reopen();
    final initial = DateTime.utc(2025);
    store.rememberDrives(
      [
        for (final id in ['1', '2', '3', '4', '5', '6'])
          {
            'id': id,
            'owner': {'project': id == '5' ? 'other' : 'project'},
            'specification': {
              'product': {
                'provider': id == '3' ? 'other' : 'north',
                'category': id == '4' ? 'archive' : 'disk',
              },
            },
          },
      ],
      project: 'project',
      account: 'tester',
    );
    store.accept('/1', {'/1': total(100), '/1/sub': total(80)}, initial);
    for (final id in ['2', '3', '4', '5']) {
      store.accept('/$id', {'/$id': total(200)}, initial);
    }
    final later = initial.add(const Duration(hours: 1));
    store.accept('/1', {'/1/sub': total(30)}, later, partial: total(30));
    store.accept('/6', {}, later, partial: total(40));
    expect(await store.save(), isTrue);
    final restored = await reopen();
    final result = restored.coverage('north', 'disk');
    expect((result.known, result.measured, result.bytes), (3, 2, 300));
    expect((result.incomplete, result.partialBytes), (2, 70));
    expect(restored['/1/sub']?.bytes, 30);
    expect(restored['/6'], isNull);
    expect(restored.coverage('other', 'disk').bytes, 200);
    expect(restored.coverage('north', 'archive').bytes, 200);
    expect(
      restored.reconcile(
        '/1',
        observation(later.millisecondsSinceEpoch + 1, 60),
      ),
      isTrue,
    );
    expect(
      restored.reconcile(
        '/6',
        observation(later.millisecondsSinceEpoch - 1, 999, path: '/6'),
      ),
      isFalse,
    );
    expect(
      restored.reconcile(
        '/6',
        observation(later.millisecondsSinceEpoch + 1, 45, path: '/6'),
      ),
      isTrue,
    );
    expect(restored.partial('/6'), isNull);
    restored.accept('/6', {
      '/6': total(50),
    }, later.add(const Duration(minutes: 1)));
    final updated = restored.coverage('north', 'disk');
    expect((updated.measured, updated.bytes, updated.incomplete), (3, 310, 0));
    final data = await folder
        .listSync(recursive: true)
        .whereType<File>()
        .single
        .readAsString();
    expect(data, isNot(contains('north')));
    expect(data, isNot(contains('/1/sub')));
  });

  test('One transient failure retries only the interrupted page', () async {
    final reads = <String?>[];
    final result = await scanStorage(
      '/x',
      full: true,
      current: () => true,
      read: (dir, next) async {
        reads.add(next);
        if (reads.length == 2) throw TemporaryFailure('fixture');
        return {
          'items': [
            {
              'id': '/x/f${reads.length}',
              'status': {'type': 'FILE', 'sizeInBytes': 20},
            },
          ],
          if (next == null) 'next': 'cursor',
        };
      },
    );
    expect(reads, [null, 'cursor', 'cursor']);
    expect(result?['/x']?.bytes, 40);
  });

  test('Missing file sizes, repeated pages and denied folders preserve complete siblings', () async {
    final issues = <String, String>{};
    StorageScan? partial;
    final result = await scanStorage(
      '/x',
      full: true,
      current: () => true,
      onIssue: (path, why) => issues[path] = why,
      onPartial: (value) => partial = value,
      read: (dir, next) async {
        if (dir == '/x') {
          return {
            'items': [
              for (final name in ['broken', 'denied', 'good'])
                {
                  'id': '/x/$name',
                  'status': {'type': 'DIRECTORY'},
                },
              {
                'id': '/x/missing',
                'status': {'type': 'FILE'},
              },
            ],
          };
        }
        if (dir == '/x/denied') {
          throw Problem('Access denied for this workspace.');
        }
        return {
          'items': [
            if (next == null)
              {
                'id': '$dir/a',
                'status': {'type': 'FILE', 'sizeInBytes': 15},
              },
          ],
          if (dir == '/x/broken') 'next': 'stuck',
        };
      },
    );
    expect(result!.keys, ['/x/good']);
    expect(partial?.bytes, 30);
    expect(issues, {
      '/x/missing': 'Size unavailable',
      '/x/denied': 'Access denied',
      '/x/broken': 'Incomplete pagination',
    });
  });

  for (final limit in [1, 4, 8, 16]) {
    test('At most $limit reads overlap and pages stay ordered', () async {
      final gate = Completer<void>();
      final busy = <String>{};
      var peak = 0, finished = 0;
      final result = await scanStorage(
        '/1',
        full: true,
        concurrency: limit,
        current: () => true,
        read: (dir, next) async {
          if (dir == '/1') {
            return {
              'items': <Json>[
                for (var i = 1; i <= 16; i++)
                  {
                    'id': '/1/$i',
                    'status': {
                      'type': 'DIRECTORY',
                      if (i == 1) 'icon': 'DIRECTORY_TRASH',
                    },
                  },
              ],
            };
          }
          expect(busy.add(dir), isTrue);
          if (busy.length > peak) peak = busy.length;
          if (limit > 1 && dir == '/1/16' && next == null) await gate.future;
          await Future<void>.delayed(Duration.zero);
          busy.remove(dir);
          if (next != null) {
            expect(next, 'more');
            if (++finished == 15) gate.complete();
          }
          return {
            'items': [
              {
                'id': '$dir/${next ?? "first"}',
                'status': {
                  'type': 'FILE',
                  'sizeInBytes': next == null ? 10 : 1,
                },
              },
            ],
            if (next == null) 'next': 'more',
          };
        },
      ).timeout(const Duration(seconds: 5));
      expect(peak, limit);
      expect(finished, 16);
      expect(result?['/1'], (
        bytes: 176,
        files: 32,
        folders: 17,
        trashBytes: 11,
      ));
      expect(result, hasLength(17));
    });
  }
  test('Cancellation drains outstanding reads without starting more or publishing partial totals', () async {
    final gate = Completer<void>();
    var keep = true, reads = 0;
    final result = await scanStorage(
      '/1',
      full: true,
      current: () => keep,
      read: (dir, next) async {
        if (dir == '/1') {
          return {
            'items': <Json>[
              for (var i = 1; i <= 20; i++)
                {
                  'id': '/1/$i',
                  'status': {'type': 'DIRECTORY'},
                },
            ],
          };
        }
        if (++reads == 4) {
          keep = false;
          gate.complete();
        }
        await gate.future;
        return {'items': <Json>[], 'next': 'more'};
      },
    ).timeout(const Duration(seconds: 5));
    expect(reads, 4);
    expect(result, isNull);
  });

  test('all 12001 totals survive restart, isolated by account, origin and workspace', () async {
    final folder = await Directory.systemTemp.createTemp('usage-fixture-');
    addTearDown(() => folder.delete(recursive: true));
    Future<ScanEstimates> reopen({
      String account = 'fixture',
      String? scope = 'lab',
      String origin = 'demo',
    }) async {
      final store = ScanEstimates();
      await store.restore(origin, account, scope, directory: folder);
      return store;
    }

    const n = 12000;
    final totals = await scanStorage(
      '/1',
      full: true,
      current: () => true,
      read: (dir, next) async {
        if (dir == '/1') {
          return {
            'items': <Json>[
              for (var i = 1; i <= n; i++)
                {
                  'id': '/1/sample-folder-$i',
                  'status': {
                    'type': 'DIRECTORY',
                    'sizeIncludingChildrenInBytes': 0,
                  },
                },
            ],
          };
        }
        final size = int.parse(dir.split('-').last);
        return {
          'items': <Json>[
            {
              'id': '$dir/a',
              'status': {'type': 'FILE', 'sizeInBytes': size},
            },
          ],
        };
      },
    );
    expect(totals, hasLength(n + 1));
    final store = await reopen();
    store.accept('/1', totals!, DateTime.utc(2025));
    expect(await store.save(), isTrue);
    final restored = await reopen();
    expect(restored['/1']!.bytes, n * (n + 1) ~/ 2);
    for (var i = 1; i <= n; i++) {
      expect(restored['/1/sample-folder-$i']?.bytes, i);
    }
    expect((await reopen(account: 'other'))['/1'], isNull);
    expect((await reopen(scope: null))['/1'], isNull);
    expect((await reopen(origin: 'other'))['/1'], isNull);
    final file = folder.listSync(recursive: true).whereType<File>().single;
    expect(await file.readAsString(), isNot(contains('sample-folder')));
    restored.forget('/1');
    expect(await restored.save(), isTrue);
    expect((await reopen())['/1/sample-folder-1'], isNull);
  });

  test('only newer evidence for the same folder can take priority', () {
    final store = ScanEstimates();
    final at = DateTime.utc(2025);
    final ms = at.millisecondsSinceEpoch;
    store.accept('/1', {'/1': total(100), '/1/sub': total(70)}, at);
    for (final event in <Json>[
      observation(ms, 900),
      observation(ms - 1, 900),
      observation(ms + 1, 900, path: '/10'),
      observation(ms + 1, 900)..remove('lastUpdatedAt'),
      observation(ms + 1, 900)..['indexing'] = true,
      observation(ms + 1, 900)..['complete'] = false,
      observation(ms + 1, -1),
      observation(ms + 1, 900)..['lastUpdatedAt'] = null,
    ]) {
      expect(store.reconcile('/1', event), isFalse);
      expect(store['/1']?.bytes, 100);
    }
    expect(store.reconcile('/1', observation(ms + 20, 0)), isTrue);
    expect(store['/1']?.scan, isNull);
    expect(store['/1/sub']?.bytes, 70);
    store.accept('/1', {'/1': total(50)}, at);
    expect(store['/1']?.bytes, 0);
    store.accept('/1/sub', {
      '/1/sub': total(42),
    }, at.add(const Duration(seconds: 1)));
    expect(store['/1/sub']?.bytes, 42);
    expect(store['/1']?.bytes, 0);
    store.accept('/1', {
      '/1': total(57),
      '/1/sub': total(39),
    }, at.add(const Duration(seconds: 2)));
    expect(store['/1']?.bytes, 57);
    expect(store['/1/sub']?.bytes, 39);
  });
}
