import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart' show Json;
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
  test('Four reads overlap, pages stay ordered and a slow sibling does not stall the queue', () async {
    final gate = Completer<void>();
    final busy = <String>{};
    var peak = 0, finished = 0;
    final result = await scanStorage(
      '/1',
      full: true,
      current: () => true,
      read: (dir, next) async {
        if (dir == '/1') {
          return {
            'items': <Json>[
              for (var i = 1; i <= 10; i++)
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
        if (dir == '/1/10' && next == null) await gate.future;
        await Future<void>.delayed(Duration.zero);
        busy.remove(dir);
        if (next != null) {
          expect(next, 'more');
          if (++finished == 9) gate.complete();
        }
        return {
          'items': [
            {
              'id': '$dir/${next ?? "first"}',
              'status': {'type': 'FILE', 'sizeInBytes': next == null ? 10 : 1},
            },
          ],
          if (next == null) 'next': 'more',
        };
      },
    ).timeout(const Duration(seconds: 5));
    expect(peak, 4);
    expect(finished, 10);
    expect(result?['/1'], (bytes: 110, files: 20, folders: 11, trashBytes: 11));
    expect(result, hasLength(11));
  });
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
