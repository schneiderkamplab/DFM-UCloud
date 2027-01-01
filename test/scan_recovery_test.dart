import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart' show Json, Problem, TemporaryFailure;
import 'package:ucloud_app/scan_reader.dart';
import 'package:ucloud_app/storage_scan.dart';

Json folder(String id) => {
  'id': id,
  'status': {'type': 'DIRECTORY'},
};
Json file(String id, int size) => {
  'id': id,
  'status': {'type': 'FILE', 'sizeInBytes': size},
};

void main() {
  test('Only safe HTTP and transport reasons are shown', () {
    expect(
      scanError(Problem('private', statusCode: 403)),
      'HTTP 403 · Access denied',
    );
    expect(
      scanError(TemporaryFailure('private', statusCode: 504)),
      contains('Gateway timeout'),
    );
    expect(
      scanError(TimeoutException('private', const Duration(seconds: 25))),
      contains('25 s'),
    );
    expect(
      scanError(const SocketException('private')),
      'Network connection failed',
    );
    expect(scanError(const HttpException('private')), 'Connection interrupted');
    expect(scanError(Problem('private')), isNot(contains('private')));
  });

  test('Rate limits progressively reduce parallelism and subsequent pages respect the reduced limit', () async {
    final delays = <int>[], reports = <String>[];
    var attempts = 0, busy = 0, peak = 0;
    final result = await scanStorage(
      '/x',
      full: true,
      concurrency: 8,
      current: () => true,
      pause: (d) async => delays.add(d.inSeconds),
      onRetry: reports.add,
      read: (path, next) async {
        if (path == '/x') {
          if (++attempts <= 3) {
            throw TemporaryFailure('sensitive', statusCode: 429);
          }
          return {
            'items': [for (var i = 0; i < 8; i++) folder('/x/$i')],
          };
        }
        busy++;
        if (busy > peak) peak = busy;
        await Future<void>.delayed(Duration.zero);
        busy--;
        return {
          'items': [file('$path/item', 1)],
        };
      },
    );
    expect(peak, 1);
    expect(delays, [1, 2, 4]);
    expect(reports.map((e) => e.split(' ').last), ['4', '2', '1']);
    expect(reports, everyElement(contains('HTTP 429')));
    expect(result?['/x']?.bytes, 8);
  });

  test('Failed page restarts only its directory, reuses child and Trash and replaces partial counts', () async {
    ScanRecovery? retry;
    StorageScan? partial;
    final reads = <String>[], issues = <String>[];
    var pass = 0;
    Future<Map<String, StorageScan>?> run() => scanStorage(
      '/r',
      full: true,
      current: () => true,
      resume: retry,
      onRecovery: (v) => retry = v,
      onPartial: (v) => partial = v,
      pause: (_) async {},
      onIssue: (p, r) => issues.add('$p $r'),
      read: (path, next) async {
        reads.add(path);
        if (path == '/r') {
          return {
            'items': [
              folder('/r/a'),
              folder('/r/t')..['status']['icon'] = 'DIRECTORY_TRASH',
              file('/r/f', 1),
            ],
          };
        }
        if (path == '/r/a') {
          if (next == null) {
            return {
              'items': [file('/r/a/f', pass == 0 ? 2 : 10), folder('/r/a/sub')],
              'next': 'more',
            };
          }
          if (pass < 2) throw TemporaryFailure('sensitive', statusCode: 503);
          return {
            'items': [file('/r/a/g', 3), folder('/r/a/new')],
          };
        }
        return {
          'items': [file('$path/z', 4)],
        };
      },
    );
    await run();
    expect(issues, [
      '/r/a HTTP 503 · Service unavailable · 4 attempts · Page 2 · 2 entries read',
    ]);
    expect(retry!.failedFolders, {'/r/a'});
    expect(partial?.bytes, 11);
    reads.clear();
    pass++;
    await run();
    expect(reads, List.filled(5, '/r/a'));
    expect(partial?.bytes, 19);
    reads.clear();
    pass++;
    final result = await run();
    expect(reads, ['/r/a', '/r/a', '/r/a/new']);
    expect(result?['/r'], (bytes: 26, files: 6, folders: 5, trashBytes: 4));
  });

  test(
    'Cancel during cooldown prevents another request or publication',
    () async {
      var active = true, calls = 0;
      final result = await scanStorage(
        '/x',
        full: true,
        current: () => active,
        pause: (_) async {
          active = false;
        },
        onIssue: (_, _) => fail('cancelled'),
        onRecovery: (_) => fail('cancelled'),
        read: (_, _) async {
          calls++;
          throw TimeoutException('fixture');
        },
      );
      expect(result, isNull);
      expect(calls, 1);
    },
  );
}
