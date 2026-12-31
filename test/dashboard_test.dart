import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';

class BoardFixture extends Preview {
  bool fail = false;
  bool remove = false;
  int reads = 0;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (body != null) throw StateError('Unexpected write');
    reads++;
    if (path == 'providers/integration/browse') {
      if (fail) throw Problem('Unavailable');
      return {
        'items': [
          {'connected': false},
        ],
      };
    }
    if (fail && project == 'nlp' && path == 'jobs/browse') {
      throw Problem('Read denied');
    }
    final data = await super.request(path, project: project, query: query);
    if (remove && path == 'projects/v2/browse') data['items'] = [];
    if (path == 'accounting/v2/browseWallets' && project == 'vision') {
      data['items'].first['activeUsage'] = 91;
      data['items'].first['activeQuota'] = 100;
    }
    return data;
  }
}

class _SelectionFixture extends BoardFixture {
  final submitted = <(String?, String)>[];
  bool ambiguous = false;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'jobs/terminate') {
      final id = body!['items'].single['id'] as String;
      submitted.add((project, id));
      return {
        'responses': ambiguous ? [] : [null],
      };
    }
    if (path == 'jobs/retrieve') {
      final id = query['id']!;
      return Preview.job(
        id,
        id == '23' ? 'Corpus analysis' : 'Data preparation',
        'Ubuntu',
        id == '23' ? 'RUNNING' : 'IN_QUEUE',
      );
    }
    return super.request(path, project: project, body: body, query: query);
  }
}

