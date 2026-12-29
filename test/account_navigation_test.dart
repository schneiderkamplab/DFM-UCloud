import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/document_merge.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/draft.dart';
import 'package:ucloud_app/workspace_links.dart';

class _Setup extends Preview {
  int version = 1, accepts = 0;
  bool lost = false;
  Json? search;
  _Setup() {
    needsAgreement = true;
  }
  @override
  Future<void> checkAccount() async {
    if (accepts > 0 && !lost) needsAgreement = false;
  }

  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    switch (path) {
      case 'sla':
        return {'version': version, 'text': 'Agreement $version'};
      case 'sla/accept':
        expect(body, {'version': version});
        accepts++;
        if (lost) throw const FormatException();
        return {};
      case 'hpc/apps/search':
        search = body;
        return {'items': []};
      default:
        fail('Unexpected request $path');
    }
  }
}

void main() {
  test('merge preserves line endings and rejects conflicting changes', () {
    expect(
      mergeDocument('A\r\nB\r\n', 'A1\r\nB\r\n', 'A\r\nB1\r\n'),
      'A1\r\nB1\r\n',
    );
    expect(mergeDocument('A\nB', 'A', 'X\nA\nB'), 'X\nA');
    expect(mergeDocument('A', 'A1', 'A2'), isNull);
    expect(mergeDocument('A', 'B\nA', 'C\nA'), isNull);
  });
  testWidgets('changed agreement and lost receipt never cause a replay', (
    t,
  ) async {
    final api = _Setup();
    var done = false;
    await t.pumpWidget(
      MaterialApp(home: AccountSetup(api, () => done = true, () {})),
    );
    await t.pumpAndSettle();
    Future<void> tap(String label) async {
      await t.tap(find.text(label));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
    }

    await tap('Review acceptance');
    api.version++;
    await tap('Confirm');
    expect(api.accepts, 0);
    expect(find.textContaining('terms changed'), findsOneWidget);
    api.lost = true;
    await tap('Review acceptance');
    await tap('Confirm');
    await tap('Check status');
    expect(api.accepts, 1);
    expect(done, isFalse);
    expect(find.text('Review acceptance'), findsNothing);
    api.lost = false;
    api.needsSecurity = true;
    await tap('Check status');
    expect(find.text('Set up two-factor authentication'), findsOneWidget);
    expect(done, isFalse);
    api.needsSecurity = false;
    await tap('Check status');
    expect(done, isTrue);
  });
  test('known links preserve case and reject redirects, other hosts and session queries', () {
    const origin = 'https://cloud.example.invalid';
    for (final entry in {
      Destination.job: '42',
      Destination.folder: '/32/Å b+Z',
      Destination.app: 'Solver:1.0',
      Destination.grant: '34',
    }.entries) {
      expect(
        workspaceLink(origin, workspaceUrl(origin, entry.key, entry.value)!),
        (entry.key, entry.value),
      );
    }
    for (final u in [
      '$origin/app/jobs/properties/23?extra=1',
      '$origin/app/files?path=/3&path=/4',
      '$origin/app/files?path=/3/../4',
      '$origin/app/grants?id=4#x',
      'https://other.invalid/app/grants?id=1',
      '$origin/app/jobs/create?app=x&redirect=y',
    ]) {
      expect(workspaceLink(origin, u), isNull);
    }
  });
  test('filtered search cannot use unfiltered exact lookup', () async {
    final api = _Setup();
    await catalogMatches(
      api,
      'group',
      'Tool',
      discovery: {'discovery': 'SELECTED', 'selected': 'east'},
    );
    expect(api.search, {
      'query': 'Tool',
      'itemsPerPage': 50,
      'discovery': 'SELECTED',
      'selected': 'east',
    });
  });
  test('task history strips details, isolates scopes and ignores late older frames', () async {
    final api = _Setup();
    Json event(int time, String state) => {
      'taskId': 2,
      'createdBy': api.user,
      'modifiedAt': time,
      'meta': {'workspaceProject': 'group'},
      'status': {'body': 'omitted', 'state': state},
      'specification': {'canCancel': true},
    };
    await Future.wait([
      recordTask(api, event(4, 'SUCCESS')),
      recordTask(api, event(3, 'RUNNING')),
    ]);
    expect(await recentTasks(api, 'group'), [
      {
        'taskId': 2,
        'modifiedAt': 4,
        'status': {'state': 'SUCCESS'},
      },
    ]);
    expect(await recentTasks(api, null), isEmpty);
    expect(taskReference(event(5, 'RUNNING'), 'another'), isNull);
  });
}
