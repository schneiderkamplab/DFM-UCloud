import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/draft.dart';
import 'package:ucloud_app/cloud.dart';

import 'research_fixture.dart';
import 'journey_fixtures.dart';
import 'fixture_controls.dart';

class _User extends ResearchFixture {
  _User(String name) {
    user = name;
  }
  @override
  bool get demo => false;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });
  Finder tab(String s) => find.widgetWithText(Tab, s);
  Future<void> start(
    WidgetTester t,
    ResearchFixture api, [
    InterfaceDetail? initial,
  ]) async {
    await t.pumpWidget(const SizedBox.shrink());
    final dynamic home = await openWorkspace(t, api, 1, initial: initial);
    expect(home.tab, 1);
    expect(tab('Active'), findsOneWidget);
  }

  for (final target in TargetPlatform.values.where(
    (v) => v != TargetPlatform.fuchsia,
  )) {
    testWidgets(
      'Compact cards keep connections and reveal secondary actions for one job',
      (t) async {
        final phone = [
          TargetPlatform.iOS,
          TargetPlatform.android,
        ].contains(target);
        await t.binding.setSurfaceSize(
          phone ? const Size(375, 780) : const Size(1130, 850),
        );
        addTearDown(() => t.binding.setSurfaceSize(null));
        for (final level in [
          InterfaceDetail.beginner,
          InterfaceDetail.advanced,
        ]) {
          SharedPreferences.setMockInitialValues({});
          final api = Preview();
          await openWorkspace(t, api, 0, initial: level);
          expect(find.text('SSH'), findsOneWidget);
          expect(find.text('Web'), findsOneWidget);
          expect(find.text('Adjust time'), findsNothing);
          expect(find.text('Clone'), findsNothing);
          expect(find.text('Details'), findsNothing);
          await t.tapControl(find.byTooltip('Show details').first);
          expect(find.text('Adjust time'), findsOneWidget);
          expect(find.text('Clone'), findsOneWidget);
          expect(find.byTooltip('Show details'), findsOneWidget);
          await t.tapControl(find.byTooltip('Hide details'));
          await t.tapControl(find.byTooltip('Show details').last);
          expect(
            find.textContaining('Visible in this workspace'),
            findsOneWidget,
          );
          expect(find.text('Adjust time'), findsNothing);
          await t.tapControl(find.text('Corpus analysis'));
          expect(t.widget<JobView>(find.byType(JobView)).job['id'], '23');
          expect(api.stopped, isEmpty);
          expect(api.expiries, isEmpty);
          await t.pumpWidget(const SizedBox.shrink());
        }
      },
      variant: TargetPlatformVariant.only(target),
    );
    testWidgets(
      'Switch modes, temporarily expand Jobs and restore on restart',
      (t) async {
        final phone = [
          TargetPlatform.iOS,
          TargetPlatform.android,
        ].contains(target);
        await t.binding.setSurfaceSize(
          phone ? const Size(375, 780) : const Size(1190, 810),
        );
        addTearDown(() => t.binding.setSurfaceSize(null));
        final api = ResearchFixture();
        await start(t, api);
        expect(tab('Stacks'), findsOneWidget);
        if (phone) await t.tapControl(find.byTooltip('Navigation'));
        await t.tapControl(find.text('Settings').hitTestable().first);
        await t.tapControl(tab('Appearance'));
        await t.tapControl(find.text('Expert'));
        await t.tapControl(find.text('Beginner'));
        await t.tapControl(find.byTooltip('Return to workspace'));
        expect(tab('Applications'), findsNothing);
        expect(tab('Stacks'), findsNothing);
        expect(find.text('Filters & sort'), findsOneWidget);
        await t.tapControl(tab('Past'));
        await t.tapControl(find.byTooltip('Section tools').first);
        expect(find.text('More tools'), findsOneWidget);
        expect(find.text('Expert tools'), findsOneWidget);
        await t.tapControl(find.text('Applications').last);
        expect(find.text('Discover'), findsWidgets);
        await t.tapControl(tab('Past'));

        expect(tab('Stacks'), findsNothing);
        await t.tapControl(tab('Active'));
        if (phone) await t.tapControl(find.byTooltip('Navigation'));
        await t.tapControl(find.byTooltip('Quick find').hitTestable().first);
        await t.enterText(find.byType(TextField).last, 'Stacks');
        await t.pumpAndSettle();
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();
        expect(tab('Stacks'), findsOneWidget);
        await t.tapControl(tab('Active'));
        expect(tab('Stacks'), findsNothing);
        await start(t, ResearchFixture());
        expect(tab('Applications'), findsNothing);
        if (phone) await t.tapControl(find.byTooltip('Navigation'));
        await t.tapControl(find.byTooltip('Quick find').hitTestable().first);
        await t.enterText(find.byType(TextField).last, 'Interface detail');
        await t.pumpAndSettle();
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();
        await t.tapControl(find.text('Advanced'));
        await t.tapControl(find.byTooltip('Section tools').first);
        expect(find.text('More tools'), findsNothing);
        expect(find.text('Expert tools'), findsOneWidget);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(tab('Applications'), findsOneWidget);
        expect(tab('Stacks'), findsNothing);
        expect(api.writes, isEmpty);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: TargetPlatformVariant.only(target),
    );
  }
  testWidgets('Separate signed-in accounts and offline demo', (t) async {
    await start(t, _User('alex'), InterfaceDetail.beginner);
    expect(tab('Applications'), findsNothing);
    await start(t, _User('sam'), InterfaceDetail.advanced);
    expect(tab('Applications'), findsOneWidget);
    expect(tab('Stacks'), findsNothing);
    await start(t, ResearchFixture());
    expect(tab('Stacks'), findsOneWidget);
    await start(t, _User('alex'));
    expect(tab('Applications'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Guided launch retains typed input through advanced tools', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(1120, 810));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final api = ResearchFixture();
    await start(t, api, InterfaceDetail.beginner);
    await t.tapControl(find.text('Start app'));
    expect(t.widget<Launch>(find.byType(Launch)).guided, isTrue);
    expect(find.text('My saved settings'), findsNothing);
    await t.enterText(find.byType(TextFormField).first, 'terminal');
    await t.tapControl(find.text('Show more'));
    expect(find.text('My saved settings'), findsOneWidget);
    expect(find.text('Import JobParameters.json'), findsOneWidget);
    await t.tapControl(find.text('Show less'));
    expect(find.text('terminal'), findsOneWidget);
    expect(api.writes, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Drive shortcuts and Agent access are independently expandable', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(1120, 810));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final api = ResearchFixture();
    await openWorkspace(t, api, 5, initial: InterfaceDetail.beginner);
    expect(tab('Trash'), findsOneWidget);
    expect(tab('Synchronization'), findsNothing);
    await t.tapControl(find.byTooltip('Section tools'));
    await t.tapControl(find.text('Synchronization'));
    expect(tab('Synchronization'), findsOneWidget);
    await t.tapControl(find.text('Access').hitTestable().first);
    expect(tab('Agent access'), findsNothing);
    await t.tapControl(find.byTooltip('Section tools'));
    await t.tapControl(find.text('Agent access'));
    expect(tab('Agent access'), findsOneWidget);
    await t.tapControl(tab('SSH keys'));
    expect(tab('Agent access'), findsNothing);
    await t.tapControl(find.byTooltip('Return to workspace'));
    expect(tab('Synchronization'), findsOneWidget);
    expect(api.writes, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('File menus separate everyday, additional and expert actions', (
    t,
  ) async {
    for (final level in InterfaceDetail.values) {
      SharedPreferences.setMockInitialValues({});
      await t.pumpWidget(const SizedBox.shrink());
      await openWorkspace(t, WorkspaceActions(), 5, initial: level);
      expect(tab('Favorites'), findsOneWidget);
      expect(tab('Shared'), findsOneWidget);
      await t.tapControl(find.text('Beta'));
      Future<void> menu() => t.tapControl(
        find.descendant(
          of: find.widgetWithText(ListTile, 'item-alpha'),
          matching: find.byTooltip('Actions'),
        ),
      );
      await menu();
      expect(find.text('Favorite'), findsOneWidget);
      for (final name in ['Select', 'Compress folder', 'Invitation links']) {
        expect(
          find.text(name),
          level.basic ? findsNothing : findsOneWidget,
          reason: name,
        );
      }
      expect(
        find.text('Sensitivity'),
        level.full ? findsOneWidget : findsNothing,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      if (level.basic) {
        await t.tapControl(find.byTooltip('Section tools').first);
        await t.tapControl(
          find.widgetWithText(CheckedPopupMenuItem<Object>, 'File actions'),
        );
        await menu();
        expect(find.text('Select'), findsOneWidget);
        expect(find.text('Sensitivity'), findsOneWidget);
        expect(find.text('More tools'), findsOneWidget);
        expect(find.text('Expert tools'), findsOneWidget);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }
    }
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'Launch keeps required inputs and selected options when simplified',
    (t) async {
      final api = ResearchFixture();
      final data = JobOptions()
        ..common = [
          {
            'type': 'modules',
            'name': 'requiredModules',
            'supportedModules': [],
          },
          {
            'type': 'modules',
            'name': 'extras',
            'title': 'Extra modules',
            'optional': true,
            'supportedModules': [],
          },
          {
            'type': 'workflow',
            'name': 'run',
            'title': 'Run',
            'defaultValue': <String, dynamic>{
              'inputs': [],
              'language': 'JINJA2',
            },
          },
          {
            'type': 'workflow',
            'name': 'extraRun',
            'title': 'Extra workflow',
            'optional': true,
          },
        ];
      Future<void> show(InterfaceDetail level) async {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: Configuration(
                  data,
                  {
                    'category': {'provider': 'demo'},
                  },
                  api: api,
                  project: 'nlp',
                  workspace: 'Language lab',
                  detail: level,
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      await show(InterfaceDetail.beginner);
      expect(find.text('Extra modules'), findsNothing);
      expect(find.text('Choose module'), findsOneWidget);
      expect(find.text('Job script'), findsOneWidget);
      expect(find.text('Load workflow'), findsNothing);
      await show(InterfaceDetail.advanced);
      expect(find.text('Extra workflow'), findsNothing);
      await t.tapControl(find.text('Extra modules'));
      await show(InterfaceDetail.expert);
      expect(find.text('Load workflow'), findsOneWidget);
      expect(find.text('Extra workflow'), findsOneWidget);
      await t.enterText(find.byType(TextFormField).first, 'echo fixture');
      await show(InterfaceDetail.beginner);
      expect(find.text('echo fixture'), findsOneWidget);
      expect(find.text('Choose module'), findsNWidgets(2));
      expect(api.writes, isEmpty);
    },
  );

  testWidgets('Only Beginner needs expansion for local model downloads', (
    t,
  ) async {
    for (final level in InterfaceDetail.values) {
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpWidget(
        MaterialApp(
          home: ModelSettings(ResearchFixture(), {}, null, detail: level),
        ),
      );
      await t.pumpAndSettle();
      final provider = find.byType(DropdownButtonFormField<String>).first;
      await t.tapControl(provider);
      expect(
        find.text('On device · llama.cpp'),
        level.basic ? findsNothing : findsWidgets,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      if (level.basic) {
        await t.tapControl(find.text('Show more'));
        await t.tapControl(provider);
        expect(find.text('On device · llama.cpp'), findsWidgets);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }
    }
  });
}