void main() {
  Future<void> start(
    WidgetTester t,
    Preview fixture, [
    Size size = const Size(1080, 740),
  ]) async {
    await t.binding.setSurfaceSize(size);
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(home: Home(fixture, () {})));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String label) async {
    if (find.text(label).evaluate().isEmpty && label == 'Queued') {
      await t.drag(find.byType(CustomScrollView).first, const Offset(0, 800));
      await t.pumpAndSettle();
    }
    await t.ensureVisible(find.text(label).first);
    await t.pumpAndSettle();
    await t.tap(find.text(label).first);
    await t.pumpAndSettle();
  }

  testWidgets(
    'Compact Overview links, settings, queue and past runs stay in the workspace',
    (t) async {
      final api = BoardFixture();
      await start(t, api, const Size(390, 844));
      await t.tap(find.byTooltip('Navigation'));
      await t.pumpAndSettle();
      await tap(t, 'Overview');
      expect(find.text('Active jobs · 2'), findsOneWidget);
      expect(find.text('760 hours left'), findsOneWidget);
      expect(find.text('Start app'), findsOneWidget);
      expect(find.text('Details'), findsNWidgets(2));
      final reads = api.reads;
      await tap(t, 'SSH');
      await tap(t, 'Close');
      await tap(t, 'Web');
      await tap(t, 'Cancel');
      expect(api.reads, reads);
      await tap(t, 'Queue info');
      expect(find.textContaining('Visible in this workspace'), findsOneWidget);
      await tap(t, 'Details');
      expect(find.byType(JobView), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, 'View past jobs & rerun');
      expect(find.text('Previous analysis'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Overview distinguishes missing job data from an empty workspace',
    (t) async {
      final api = BoardFixture()..fail = true;
      await start(t, api);
      final dynamic home = t.state(find.byType(Home));
      home.goSpace('nlp', 'Language lab', 0);
      await t.pumpAndSettle();
      expect(find.text('Active jobs · —'), findsOneWidget);
      expect(find.text('Active job list incomplete'), findsOneWidget);
      expect(find.text('Partial update'), findsOneWidget);
      expect(find.text('760 hours left'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Refreshing dashboard counts recovers an unavailable provider count',
    (t) async {
      final api = BoardFixture();
      await start(t, api);
      api.fail = true;
      final dynamic home = t.state(find.byType(Home));
      showDialog<void>(
        context: t.element(find.byType(Home)),
        builder: (_) => AlertDialog(content: home.dashboardInbox()),
      );
      await t.pumpAndSettle();
      expect(
        find.text('Providers to connect · Count unavailable'),
        findsOneWidget,
      );
      api.fail = false;
      await t.tap(find.byTooltip('Refresh counts'));
      await t.pumpAndSettle();
      expect(find.text('Providers to connect · 1'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Dashboard actions open only the requested chooser', (t) async {
    final fixture = BoardFixture();
    await start(t, fixture, const Size(390, 844));
    final reads = fixture.reads;
    await tap(t, 'SSH');
    expect(find.text('SSH terminal'), findsOneWidget);
    expect(find.byType(JobView), findsNothing);
    await tap(t, 'Close');
    await tap(t, 'Web');
    expect(find.text('In-app browser'), findsOneWidget);
    expect(find.text('Default browser'), findsOneWidget);
    expect(find.byType(JobView), findsNothing);
    await tap(t, 'Cancel');
    expect(fixture.reads, reads);
    await tap(t, 'Queued');
    expect(find.text('SSH'), findsNothing);
    expect(find.text('Web'), findsNothing);
    await t.ensureVisible(find.byTooltip('Filter by workspace'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Filter by workspace'));
    await t.pumpAndSettle();
    await t.tap(
      find.widgetWithText(CheckedPopupMenuItem<int>, 'Medical imaging'),
    );
    await t.pumpAndSettle();
    expect(find.text('Data preparation'), findsOneWidget);
    await tap(t, 'Running');
    expect(find.text('Segmentation'), findsOneWidget);
    expect(find.text('Model training'), findsNothing);
    await tap(t, 'Start app');
    expect(find.text('Where should it run?'), findsOneWidget);
    await tap(t, 'Cancel');
    expect(find.text('Segmentation'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Compact rows keep identities and return to the expanded presentation',
    (t) async {
      await start(t, Preview());
      await t.tap(find.byTooltip('Show compact rows'));
      await t.pumpAndSettle();
      expect(find.textContaining('#23'), findsOneWidget);
      expect(find.textContaining('SSH 22441'), findsNothing);
      await t.tap(find.byTooltip('Show details').first);
      await t.pumpAndSettle();
      expect(find.textContaining('SSH 22441'), findsOneWidget);
      await t.tap(find.byTooltip('Show expanded rows'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Show compact rows'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Compact navigation dismisses the drawer on workspace switch', (
    t,
  ) async {
    await start(t, Preview(), const Size(420, 600));
    await t.tap(find.byIcon(Icons.menu));
    await t.pumpAndSettle();
    await tap(t, 'My workspace');
    await t.enterText(
      find.widgetWithText(TextField, 'Find a workspace'),
      'missing',
    );
    await t.pumpAndSettle();
    expect(find.text('No matching workspaces'), findsOneWidget);
    await t.enterText(
      find.widgetWithText(TextField, 'Find a workspace'),
      'LANGUAGE',
    );
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ListTile, 'Language lab').last);
    await t.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    expect(find.text('Corpus analysis'), findsOneWidget);
    expect(find.text('Model training'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Global run opens its own project and back preserves the search',
    (t) async {
      final api = BoardFixture();
      await start(t, api);
      expect(find.text('Model training'), findsOneWidget);
      expect(find.text('Segmentation'), findsOneWidget);
      await tap(t, 'Mine');
      expect(find.text('Corpus analysis'), findsNothing);
      await tap(t, 'Mine');
      await t.enterText(find.byType(TextField), 'corpus');
      await t.pumpAndSettle();
      await tap(t, 'Corpus analysis');
      expect(t.widget<JobView>(find.byType(JobView)).project, 'nlp');
      expect(find.text('No output yet'), findsNothing);
      await tap(t, 'Output');
      expect(find.text('No output yet'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('corpus'), findsOneWidget);
      expect(find.text('Model training'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Job management controls align on desktop', (t) async {
    await start(t, BoardFixture());
    final actions = ['SSH', 'Web', 'Adjust time', 'Clone'];
    final buttons = [
      for (final label in actions)
        find.widgetWithText(OutlinedButton, label).first,
    ];
    for (final button in buttons) {
      expect(t.getSize(button).height, t.getSize(buttons.first).height);
      expect(t.getCenter(button).dy, t.getCenter(buttons.first).dy);
    }
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Workspace queue and allocation drill-down preserve project', (
    t,
  ) async {
    await start(t, BoardFixture());
    await tap(t, 'Queued');
    expect(find.text('Model training'), findsNothing);
    expect(find.text('Data preparation'), findsNWidgets(3));
    await tap(t, '1 allocation near limit');
    expect(find.text('Medical imaging'), findsOneWidget);
    await tap(t, 'Medical imaging');
    expect(find.text('91% used'), findsOneWidget);
    await tap(t, 'Overview');
    expect(find.textContaining('91% used'), findsOneWidget);
    await tap(t, 'All jobs');
    await tap(t, 'Queued');
    expect(find.text('Segmentation'), findsNothing);
    await tap(t, 'Overview');
    await tap(t, 'All jobs');
    expect(find.text('Segmentation'), findsOneWidget);
    await tap(t, 'Running');
    expect(find.text('Segmentation'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Refresh removes failed rows and revoked workspaces', (t) async {
    final api = BoardFixture();
    await start(t, api);
    api.fail = true;
    await t.tap(find.byIcon(Icons.refresh));
    await t.pumpAndSettle();
    expect(find.text('Corpus analysis'), findsNothing);
    expect(find.text('1 incomplete'), findsOneWidget);
    expect(find.text('Model training'), findsOneWidget);
    await tap(t, '1 incomplete');
    expect(find.textContaining('Unavailable'), findsOneWidget);
    api.remove = true;
    await t.tap(find.byIcon(Icons.refresh));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byTooltip('Workspaces'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Workspaces'));
    await t.pumpAndSettle();
    expect(find.text('Medical imaging'), findsNothing);
    expect(find.text('Language lab'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Small Mac window and narrow layout support filters and details',
    (t) async {
      await start(t, Preview(), const Size(420, 500));
      await tap(t, 'Running');
      await tap(t, 'Corpus analysis');
      await t.binding.setSurfaceSize(const Size(360, 620));
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, 'Queued');
      await t.ensureVisible(find.byTooltip('Workspaces'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Workspaces'));
      await t.pumpAndSettle();
      await tap(t, 'Language lab');
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final outcome in ['decline', 'lost receipt', 'second declined']) {
    testWidgets('Selected jobs stop on $outcome', (t) async {
      final api = _SelectionFixture()..ambiguous = outcome == 'lost receipt';
      await start(t, api);
      final dynamic home = t.state(find.byType(Home));
      home.goSpace('nlp', 'Language lab', 1);
      await t.pumpAndSettle();
      await tap(t, 'Select jobs');
      for (final name in ['Corpus analysis', 'Data preparation']) {
        await t.tap(find.widgetWithText(CheckboxListTile, name));
        await t.pumpAndSettle();
      }
      await tap(t, 'Review (2)');
      expect(find.text('Job 23'), findsOneWidget);
      expect(api.submitted, isEmpty);
      if (outcome == 'decline') {
        await tap(t, 'Keep running');
      } else {
        await tap(t, 'Stop job');
        if (api.ambiguous) {
          expect(find.textContaining('Stop outcome unknown'), findsOneWidget);
          await tap(t, 'Close');
        } else {
          expect(find.text('Job 42'), findsOneWidget);
          await tap(t, 'Keep queued');
        }
      }
      expect(find.text('Job requests'), findsOneWidget);
      expect(api.submitted, [if (outcome != 'decline') ('nlp', '23')]);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'Jobs switches workspace and opens all active jobs without stale filters',
    (t) async {
      await start(t, BoardFixture(), const Size(390, 844));
      await t.enterText(find.byType(TextField).first, 'missing');
      await t.pumpAndSettle();
      await tap(t, 'Mine');
      final dynamic home = t.state(find.byType(Home));
      home.goSpace('vision', 'Medical imaging', 1);
      await t.pumpAndSettle();
      expect(
        t
            .getSize(find.widgetWithText(OutlinedButton, 'Switch workspace'))
            .height,
        greaterThanOrEqualTo(48),
      );
      await tap(t, 'Switch workspace');
      await t.tap(find.widgetWithText(ListTile, 'Language lab').last);
      await t.pumpAndSettle();
      expect(find.text('Corpus analysis'), findsOneWidget);
      await tap(t, 'Switch workspace');
      await tap(t, 'All workspaces');
      expect(home.tab, 1);
      expect(home.allJobs, isTrue);
      expect(home.board.mine, isTrue);
      expect(home.board.search.text, 'missing');
      expect(home.board.scope, isNull);
      for (final name in ['Corpus analysis', 'Model training']) {
        await t.enterText(find.byType(TextField).first, name.toLowerCase());
        await t.pumpAndSettle();
        expect(find.text(name), findsOneWidget);
      }
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Exact ID search and independent saved Jobs filters', (t) async {
    await start(t, Preview());
    final dynamic home = t.state(find.byType(Home));
    await t.enterText(find.byType(TextField).first, '#41');
    await t.pumpAndSettle();
    expect(find.textContaining('#41'), findsWidgets);
    expect(find.textContaining('#23'), findsNothing);
    home.goSpace('vision', 'Medical imaging', 1);
    await t.pumpAndSettle();
    await tap(t, 'Running');
    await t.enterText(find.byType(TextField).first, 'Seg');
    await t.pumpAndSettle();
    home.navigate(4);
    await t.pumpAndSettle();
    home.navigate(1);
    await t.pumpAndSettle();
    expect(home.activeJobs.status, 'Running');
    expect(home.localSearch.text, 'Seg');
    home.navigate(3);
    await t.pumpAndSettle();
    expect(home.board.search.text, '#41');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Optional desktop details select the right job, refresh and close',
    (t) async {
      await start(t, Preview(), const Size(1520, 980));
      await tap(t, 'Jobs');
      await t.tap(find.byTooltip('Split view'));
      await t.pumpAndSettle();
      await tap(t, 'Model training');
      expect(t.widget<JobView>(find.byType(JobView)).job['id'], '41');
      final dynamic home = t.state(find.byType(Home));
      home.refreshWorkspace();
      await t.pumpAndSettle();
      expect(t.widget<JobView>(find.byType(JobView)).job['id'], '41');
      await tap(t, 'Data preparation');
      expect(t.widget<JobView>(find.byType(JobView)).job['id'], '42');
      await t.tap(find.byTooltip('Close details'));
      await t.pumpAndSettle();
      expect(find.byType(JobView), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'System dark and light palettes maintain readable primary and secondary text',
    (t) async {
      FlutterSecureStorage.setMockInitialValues({});
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        loginChannel,
        (_) async => null,
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          loginChannel,
          null,
        ),
      );
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      for (final b in [Brightness.dark, Brightness.light]) {
        t.platformDispatcher.platformBrightnessTestValue = b;
        await t.pumpWidget(const UCloud(home: Entry()));
        await t.pumpAndSettle();
        expect(Theme.of(t.element(find.byType(Entry))).brightness, b);
        final x = surfaceCard.computeLuminance();
        for (final c in [ink, muted, blue, sea, amber, danger]) {
          final y = c.computeLuminance();
          expect(
            (x > y ? x + .05 : y + .05) / (x > y ? y + .05 : x + .05),
            greaterThanOrEqualTo(4.5),
            reason: '$c on $surfaceCard',
          );
        }
      }
      SharedPreferences.setMockInitialValues({});
      final store = await SharedPreferences.getInstance();
      Future<void> select(String name, Brightness expected) async {
        await t.tap(find.byTooltip('Appearance'));
        await t.pumpAndSettle();
        await t.tap(find.text(name).last);
        await t.pumpAndSettle();
        expect(Theme.of(t.element(find.byType(Entry))).brightness, expected);
        expect(darkAppearance, expected == Brightness.dark);
      }

      await select('Always dark', Brightness.dark);
      expect(store.getString('appearance.mode'), 'dark');
      await select('Always light', Brightness.light);
      t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await t.pumpAndSettle();
      expect(darkAppearance, isFalse);
      await select('Automatic', Brightness.dark);
      expect(store.getString('appearance.mode'), 'system');
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Narrow Jobs with scaled text keeps mobile controls usable',
    (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await start(t, Preview(), const Size(320, 680));
      final dynamic home = t.state(find.byType(Home));
      home.goSpace(
        'vision',
        'Medical imaging and data analysis with a long workspace title',
        1,
      );
      await t.pumpAndSettle();
      expect(find.byTooltip('Start app'), findsOneWidget);
      for (final label in [
        'Switch workspace',
        'Past',
        'Details',
        'SSH',
        'Clone',
        'Addresses',
      ]) {
        if (find.text(label).evaluate().isEmpty) {
          await t.scrollUntilVisible(
            find.text(label),
            120,
            scrollable: find
                .byWidgetPredicate(
                  (w) =>
                      w is Scrollable && w.axisDirection == AxisDirection.down,
                )
                .first,
          );
          await t.pumpAndSettle();
        }
        final target = find
            .ancestor(
              of: find.text(label).first,
              matching: find.byType(InkWell),
            )
            .first;
        expect(
          t.getSize(target).height,
          greaterThanOrEqualTo(
            Theme.of(t.element(target)).platform == TargetPlatform.android
                ? 48
                : 44,
          ),
          reason: label,
        );
      }
      await t.pumpWidget(const SizedBox());
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );
}
