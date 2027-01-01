import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ucloud_app/cloud.dart' show Json, Problem, TemporaryFailure;
import 'package:ucloud_app/scan_journal.dart';
import 'package:ucloud_app/scan_reader.dart';
import 'package:ucloud_app/storage_rescans.dart';
import 'package:ucloud_app/storage_scan.dart';

class _Journal extends ScanJournal {
  _Journal() : super('demo', 'tester');
  Json? data;
  @override
  Future<Json?> load() async => data;
  @override
  Future<void> save(Json? snapshot) async {
    data = jsonDecode(jsonEncode(snapshot)) as Json?;
  }
}

class _Gateway {
  final reads = <(String, int)>[];
  bool online = false;
  bool denied = true;
  final totals = <int>[];
  static const spaces = {'p': 'Demo'};
  ScanRequest request(
    Map<String?, String> spaces, {
    Map<String, String>? target,
    bool members = false,
  }) => ScanRequest(
    spaces: spaces,
    members: members,
    target: target?.entries.single,
    allowed: spaces.containsKey,
    roots: (_, _) async => target ?? {'/1': 'Drive'},
    read: (_, path, next, size) async {
      reads.add((path, size));
      if (path == '/1/blocked' && denied) {
        throw Problem('Denied', statusCode: 403);
      }
      if (path == '/1/busy' && !online) {
        throw TemporaryFailure('untrusted', statusCode: 502);
      }
      return {
        'items': [
          if (path == '/1')
            for (final name in ['healthy', 'busy', 'blocked'])
              {
                'id': '/1/$name',
                'status': {'type': 'DIRECTORY'},
              },
          {
            'id': '$path/file',
            'status': {'type': 'FILE', 'sizeInBytes': 3},
          },
        ],
      };
    },
    publish: (_, path, values, partial, _, _) async {
      totals.add((values[path] ?? partial!).bytes);
      return true;
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'Gateway failures shrink pages, keep healthy work, persist and resume with the original delay',
    (t) async {
      final journal = _Journal();
      final api = _Gateway();
      Future<StorageRescans> load() async {
        final scans = StorageRescans(demo: true, now: t.binding.clock.now);
        await scans.restore(journal, _Gateway.spaces, api.request);
        return scans;
      }

      final first = await load();
      first.enqueue(api.request(_Gateway.spaces));
      await t.pump();
      await t.pump(const Duration(seconds: 7));
      expect(first.failedFolders, 2);
      expect(api.reads.where((e) => e.$1 == '/1/busy').map((e) => e.$2), [
        1000,
        500,
        250,
        100,
      ]);
      expect(api.totals, [6]);
      expect(first.nextRetry!.difference(t.binding.clock.now()).inSeconds, 30);
      expect(first.fallbackTargets.keys, [('p', '/1')]);
      await first.checkpoint();
      first.dispose();
      api.reads.clear();
      api.online = true;
      await t.pump(const Duration(seconds: 12));
      final next = await load();
      expect(next.retriesPaused, isTrue);
      expect(next.nextRetry!.difference(t.binding.clock.now()).inSeconds, 18);
      next.setRetryPaused(false);
      await t.pump(const Duration(seconds: 17));
      expect(api.reads, isEmpty);
      await t.pump(const Duration(seconds: 1));
      expect(api.reads, [('/1/busy', 50)]);
      expect(api.totals, [6, 9]);
      expect(next.failedFolders, 1);
      expect(next.issues.single, contains('403'));
      expect(next.fallbackTargets, isEmpty);
      expect(next.nextRetry, isNull);
      api.denied = false;
      next.retryFailed();
      await t.pump();
      expect(api.totals, [6, 9, 12]);
      expect(next.failedFolders, 0);
      expect(journal.data, isNull);
      next.dispose();
    },
  );

  testWidgets(
    'Delayed retries stop at three waves. Dismissal cancels future reads',
    (t) async {
      final api = _Gateway()..denied = false;
      final scans = StorageRescans(demo: true, now: t.binding.clock.now);
      scans.enqueue(api.request(_Gateway.spaces));
      await t.pump();
      await t.pump(const Duration(seconds: 7));
      for (final delay in [30, 120, 600]) {
        expect(
          scans.nextRetry!.difference(t.binding.clock.now()).inSeconds,
          delay,
        );
        await t.pump(Duration(seconds: delay + 7));
      }
      expect(scans.nextRetry, isNull);
      expect(scans.failedFolders, 1);
      expect(api.reads.where((e) => e.$1 == '/1/busy'), hasLength(16));
      scans.retryFailed();
      await t.pump();
      await t.pump(const Duration(seconds: 7));
      expect(scans.nextRetry, isNotNull);
      scans.dismiss();
      api.reads.clear();
      await t.pump(const Duration(hours: 1));
      expect(api.reads, isEmpty);
      scans.dispose();
    },
  );

  test(
    'An opaque continuation keeps its page size until a new traversal',
    () async {
      final pages = ScanPages(1000, {});
      final sizes = <int>[];
      await scanStorage(
        '/d',
        full: true,
        current: () => true,
        pages: pages,
        pause: (_) async {},
        onIssue: (_, _) {},
        read: (p, c) async {
          sizes.add(pages.size(p));
          if (c == null) return {'items': [], 'next': 'opaque'};
          throw TemporaryFailure('private', statusCode: 504);
        },
      );
      expect(sizes, List.filled(5, 1000));
      expect(pages.size('/d'), 500);
      expect(pages.transient, {'/d'});
    },
  );

  testWidgets(
    'Three independent failures cool only their provider and recover gradually',
    (t) async {
      final health = ScanHealth();
      final now = t.binding.clock.now;
      for (final path in ['/a', '/b', '/c']) {
        health.failed(path, now(), 8, true);
      }
      expect(health.limit(8), 1);
      expect(ScanHealth().limit(8), 8);
      var reads = 0;
      final reader = ScanReader(
        8,
        () => true,
        (_, _) async {
          reads++;
          return {'items': []};
        },
        Future<void>.delayed,
        null,
        health: health,
        now: now,
      );
      final probe = reader.page('/d', null, fail);
      await t.pump(const Duration(seconds: 29));
      expect(reads, 0);
      await t.pump(const Duration(seconds: 1));
      await probe;
      expect(reads, 1);
      for (var i = 0; i < 11; i++) {
        await reader.page('/d', null, fail);
      }
      expect(health.limit(8), 2);
      for (var i = 0; i < 100; i++) {
        await reader.page('/d', null, fail);
      }
      expect(health.limit(8), 8);
    },
  );
}
