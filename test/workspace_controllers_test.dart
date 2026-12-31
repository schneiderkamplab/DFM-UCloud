import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart' show Json;
import 'package:ucloud_app/live_changes.dart';
import 'package:ucloud_app/live_refresh_controller.dart';
import 'package:ucloud_app/workspace_directory.dart';

Json _project(String id, String name) => {
  'id': id,
  'specification': {'title': name},
};
Json _task(String user, Json meta) => {
  'createdBy': user,
  'modifiedAt': 1,
  'taskId': 2,
  'status': {'state': 'SUCCESS'},
  'meta': meta,
};
void main() {
  test(
    'directory resolves duplicate labels, renames and revoked selection',
    () {
      final rows = [
        _project('abcdefgh1', 'Same'),
        _project('abcdefgh2', 'Same'),
        _project('short', 'Same'),
      ];
      final directory = WorkspaceDirectory(
        rows,
        personal: true,
        initial: 'abcdefgh2',
      );
      expect(directory.title, 'Same · abcdefgh2');
      expect(directory.names['short'], 'Same · short');
      expect(
        directory.replace([_project('abcdefgh2', 'New')], personal: true),
        isFalse,
      );
      expect(directory.title, 'New');
      expect(directory.replace([], personal: true), isTrue);
      expect(directory.selected, isNull);
      expect(directory.accountSpaces, {'personal': 'My workspace'});
      expect(directory.replace(rows, personal: false), isTrue);
      expect(directory.selected, 'abcdefgh1');
      expect(directory.accountSpaces.containsKey('personal'), isFalse);
      expect(() => directory.names.clear(), throwsUnsupportedError);
    },
  );

  test('bad directory cannot replace a valid project list', () {
    final directory = WorkspaceDirectory(
      [_project('a', 'Alpha')],
      personal: false,
      initial: 'a',
    );
    expect(
      () => directory.replace([{}], personal: false),
      throwsFormatException,
    );
    expect(directory.selected, 'a');
    expect(directory.projects.single['id'], 'a');
    directory.select('other', 'Pending');
    expect(directory.title, 'Pending');
  });

  test('coalesces tasks and directory events while a modal blocks refresh', () {
    fakeAsync((clock) {
      var blocked = true;
      final seen = <LiveChanges>[];
      final c = LiveRefreshController(
        enabled: () => true,
        blocked: () => blocked,
        apply: (v) async => seen.add(v),
      );
      c.task(_task('other', {'jobId': 'ignore'}), 'owner');
      c.task(_task('owner', {'workspaceProject': 2}), 'owner');
      c.notification({'type': 'OTHER'});
      expect(clock.nonPeriodicTimerCount, 0);
      c.projects();
      c.task(_task('owner', {'jobId': 'job'}), 'owner');
      c.task(_task('owner', {'workspaceProject': 'a'}), 'owner');
      clock.elapse(const Duration(seconds: 1));
      expect(seen, isEmpty);
      c.notification({'type': 'LOW_FUNDS'});
      blocked = false;
      clock.elapse(const Duration(seconds: 3));
      expect(seen.single.jobIds, {'job'});
      expect(seen.single.transfers, {'a'});
      expect(seen.single.directory, isTrue);
      expect(seen.single.wallets, isTrue);
      c.dispose();
    });
  });
  test('an in-flight request preserves later events for a separate batch', () {
    fakeAsync((clock) {
      final first = Completer<void>();
      final seen = <LiveChanges>[];
      final c = LiveRefreshController(
        enabled: () => true,
        blocked: () => false,
        apply: (v) async {
          seen.add(v);
          await first.future;
        },
      );
      c.projects();
      clock.elapse(const Duration(seconds: 1));
      c.notification({'type': 'LOW_FUNDS'});
      clock.elapse(const Duration(seconds: 1));
      expect(seen.single.wallets, isFalse);
      first.complete();
      clock.elapse(const Duration(seconds: 3));
      expect(seen.last.wallets, isTrue);
      expect(seen.last.directory, isFalse);
      c.dispose();
    });
  });
  test('deferred discovery runs once and never after reset or disposal', () {
    fakeAsync((clock) {
      final seen = <LiveChanges>[];
      var scans = 0;
      final c = LiveRefreshController(
        enabled: () => true,
        blocked: () => false,
        apply: (v) async => seen.add(v),
      );
      void scan() => scans++;
      c.deferDiscovery(scan);
      c.deferDiscovery(scan);
      clock.elapse(const Duration(seconds: 11));
      expect(seen.single.allJobs, isTrue);
      expect(scans, 1);
      c.deferDiscovery(scan);
      c.projects();
      c.reset();
      clock.elapse(const Duration(seconds: 12));
      c.deferDiscovery(scan);
      c.dispose();
      c.projects();
      expect(clock.nonPeriodicTimerCount, 0);
      expect(scans, 1);
      expect(seen, hasLength(1));
    });
  });
  test(
    'closing the account before flush discards its pending batch and scan',
    () {
      fakeAsync((clock) {
        var connected = true;
        final seen = <LiveChanges>[];
        final c = LiveRefreshController(
          enabled: () => connected,
          blocked: () => false,
          apply: (batch) async => seen.add(batch),
        );
        c.projects();
        c.deferDiscovery(() => fail('stale discovery'));
        connected = false;
        clock.elapse(const Duration(seconds: 1));
        expect(clock.nonPeriodicTimerCount, 0);
        connected = true;
        c.notification({'type': 'LOW_FUNDS'});
        clock.elapse(const Duration(seconds: 11));
        expect(seen.single.directory, isFalse);
        expect(seen.single.wallets, isTrue);
        c.dispose();
      });
    },
  );
}
