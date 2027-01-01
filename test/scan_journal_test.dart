import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:ucloud_app/main.dart' show Home;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ucloud_app/cloud.dart' show Json, Problem, Preview;
import 'package:ucloud_app/scan_journal.dart';
import 'package:ucloud_app/storage_rescans.dart';

class _MemoryJournal extends ScanJournal {
  _MemoryJournal() : super('fixture', 'user');
  Json? data;
  @override
  Future<Json?> load() async => data;
  @override
  Future<void> save(Json? snapshot) async {
    data = jsonDecode(jsonEncode(snapshot)) as Json?;
  }
}

class _Fixture {
  final reads = <String>[];
  final results = <String, int>{};
  final waiting = Completer<void>();
  Completer<Json>? block;
  bool deny = false;
  final kept = <String>[];
  static const spaces = {'lab': 'Lab'};
  ScanRequest request(
    Map<String?, String> spaces, {
    Map<String, String>? target,
    bool members = false,
  }) => ScanRequest(
    spaces: spaces,
    members: members,
    target: target?.entries.single,
    allowed: spaces.containsKey,
    retain: (_, path, recovery) async {
      kept.addAll(recovery.measured.map((v) => v.$1));
      return kept.length;
    },
    roots: (_, _) async => target ?? {'/1': 'First', '/2': 'Second'},
    read: (id, path, next, size) async {
      reads.add(path);
      if (path == '/2/private-folder') {
        if (deny) throw Problem('Denied');
        if (block != null) {
          waiting.complete();
          return block!.future;
        }
      }
      return {
        'items': [
          if (path == '/2') ...[
            {
              'id': '/2/private-folder',
              'status': {'type': 'DIRECTORY', 'modifiedAt': 1},
            },
            {
              'id': '/2/ok',
              'status': {'type': 'DIRECTORY', 'modifiedAt': 1},
            },
          ],
          {
            'id': '$path/file',
            'status': {'type': 'FILE', 'sizeInBytes': 3},
          },
        ],
      };
    },
    publish: (_, path, totals, partial, _, _) async {
      results[path] = (totals[path] ?? partial!).bytes;
      return true;
    },
  );
}

