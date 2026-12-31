import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/live_changes.dart';
import 'package:ucloud_app/refresh_policy.dart';
import 'package:ucloud_app/cloud.dart';

import 'package:ucloud_app/alerts.dart';

import 'fixture_controls.dart';
import 'research_fixture.dart';

class _DirectoryFixture extends ResearchFixture {
  _DirectoryFixture({this.personalAvailable = true});
  @override
  final bool personalAvailable;
  @override
  String? get initialProject => personalAvailable ? null : 'nlp';
  @override
  List<Json>? get tokenProjects => personalAvailable
      ? null
      : [
          {
            'id': 'nlp',
            'specification': {'title': 'Language lab'},
          },
          {
            'id': 'vision',
            'specification': {'title': 'Imaging'},
          },
        ];
  bool offline = false, removed = false;
  Completer<void>? delay;
  int reads = 0;
  bool newJob = false, unavailable = false;
  final calls = <String>[];
  @override
  Future<List<Json>> workspaceProjects() async {
    reads++;
    await delay?.future;
    if (offline) throw Problem('Fixture directory unavailable');
    return [
      for (final p in await super.workspaceProjects())
        if (!removed || p['id'] != 'nlp') p,
    ];
  }

  @override
  Future<Json> request(
    String path, {
    String? project,
    Map<String, String> query = const {},
    Json? body,
  }) async {
    if (body != null) fail('Unexpected write to $path');
    calls.add(path);
    if (unavailable && path == 'jobs/browse') {
      throw TemporaryFailure('Jobs temporarily unavailable');
    }
    if (newJob &&
        project == 'empty' &&
        path == 'jobs/browse' &&
        query['filterState'] == 'RUNNING') {
      return {
        'items': <Json>[
          Preview.job('999999', 'First run', 'Ubuntu', 'RUNNING')
            ..['owner']['project'] = project,
        ],
      };
    }
    return super.request(path, project: project, query: query);
  }
}

