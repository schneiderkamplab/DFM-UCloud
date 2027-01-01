import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart' show Json, Problem;
import 'package:ucloud_app/scan_estimates.dart';
import 'package:ucloud_app/storage_scan.dart';

Json _folder(String path, {int? modified = 1, int count = 1}) => {
  'id': path,
  'status': {'type': 'DIRECTORY', 'modifiedAt': modified, 'fileCount': count},
};

Json _file(String path, int size) => {
  'id': path,
  'status': {'type': 'FILE', 'sizeInBytes': size},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test(
    'Refresh reuses only recent branches while full rescan reads every folder',
    () async {
      final store = ScanEstimates();
      final cutoff = DateTime.now().subtract(const Duration(minutes: 60));
      for (final child in ['fresh', 'expired']) {
        final id = '/d/$child';
        store.accept(
          id,
          {id: (bytes: 7, files: 1, folders: 1, trashBytes: null)},
          child == 'fresh'
              ? cutoff
              : cutoff.subtract(const Duration(milliseconds: 1)),
          run: ScanRun(ScanMode.full),
        );
      }
      for (final mode in ScanMode.values) {
        final reads = <String>[];
        final run = ScanRun(
          mode,
          cutoff: cutoff,
          fresh: (id) => store.fresh(id, cutoff) ? store[id]!.scan : null,
        );
        final sizes = await scanStorage(
          '/d',
          full: true,
          run: run,
          current: () => true,
          read: (id, next) async {
            reads.add(id);
            return {
              'items': id == '/d'
                  ? [
                      _folder('/d/fresh'),
                      _folder('/d/expired'),
                      _folder('/d/missing'),
                    ]
                  : [_file('$id/a', 2)],
            };
          },
        );
        expect(
          reads,
          unorderedEquals([
            '/d',
            '/d/expired',
            '/d/missing',
            if (mode == ScanMode.full) '/d/fresh',
          ]),
        );
        expect(sizes!['/d']!.bytes, mode == ScanMode.full ? 6 : 11);
      }
    },
  );
  test(
    'Only complete matching branches survive restart as reusable estimates',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      Future<ScanEstimates> load() async {
        final result = ScanEstimates();
        await result.restore('demo', 'tester', 'project', directory: dir);
        return result;
      }

      var store = await load();
      var time = DateTime.utc(2025);
      Future<List<String>> measure({
        int? modified = 1,
        int count = 1,
        bool deny = false,
      }) async {
        final reads = <String>[];
        final run = ScanRun(
          deny ? ScanMode.full : ScanMode.refresh,
          lookup: store.reuse,
        );
        StorageScan? partial;
        final totals = await scanStorage(
          '/drive',
          full: true,
          run: run,
          current: () => true,
          onIssue: (_, _) {},
          onPartial: (value) => partial = value,
          read: (path, next) async {
            reads.add(path);
            if (path == '/drive') {
              return {
                'items': [
                  _folder('/drive/a', modified: modified, count: count),
                ],
              };
            }
            if (deny) throw Problem('Denied');
            return {
              'items': [_file('/drive/a/f', 10)],
            };
          },
        );
        time = time.add(const Duration(seconds: 1));
        store.accept('/drive', totals!, time, partial: partial, run: run);
        return reads;
      }

      const both = ['/drive', '/drive/a'];
      expect(await measure(), both);
      final first = time;
      expect(await store.save(), isTrue);
      store = await load();
      expect(await measure(), ['/drive']);
      expect(store['/drive']!.estimated, isTrue);
      expect(await store.save(), isTrue);
      store = await load();
      expect(store['/drive']!.estimated, isTrue);
      expect(store['/drive']!.scan!.bytes, 10);
      expect(store['/drive']!.verified!.toUtc(), first);
      expect(await measure(), ['/drive']);
      expect(store['/drive/a']!.at.toUtc(), first);
      expect(await measure(count: 2), both);
      expect(await measure(modified: null), both);
      expect(await measure(), both);
      expect(store.fresh('/drive/a', first), isTrue);
      store.changed('/drive/a/deep/file');
      expect(await store.save(), isTrue);
      store = await load();
      expect(store.fresh('/drive/a', first), isFalse);
      expect(await measure(), both);
      expect(await measure(deny: true), both);
      expect(store.partial('/drive'), isNotNull);
      expect(await measure(), both);
      expect(store['/drive']!.verified, time);
    },
  );
  test('Recovery retains reused bytes exactly once and only retries failed branches', () async {
    ScanRecovery? saved;
    final first = ScanRun(
      ScanMode.refresh,
      lookup: (path, _) =>
          path == '/d/a' ? (bytes: 10, files: 1, children: []) : null,
    );
    await scanStorage(
      '/d',
      full: true,
      run: first,
      current: () => true,
      onIssue: (_, _) {},
      onRecovery: (value) => saved = value,
      read: (path, next) async {
        if (path == '/d') {
          return {
            'items': [_folder('/d/a'), _folder('/d/b')],
          };
        }
        throw Problem('Denied');
      },
    );
    final run = ScanRun(ScanMode.refresh);
    final reads = <String>[];
    final totals = await scanStorage(
      '/d',
      full: true,
      run: run,
      current: () => true,
      resume: ScanRecovery.fromJson(jsonDecode(jsonEncode(saved!))),
      read: (path, next) async {
        reads.add(path);
        return {
          'items': [_file('/d/b/f', 5)],
        };
      },
    );
    expect(reads, ['/d/b']);
    expect(totals!['/d']!.bytes, 15);
    expect(run.estimated, contains('/d'));
  });
  test('One persisted tree joins independent scans and checks through unchanged ancestors', () async {
    final folder = await Directory.systemTemp.createTemp();
    addTearDown(() => folder.delete(recursive: true));
    Future<ScanEstimates> load() async {
      final store = ScanEstimates();
      await store.restore('fixture', 'user', 'workspace', directory: folder);
      return store;
    }

    var store = await load();
    const root = '/d',
        a = '/d/group',
        leaf = '/d/group/nested',
        other = '/d/other';
    final reads = <String>[], checks = <String>[];
    var revision = 1;
    var now = DateTime.utc(2025);
    Json info(String path) =>
        _folder(path, modified: path == leaf ? revision : 1);
    Future<void> measure(
      String path, {
      ScanMode mode = ScanMode.refresh,
    }) async {
      reads.clear();
      checks.clear();
      final run = ScanRun(
        mode,
        lookup: store.reuse,
        inspect: (id) async {
          checks.add(id);
          return info(id);
        },
      );
      final totals = await scanStorage(
        path,
        full: true,
        run: run,
        current: () => true,
        read: (id, next) async {
          reads.add(id);
          return {
            'items': [
              if (id == root) ...[info(a), info(other)],
              if (id == a) ...[info(leaf), _file('$a/file', 5)],
              if (id == leaf) _file('$leaf/file', 10 * revision),
              if (id == other) _file('$other/file', 2),
            ],
          };
        },
      );
      now = now.add(const Duration(seconds: 1));
      expect(totals, contains(path));
      store.accept(path, totals!, now, run: run);
      expect(await store.save(), isTrue);
    }

    await measure(leaf);
    store = await load();
    await measure(root);
    expect(reads, unorderedEquals([root, a, other]));
    expect(store[root]!.bytes, 17);
    final raw = await folder
        .listSync(recursive: true)
        .whereType<File>()
        .single
        .readAsString();
    expect(raw, isNot(contains('nested')));
    store = await load();
    await measure(root);
    expect(checks, unorderedEquals([root, a, leaf, other]));
    expect(reads, isEmpty);
    revision++;
    await measure(root);
    expect(reads, [leaf]);
    expect(store[root]!.bytes, 27);
    revision++;
    await measure(leaf);
    store = await load();
    expect(store[root]!.bytes, 37);
    expect(store[a]!.bytes, 35);
    expect(store[root]!.estimated, isTrue);
    await measure(leaf);
    expect(reads, isEmpty);
    await measure(root, mode: ScanMode.full);
    expect(reads, unorderedEquals([root, a, leaf, other]));
    expect(store[root]!.estimated, isFalse);
  });
  for (final mode in [ScanMode.full, ScanMode.refresh]) {
    test(
      'Cancelled $mode saves only complete listings, including parents, for later incremental',
      () async {
        final dir = await Directory.systemTemp.createTemp();
        addTearDown(() => dir.delete(recursive: true));
        Future<ScanEstimates> load() async {
          final store = ScanEstimates();
          await store.restore('fixture', 'account', 'project', directory: dir);
          return store;
        }

        var store = await load();
        final checkpoint = ScanRecovery();
        var cancelled = false;
        final reads = <String>[];
        Future<Json> read(String path, String? page) async {
          reads.add('$path:${page ?? "first"}');
          if (path == '/d') {
            return {
              'items': [_file('/d/f', 1), _folder('/d/b'), _folder('/d/a')],
            };
          }
          if (path == '/d/b' && page == null) {
            return {
              'items': [_file('/d/b/f', 2)],
              'next': '2',
            };
          }
          if (path == '/d/b') {
            return {
              'items': [_file('/d/b/g', 4)],
            };
          }
          return {
            'items': [_file('/d/a/f', 8)],
          };
        }

        ScanRun run(ScanMode value) => ScanRun(
          value,
          inspect: (id) async => _folder(id),
          lookup: store.reuse,
        );
        final result = await scanStorage(
          '/d',
          full: true,
          run: run(mode),
          current: () => !cancelled,
          concurrency: 1,
          checkpoint: checkpoint,
          onRecovery: (_) {},
          read: (path, page) async {
            final data = await read(path, page);
            if (page != null) cancelled = true;
            return data;
          },
        );
        expect(result, isNull);
        final restored = ScanRecovery.fromJson(
          jsonDecode(jsonEncode(checkpoint)),
        );
        expect(store.retain('/d', restored), 2);
        expect(store['/d'], isNull);
        expect(await store.save(), isTrue);
        store = await load();
        Future<void> check(ScanMode mode) async {
          reads.clear();
          final totals = await scanStorage(
            '/d',
            full: true,
            run: run(mode),
            current: () => true,
            read: read,
          );
          expect(totals!['/d']!.bytes, 15);
        }

        await check(ScanMode.refresh);
        expect(reads, ['/d/b:first', '/d/b:2']);
        await check(ScanMode.full);
        expect(reads, hasLength(4));
        store.discardMeasurements();
        expect(await store.save(), isTrue);
        store = await load();
        await check(ScanMode.refresh);
        expect(reads, hasLength(4));
      },
    );
  }
}