Future<void> finish(StorageRescans scans) async {
  if (scans.running) {
    final done = Completer<void>();
    void check() {
      if (!scans.running && !done.isCompleted) done.complete();
    }

    scans.addListener(check);
    await done.future.timeout(const Duration(seconds: 5));
    scans.removeListener(check);
  }
  await scans.checkpoint();
  expect(scans.saveFailed, isFalse);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  ScanJournal journal([String user = 'alex']) =>
      ScanJournal('https://fixture.invalid', user, directory: dir);
  Future<StorageRescans> load(_Fixture f) async {
    final scans = StorageRescans(demo: false);
    await scans.restore(journal(), _Fixture.spaces, f.request);
    return scans;
  }

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({'storage.scan.concurrency': 1});
    dir = await Directory.systemTemp.createTemp('scan-resume-');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });

  for (final target in TargetPlatform.values.where(
    (v) => v != TargetPlatform.fuchsia,
  )) {
    testWidgets(
      'Restored queue waits for Resume and offers retry after relaunch $target',
      (t) async {
        await t.binding.setSurfaceSize(const Size(360, 720));
        addTearDown(() => t.binding.setSurfaceSize(null));
        final journal = _MemoryJournal();
        final first = _Fixture()..block = Completer<Json>();
        final controller = StorageRescans(demo: true);
        await controller.restore(journal, _Fixture.spaces, first.request);
        controller.enqueue(first.request(_Fixture.spaces));
        await t.pump();
        expect(first.waiting.isCompleted, true);
        controller.dispose();
        first.block!.complete({'items': []});
        await t.pump();
        Future<void> reopen(_Fixture fixture) async {
          await t.pumpWidget(MaterialApp(home: Home(Preview(), () {})));
          await t.pumpAndSettle();
          final dynamic home = t.state(find.byType(Home));
          final StorageRescans scans = home.rescans;
          await scans.restore(journal, _Fixture.spaces, fixture.request);
          await t.pumpAndSettle();
          expect(fixture.reads, isEmpty);
        }

        final second = _Fixture()..deny = true;
        await reopen(second);
        await t.tap(find.text('Resume'));
        await t.pumpAndSettle();
        expect(second.reads, ['/2/private-folder']);
        expect(find.text('Issues (1)'), findsOneWidget);
        await t.pumpWidget(const SizedBox());
        final last = _Fixture();
        await reopen(last);
        await t.tap(find.text('Issues (1)'));
        await t.pumpAndSettle();
        await t.tap(find.text('Retry failed folders'));
        await t.pumpAndSettle();
        expect(last.reads, ['/2/private-folder']);
        expect(find.text('Scan complete'), findsOneWidget);
        expect(journal.data, isNull);
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(target),
    );
  }

  test('Restart pauses the queue, skips finished drives and reuses listed branches', () async {
    final first = _Fixture()..block = Completer<Json>();
    final a = await load(first);
    a.enqueue(first.request(_Fixture.spaces));
    await first.waiting.future;
    a.enqueue(first.request(_Fixture.spaces, target: {'/3': 'Queued'}));
    await a.checkpoint();
    expect(a.saveFailed, isFalse);
    expect(first.results, {'/1': 3});
    a.dispose();
    first.block!.complete({'items': []});
    final second = _Fixture();
    final b = await load(second);
    expect(second.reads, isEmpty);
    expect(b.paused, isTrue, reason: b.title);
    expect(b.detail, contains('2 folders saved'));
    b.resume();
    await finish(b);
    expect(second.reads, ['/2/private-folder', '/3']);
    expect(second.results, {'/2': 9, '/3': 3});
    expect(b.completed, 3);
    expect(await journal().load(), isNull);
    b.dispose();
  });

  test('After restart only the failed listing is retried and saved paths stay private', () async {
    final first = _Fixture()..deny = true;
    final a = await load(first);
    a.enqueue(first.request(_Fixture.spaces));
    await finish(a);
    expect(a.failedFolders, 1);
    a.dispose();
    expect(await journal('someone-else').load(), isNull);
    final file = dir.listSync(recursive: true).whereType<File>().single;
    expect(
      latin1.decode(await file.readAsBytes()),
      isNot(contains('private-folder')),
    );
    final second = _Fixture();
    final b = await load(second);
    expect(b.failedFolders, 1, reason: b.title);
    expect(b.issues.single, contains('Access denied'));
    expect(second.reads, isEmpty);
    b.retryFailed();
    await finish(b);
    expect(second.reads, ['/2/private-folder']);
    expect(second.results, {'/2': 9});
    expect(b.completed, 2);
    expect(b.failedFolders, 0);
    b.dispose();
  });

  test('A paused scan survives restart and can be cancelled without resuming or losing finished siblings', () async {
    final first = _Fixture()..block = Completer<Json>();
    final initial = await load(first);
    initial.enqueue(first.request(_Fixture.spaces));
    await first.waiting.future;
    initial.pause();
    first.block!.complete({'items': []});
    await finish(initial);
    expect(initial.paused, isTrue);
    initial.dispose();
    final second = _Fixture();
    final restored = await load(second);
    expect(restored.paused, isTrue);
    restored.cancel();
    await finish(restored);
    expect(second.kept, ['/2/ok']);
    expect(second.reads, isEmpty);
    expect(await journal().load(), isNull);
    restored.dispose();
  });

  test('Cancelled scans stay cancelled and unreadable snapshots do not start reads', () async {
    final first = _Fixture()..block = Completer<Json>();
    final a = await load(first);
    a.enqueue(first.request(_Fixture.spaces));
    await first.waiting.future;
    await a.checkpoint();
    final file = dir.listSync(recursive: true).whereType<File>().single;
    final bytes = await file.readAsBytes();
    a.cancel();
    first.block!.complete({'items': []});
    await finish(a);
    expect(first.kept, ['/2/ok']);
    a.dispose();
    expect(await journal().load(), isNull);
    bytes[0] ^= 1;
    await file.writeAsBytes(bytes);
    final second = _Fixture();
    final b = await load(second);
    expect(b.title, contains('Could not restore'));
    expect(second.reads, isEmpty);
    b.dismiss();
    await b.checkpoint();
    expect(await journal().load(), isNull);
    b.dispose();
  });
}
