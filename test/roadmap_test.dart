import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/connections.dart';
import 'package:ucloud_app/workspace_routes.dart';
import 'package:ucloud_app/workspace_snapshot.dart';

import 'fixture_controls.dart';

class _Activity extends Preview {
  final delay = Completer<void>();
  bool offline = false;
  int wallets = 0;
  @override
  Future<List<Json>> workspaceProjects() async {
    if (offline) throw Problem('Directory offline');
    return super.workspaceProjects();
  }

  @override
  Future<List<Json>> list(
    String path, {
    String? project,
    Map<String, String> query = const {},
  }) async {
    if (path == 'accounting/v2/browseWallets') {
      wallets++;
      await delay.future;
      throw Problem('Delayed wallet');
    }
    if (path == 'jobs/browse') {
      return [
        if (query['filterState'] == 'RUNNING')
          Preview.job('42', 'Activity', 'Terminal', 'RUNNING'),
      ];
    }
    return [];
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });
  test('3.3 numeric pages migrate to stable routes and reject foreign IDs', () {
    for (final page in WorkspacePage.values) {
      final view = ViewMemory();
      expect(view.restore('${page.index}'), isTrue);
      expect(view.encode(view.tab).split('/').first, page.name);
    }
    for (final route in WorkspaceRoute.values) {
      final view = ViewMemory();
      expect(view.restore('${route.parent.name}/${route.name}'), isTrue);
      expect(view.sections[view.tab], route.section);
      expect(view.encode(view.tab), '${route.parent.name}/${route.name}');
    }
    for (final id in [
      '12',
      'drives/past',
      'jobs/Unknown',
      'personal',
      'jobs/active/extra',
    ]) {
      expect(ViewMemory().restore(id), isFalse);
    }
  });
  test('Jobs arrive across all scopes before slow balances and survive wallet errors', () async {
    final api = _Activity(), data = DashboardSnapshot();
    final directory = {for (int i = 0; i < 8; i++) 'p$i': 'Project $i'};
    final done = data.refresh(
      api,
      directory,
      data.begin(api),
      (_) {},
      wallets: true,
    );
    await Future<void>.delayed(Duration.zero);
    expect(data.spaces, hasLength(8));
    expect(api.wallets, 3);
    api.delay.complete();
    await done;
    expect(
      data.spaces.values.every(
        (s) => s.total == 1 && s.problems.single == 'Allocations',
      ),
      isTrue,
    );
    api.offline = true;
    expect((await data.directory(api)).error, isA<Problem>());
    expect(data.spaces, hasLength(8));
  });
  test(
    'Late snapshots cannot cross accounts and global Jobs skips wallets',
    () async {
      final api = _Activity(), newApi = _Activity(), data = DashboardSnapshot();
      final old = data.refresh(
        api,
        {'p': 'Private'},
        data.begin(api),
        (_) {},
        wallets: true,
      );
      await Future<void>.delayed(Duration.zero);
      await data.refresh(
        newApi,
        {'q': 'Other'},
        data.begin(newApi),
        (_) {},
        wallets: false,
      );
      api.delay.complete();
      await old;
      expect(data.spaces.keys, ['q']);
      expect(newApi.wallets, 0);
    },
  );
  testWidgets(
    'A thousand jobs build lazily and retain the scroll offset on selection',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1150, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(home: Home(Preview(), () {})));
      await t.pumpAndSettle();
      final dynamic home = t.state(find.byType(Home));
      home.goSpace('vision', 'Imaging', 1);
      await t.pumpAndSettle();
      home.updateHome(() {
        home.jobs = [
          for (int i = 0; i < 1000; i++)
            Preview.job('$i', 'Work item $i', 'Test', 'RUNNING'),
        ];
      });
      await t.pumpAndSettle();
      expect(find.textContaining('Work item '), findsWidgets);
      expect(find.textContaining('Work item ').evaluate().length, lessThan(30));
      final state = Scrollable.of(
        t.element(find.text('Work item 0').first),
        axis: Axis.vertical,
      );
      state.position.jumpTo(5000);
      await t.pumpAndSettle();
      final first = find.textContaining('Work item ').first;
      final pos = t.getTopLeft(first);
      final cache = home.activeJobs.rows;
      home.updateHome(() {
        home.activeJobs.select(home.project, '45');
      });
      await t.pumpAndSettle();
      expect(t.getTopLeft(first), pos);
      expect(identical(cache, home.activeJobs.rows), isTrue);
      expect(state.position.pixels, 5000);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final target in TargetPlatform.values.where(
    (v) => v != TargetPlatform.fuchsia,
  )) {
    testWidgets(
      'Beginner opens one destination, keeps compact cards and remembers density',
      (t) async {
        await t.binding.setSurfaceSize(const Size(375, 800));
        addTearDown(() => t.binding.setSurfaceSize(null));
        Future<dynamic> open() async {
          await t.pumpWidget(
            MaterialApp(
              home: Home(
                Preview(),
                () {},
                firstDetail: InterfaceDetail.beginner,
              ),
            ),
          );
          await t.pumpAndSettle();
          final dynamic h = t.state(find.byType(Home));
          h.goSpace('vision', 'Imaging', 1);
          await t.pumpAndSettle();
          return h;
        }

        final dynamic home = await open();
        expect(t.getTopLeft(find.text('Segmentation').first).dy, lessThan(360));
        await t.tapControl(find.byTooltip('Section tools'));
        await t.tapControl(find.text('Applications'));
        await t.tapControl(find.widgetWithText(Tab, 'Active'));
        expect(find.text('Stacks'), findsNothing);
        expect(home.board.compact(home.detail), isTrue);
        await t.tapControl(find.byTooltip('Section tools'));
        await t.tapControl(
          find.widgetWithText(
            CheckedPopupMenuItem<Object>,
            'Expanded job cards',
          ),
        );
        await t.pumpWidget(const SizedBox());
        final dynamic again = await open();
        expect(again.board.compact(again.detail), isFalse);
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(target),
    );
  }

  for (final state in ['RUNNING', 'IN_QUEUE', 'SUCCESS', 'Read only']) {
    testWidgets('Job Actions at 160 percent · $state', (t) async {
      await t.binding.setSurfaceSize(const Size(375, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final job = Preview.job(
        '41',
        'Lab',
        'Test',
        state == 'Read only' ? 'RUNNING' : state,
      );
      if (state == 'Read only') {
        job['permissions'] = {
          'myself': ['READ'],
        };
      }
      final api = Preview();
      await t.pumpWidget(
        MaterialApp(
          home: JobView(
            api,
            'vision',
            job,
            JobConnections(job, []),
            'Vision',
            ask: (_) {},
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tapControl(find.text('Actions'));
      expect(
        find.text('Adjust time'),
        state == 'RUNNING' ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Stop job'),
        state == 'RUNNING' ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Cancel queued job'),
        state == 'IN_QUEUE' ? findsOneWidget : findsNothing,
      );
      if (state == 'RUNNING') {
        await t.tapControl(find.text('Adjust time'));
        expect(find.textContaining('Adjust'), findsWidgets);
      }
      expect(api.stopped, isEmpty);
      await t.pumpWidget(const SizedBox());
    });
  }
}