Future<dynamic> _open(WidgetTester t, _DirectoryFixture api) async {
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await t.pumpWidget(MaterialApp(home: Home(api, () {})));
  await t.pumpAndSettle();
  return t.state(find.byType(Home));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });
  for (final personal in [true, false]) {
    testWidgets(
      'Directory retry preserves scope until confirmed removal · personal $personal',
      (t) async {
        final api = _DirectoryFixture(personalAvailable: personal);
        final dynamic home = await _open(t, api);
        final dynamic board = home.board;
        expect(board.spaces.length, personal ? 18 : 2);
        await t.tapControl(find.byTooltip('Filter by workspace'));
        await t.tapControl(
          find.widgetWithText(CheckedPopupMenuItem<int>, 'Language lab'),
        );
        await t.enterText(find.byType(TextField).first, 'Training');
        await t.pumpAndSettle();
        final checked = board.checked;
        api.offline = true;
        await home.load(quiet: true);
        await t.pumpAndSettle();
        expect(board.checked, checked);
        expect(board.scope.id, 'nlp');
        expect(find.text('Could not refresh workspaces'), findsOneWidget);
        expect(find.text('Training'), findsNothing);
        expect(
          t
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Start app'),
              )
              .onPressed,
          isNull,
        );
        api.offline = false;
        await t.tapControl(find.text('Retry'));
        expect(board.scope.id, 'nlp');
        expect(board.search.text, 'Training');
        expect(find.text('Training'), findsWidgets);
        api.removed = true;
        await home.load(quiet: true);
        await t.pumpAndSettle();
        expect(board.spaces.containsKey('nlp'), isFalse);
        expect(board.selection, isNull);
        expect(
          find.textContaining('Language lab is no longer available'),
          findsOneWidget,
        );
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('Unavailable preferences preserve the active refresh timer', (
    t,
  ) async {
    int calls = 0;
    final policy = RefreshPolicy(
      () => calls++,
      demo: true,
      preferences: () async => throw StateError('Storage offline'),
    );
    await policy.restore(() {});
    expect(await policy.save(0), isFalse);
    expect(policy.seconds, 120);
    await t.pump(const Duration(minutes: 2));
    expect(calls, 1);
    policy.dispose();
    await t.pump(const Duration(minutes: 2));
    expect(calls, 1);
  });
  testWidgets(
    'Slow directory loads cannot overlap or replace a new workspace',
    (t) async {
      final api = _DirectoryFixture();
      final dynamic home = await _open(t, api);
      expect(home.refreshPolicy.seconds, 120);
      api.delay = Completer<void>();
      await t.pump(const Duration(seconds: 119));
      expect(api.reads, 1);
      await t.pump(const Duration(seconds: 1));
      expect(api.reads, 2);
      await t.pump(const Duration(minutes: 4));
      expect(api.reads, 2);
      home.goSpace('vision', 'Imaging', 1);
      api.delay!.complete();
      await t.pumpAndSettle();
      expect(home.project, 'vision');
      expect(home.title, 'Imaging · vision');
      expect(home.loading, isFalse);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Unknown interval falls back to two minutes and polling pauses behind a dialog',
    (t) async {
      SharedPreferences.setMockInitialValues({'demo.refreshSeconds': -1});
      final api = _DirectoryFixture();
      final dynamic home = await _open(t, api);
      expect(home.refreshPolicy.seconds, 120);
      await t.tapControl(find.byTooltip('Filter by workspace'));
      await t.pump(const Duration(minutes: 2));
      expect(api.reads, 1);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump(const Duration(minutes: 2));
      expect(api.reads, 1);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump(const Duration(minutes: 2));
      await t.pumpAndSettle();
      expect(api.reads, 2);
      await t.pumpWidget(const SizedBox());
    },
  );

  test(
    'Live hints classify membership, grants and incomplete job notifications',
    () {
      for (final type in [
        'PROJECT_INVITE',
        'PROJECT_USER_REMOVED',
        'PROJECT_USER_LEFT',
        'PROJECT_ROLE_CHANGE',
      ]) {
        final batch = LiveChanges();
        expect(batch.notification({'type': type}), isTrue);
        expect(batch.directory, isTrue);
        expect(batch.activity || batch.wallets, isFalse);
      }
      for (final type in [
        'GRANT_APPLICATION_RESPONSE',
        'GRANT_APPLICATION_STATUS_CHANGE',
      ]) {
        final batch = LiveChanges();
        expect(batch.notification({'type': type}), isTrue);
        expect(batch.wallets, isTrue);
        expect(batch.activity || batch.directory, isFalse);
      }
      for (final ids in [
        null,
        [],
        ['100', 1],
      ]) {
        final batch = LiveChanges();
        expect(batch.notification({'type': 'OTHER'}), isFalse);
        expect(
          batch.notification({
            'type': 'JOB_FAILED',
            'meta': {'jobIds': ids},
          }),
          isTrue,
        );
        expect(batch.allJobs, isTrue);
        expect(batch.jobIds, isEmpty);
      }
    },
  );

  testWidgets(
    'A new job is discovered in its actual workspace, then refreshed selectively',
    (t) async {
      final api = _DirectoryFixture();
      final dynamic home = await _open(t, api);
      final feed = (home.alerts as DeviceAlerts).alerts;
      expect(home.board.spaces['empty'].running, isEmpty);
      api.newJob = true;
      for (final type in ['JOB_STARTED', 'JOB_EXPIRED']) {
        api.calls.clear();
        feed.onNotification!({
          'type': type,
          'meta': {
            'jobIds': ['999999'],
            'workspaceProject': 'nlp',
          },
        });
        await t.pump(const Duration(seconds: 1));
        await t.pumpAndSettle();
        expect(home.board.spaces['empty'].running.single['id'], '999999');
        expect(home.board.spaces['nlp'].running.single['id'], '100');
        expect(api.calls, isNot(contains('accounting/v2/browseWallets')));
        if (type == 'JOB_EXPIRED') {
          expect(api.calls.where((v) => v == 'jobs/browse'), hasLength(2));
        }
      }
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Transfer events refresh only the active user and workspace after success',
    (t) async {
      final api = _DirectoryFixture();
      final dynamic home = await _open(t, api);
      home.goSpace('nlp', 'Language lab', 5);
      await t.pumpAndSettle();
      final feed = (home.alerts as DeviceAlerts).alerts;
      api.calls.clear();
      void emit(String user, String scope, String state, int id) =>
          feed.onTask!({
            'taskId': id,
            'modifiedAt': 123,
            'createdBy': user,
            'meta': {'workspaceProject': scope},
            'status': {'state': state},
          });
      emit('different-user', 'nlp', 'SUCCESS', 1);
      emit(api.user, 'vision', 'SUCCESS', 2);
      emit(api.user, 'nlp', 'FAILURE', 3);
      emit(api.user, 'nlp', 'RUNNING', 4);
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(api.calls, isEmpty);
      emit(api.user, 'nlp', 'SUCCESS', 4);
      emit(api.user, 'nlp', 'SUCCESS', 5);
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(
        api.calls.where((v) => v == 'files/collections/browse'),
        hasLength(1),
      );
      expect(api.calls, everyElement(startsWith('files/')));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Mixed event batch refreshes balances and both affected job lists once',
    (t) async {
      final api = _DirectoryFixture();
      final dynamic home = await _open(t, api);
      final feed = (home.alerts as DeviceAlerts).alerts;
      api.calls.clear();
      for (final id in ['100', '102', '100']) {
        feed.onNotification!({
          'type': 'JOB_COMPLETED',
          'meta': {
            'jobIds': [id],
          },
        });
      }
      feed.onNotification!({'type': 'LOW_FUNDS'});
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(api.calls.where((v) => v == 'jobs/browse'), hasLength(4));
      expect(api.calls, contains('accounting/v2/browseWallets'));
      expect(api.reads, 1);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Periodic removal clears activity, selections and navigation without an event',
    (t) async {
      final api = _DirectoryFixture();
      final dynamic home = await _open(t, api);
      home.goSpace('nlp', 'Language lab', 1);
      await t.pumpAndSettle();
      expect(home.jobs, hasLength(1));
      api.offline = true;
      await t.pump(const Duration(minutes: 2));
      await t.pumpAndSettle();
      expect(home.project, 'nlp');
      api.offline = false;
      api.removed = true;
      await t.pump(const Duration(minutes: 2));
      await t.pumpAndSettle();
      expect(home.workspaceNames.containsKey('nlp'), isFalse);
      expect(home.project, isNot('nlp'));
      expect(home.board.spaces.containsKey('nlp'), isFalse);
      expect(home.tab, 3);
      expect(home.jobs, isEmpty);
      expect(home.queue, isEmpty);
      expect(home.activeJobs.selected, isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Unrelated activity is ignored and transient errors retain only read-only summaries',
    (t) async {
      final api = _DirectoryFixture();
      final dynamic home = await _open(t, api);
      home.goSpace('nlp', 'Language lab', 1);
      await t.pumpAndSettle();
      api.calls.clear();
      (home.alerts as DeviceAlerts).alerts.onNotification!({
        'type': 'JOB_COMPLETED',
        'meta': {
          'jobIds': ['102'],
        },
      });
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(api.calls, isEmpty);
      final checked = home.workspaceUpdated;
      api.unavailable = true;
      await t.pump(const Duration(minutes: 2));
      await t.pumpAndSettle();
      expect(home.workspaceUpdated, checked);
      expect(find.textContaining('Read only'), findsNWidgets(2));
      expect(home.jobs, isEmpty);
      await t.tapControl(find.textContaining('Read only').first);
      expect(find.text('Training'), findsOneWidget);
      api.unavailable = false;
      await t.tapControl(find.text('Retry').first);
      expect(find.textContaining('Read only'), findsNothing);
      expect(home.jobs, hasLength(1));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Drives reconciles membership and polls storage only while idle',
    (t) async {
      final api = _DirectoryFixture();
      final dynamic home = await _open(t, api);
      home.goSpace('nlp', 'Language lab', 5);
      await t.pumpAndSettle();
      api.calls.clear();
      await t.pump(const Duration(minutes: 2));
      await t.pumpAndSettle();
      expect(api.reads, 3);
      expect(api.calls.where((v) => v != 'projects/v2/browse'), [
        'files/collections/browse',
        'files/retrieve',
        'files/retrieve',
      ]);
      api.calls.clear();
      home.drivePanel.selected['/fixture'] = true;
      await t.pump(const Duration(minutes: 2));
      expect(api.calls, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final platform in TargetPlatform.values.where(
    (v) => v != TargetPlatform.fuchsia,
  )) {
    testWidgets(
      'Stream batches patch affected cards, defer while inactive and honor manual mode',
      (t) async {
        final api = _DirectoryFixture();
        final dynamic home = await _open(t, api);
        final feed = (home.alerts as DeviceAlerts).alerts;
        final other = home.board.spaces['vision'];
        final wallet = home.board.spaces['nlp'].balances;
        api.calls.clear();
        for (var i = 0; i < 10; i++) {
          feed.onNotification!({
            'type': 'JOB_COMPLETED',
            'meta': {
              'jobIds': ['100'],
            },
          });
        }
        await t.pump(const Duration(milliseconds: 500));
        expect(api.calls, isEmpty);
        await t.pump(const Duration(milliseconds: 300));
        await t.pumpAndSettle();
        expect(api.calls.where((path) => path == 'jobs/browse'), hasLength(2));
        expect(api.calls, isNot(contains('accounting/v2/browseWallets')));
        expect(home.board.spaces['vision'], same(other));
        expect(home.board.spaces['nlp'].balances, same(wallet));
        expect(api.reads, 1);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        feed.onProjects!();
        await t.pump(const Duration(seconds: 1));
        expect(api.reads, 1);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pump(const Duration(seconds: 3));
        await t.pumpAndSettle();
        expect(api.reads, 2);
        home.goSpace('nlp', 'Language lab', 0);
        await t.pumpAndSettle();
        api.calls.clear();
        feed.onNotification!({'type': 'LOW_FUNDS'});
        await t.pump(const Duration(seconds: 1));
        await t.pumpAndSettle();
        expect(api.calls, List.filled(2, 'accounting/v2/browseWallets'));
        await home.refreshPolicy.save(0);
        api.calls.clear();
        feed.onNotification!({'type': 'JOB_STARTED'});
        feed.onProjects!();
        await t.pump(const Duration(minutes: 3));
        expect(api.calls, isEmpty);
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(platform),
    );
    testWidgets('Workspace target, refresh options and restart', (t) async {
      final phone = [
        TargetPlatform.iOS,
        TargetPlatform.android,
      ].contains(platform);
      await t.binding.setSurfaceSize(Size(phone ? 375 : 1100, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = _DirectoryFixture();
      final dynamic home = await _open(t, api);
      home.goSpace('nlp', 'Language lab', 4);
      await t.pumpAndSettle();
      final heading = find.byTooltip('Switch workspace').hitTestable().last;
      expect(
        t.getSize(heading).height,
        greaterThanOrEqualTo(
          phone ? (platform == TargetPlatform.android ? 48 : 44) : 40,
        ),
      );
      await t.tapControl(heading);
      await t.fillControl(
        find.widgetWithText(TextField, 'Find a workspace'),
        'Imaging',
      );
      expect(find.text('Imaging · shared'), findsOneWidget);
      await t.tapControl(find.text('Imaging · vision'));
      expect(home.project, 'vision');
      expect(home.title, 'Imaging · vision');
      if (phone) await t.tapControl(find.byTooltip('Navigation'));
      await t.tapControl(find.text('Settings').hitTestable().first);
      await t.tapControl(find.widgetWithText(Tab, 'Appearance'));
      await t.tapControl(find.text('2 minutes').first);
      await t.tapControl(find.text('30 seconds').last);
      expect(home.refreshPolicy.seconds, 30);
      final before = api.reads;
      await t.pump(const Duration(seconds: 30));
      expect(api.reads, before);
      await t.tapControl(find.byTooltip('Return to workspace'));
      await t.pump(const Duration(seconds: 30));
      await t.pumpAndSettle();
      expect(api.reads, before + 1);
      await t.pumpWidget(const SizedBox());
      final dynamic restored = await _open(t, api);
      expect(restored.refreshPolicy.seconds, 30);
      await restored.refreshPolicy.save(0);
      await t.pumpWidget(const SizedBox());
      final dynamic manual = await _open(t, api);
      final now = api.reads;
      await t.pump(const Duration(minutes: 10));
      expect(api.reads, now);
      manual.refreshWorkspace();
      await t.pumpAndSettle();
      expect(api.reads, now + 1);
      await t.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(platform));
  }
}
