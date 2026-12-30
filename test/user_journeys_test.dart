import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/draft.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/thresholds.dart';

import 'fixture_alerts.dart';
import 'fixture_controls.dart';
import 'journey_fixtures.dart';

void expectOrder(WidgetTester t, List<String> names) {
  final positions = names.map((s) => t.getTopLeft(find.text(s)).dy).toList();
  expect(positions.toSet(), hasLength(names.length));
  expect(
    positions,
    orderedEquals(positions.toList()..sort()),
    reason: names.join(', '),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });
  for (final target in [
    TargetPlatform.macOS,
    TargetPlatform.iOS,
    TargetPlatform.android,
    TargetPlatform.linux,
    TargetPlatform.windows,
  ]) {
    void journey(
      String name,
      Future<void> Function(WidgetTester, Future<void> Function(String)) run,
    ) {
      testWidgets(name, (t) async {
        final phone =
            target == TargetPlatform.android || target == TargetPlatform.iOS;
        await t.binding.setSurfaceSize(
          phone ? const Size(390, 940) : const Size(1100, 820),
        );
        addTearDown(() => t.binding.setSurfaceSize(null));
        await run(t, (label) => t.tapControl(find.text(label).last));
        await t.pumpWidget(const SizedBox());
      }, variant: TargetPlatformVariant.only(target));
    }

    journey(
      'Quick find to contact details validates edits and checks for changes before saving',
      (t, tap) async {
        final api = FixtureProfile();
        await openWorkspace(t, api, 1);
        if (find.byTooltip('Quick find').hitTestable().evaluate().isEmpty) {
          await t.tapControl(find.byTooltip('Navigation'));
        }
        await t.tapControl(find.byTooltip('Quick find').hitTestable().first);
        await t.fillControl(
          find
              .descendant(
                of: find.byType(Dialog),
                matching: find.byType(TextField),
              )
              .first,
          'Contact information',
        );
        await tap('Contact information');
        for (final mode in ['cancel', 'changed', 'accept']) {
          await tap('Edit details');
          final email = find.widgetWithText(TextFormField, 'Email');
          await t.fillControl(email, 'invalid');
          await tap('Review');
          expect(find.text('Enter an email address'), findsOneWidget);
          await t.fillControl(email, ' new@example.invalid ');
          await tap('Review');
          expect(find.textContaining('Account-wide'), findsOneWidget);
          expect(
            find.textContaining('Email · new@example.invalid'),
            findsOneWidget,
          );
          expect(api.updates, isEmpty);
          api.changed = mode == 'changed';
          await tap(mode == 'cancel' ? 'Cancel' : 'Update profile');
          if (api.changed) {
            expect(find.textContaining('Profile changed'), findsOneWidget);
            api.changed = false;
          }
        }
        expect(api.updates.single, {'email': 'new@example.invalid'});
        expect(find.text('new@example.invalid'), findsOneWidget);
      },
    );
    journey(
      'Active jobs combine filters, cancel, recover empty results and sort unknown expiry last',
      (t, tap) async {
        await openWorkspace(t, FilterJobs(), 1);
        await tap('Filters & sort');
        await tap('Anyone');
        await tap('anna');
        await tap('Any time');
        await tap('Last 24 hours');
        await tap('Apply');
        expect(find.text('No active jobs to display'), findsOneWidget);
        await tap('Clear all filters');
        for (final (sort, order) in [
          ('Expires first', ['Zephyr', 'Atlas', 'Boreal']),
          ('Name', ['Atlas', 'Boreal', 'Zephyr']),
          ('Newest', ['Atlas', 'Zephyr', 'Boreal']),
          ('Oldest', ['Boreal', 'Zephyr', 'Atlas']),
        ]) {
          await t.tapControl(
            find.widgetWithIcon(OutlinedButton, Icons.tune).first,
          );
          await t.tapControl(find.byType(DropdownButtonFormField<String>).last);
          await tap(sort);
          await tap('Apply');
          expectOrder(t, order);
        }
        await tap('Oldest');
        await tap('Anyone');
        await tap('anna');
        await tap('Cancel');
        expect(find.text('Atlas'), findsOneWidget);
        await tap('Oldest');
        await tap('Anyone');
        await tap('anna');
        await tap('Apply');
        expect(find.text('Atlas'), findsNothing);
        if (find.byTooltip('Select jobs').evaluate().isNotEmpty) {
          await t.tapControl(find.byTooltip('Select jobs'));
        } else {
          await tap('Select jobs');
        }
        expect(find.byType(CheckboxListTile), findsNWidgets(2));
        expect(find.text('Atlas'), findsNothing);
        await tap('Back');
        await t.tapControl(
          find.widgetWithIcon(OutlinedButton, Icons.tune).first,
        );
        await tap('Reset');
        expect(find.text('Atlas'), findsOneWidget);
      },
    );
    journey(
      'Service permissions stay scoped through cancellation, stale review and issuance',
      (t, tap) async {
        final api = FixtureServices();
        await openWorkspace(t, api, 1);
        if (find.byTooltip('Navigation').evaluate().isNotEmpty) {
          await t.tapControl(find.byTooltip('Navigation'));
        }
        await t.tapControl(find.text('Access').hitTestable().first);
        await t.tapControl(find.widgetWithText(Tab, 'API tokens'));
        for (final mode in ['cancel', 'changed', 'accept']) {
          api.changed = false;
          await tap('Service token');
          await t.tapControl(find.textContaining('fixture · Files'));
          expect(find.text('Read Personal'), findsNothing);
          await t.fillControl(
            find.widgetWithText(TextField, 'Token name'),
            '...lab',
          );
          await tap('Read Pictures');
          final expiry = find.widgetWithText(FilledButton, 'Choose expiration');
          expect(t.widget<FilledButton>(expiry).onPressed, isNull);
          await tap('Read Files');
          await tap('Choose expiration');
          expect(find.byType(DatePickerDialog), findsOneWidget);
          await tap('OK');
          expect(
            find.textContaining('Pictures · Read Pictures'),
            findsOneWidget,
          );
          expect(api.writes, isEmpty);
          api.changed = mode == 'changed';
          await tap(mode == 'cancel' ? 'Cancel' : 'Create service token');
          if (mode != 'accept') {
            expect(api.writes, isEmpty);
            expect(find.text('Service token created'), findsNothing);
            if (api.changed) {
              expect(
                find.textContaining('Service permissions'),
                findsOneWidget,
              );
            }
          }
        }
        expect(api.reads, 5);
        final (project, spec) = api.writes.single;
        expect(project, 'nlp');
        expect(spec['title'], 'lab');
        expect(
          spec['requestedPermissions'],
          unorderedEquals([
            for (final name in ['Files', 'Pictures'])
              {'name': name, 'action': 'read'},
          ]),
        );
        expect(find.text('Service token created'), findsOneWidget);
        expect(find.textContaining('fixture-only'), findsNothing);
        await t.pump(const Duration(seconds: 61));
        await t.pumpAndSettle();
        expect(find.text('Service token created'), findsNothing);
      },
    );
    journey(
      'All six sort choices order drives and paged mixed files, including ties, zero and unknown values',
      (t, tap) async {
        final api = SortedStorage();
        await openWorkspace(t, api, 5);
        for (final prefix in ['', 'item-']) {
          if (prefix.isNotEmpty) await tap('Beta');
          for (final (sort, order) in [
            ('Name · Z to A', '15423'),
            ('Name · A to Z', '32451'),
            ('Size · largest first', '53214'),
            ('Size · smallest first', '13254'),
            ('Modified · newest first', '15324'),
            ('Modified · oldest first', '32514'),
          ]) {
            await t.tapControl(find.byTooltip('Sort'));
            await t.tapControl(
              find.widgetWithText(CheckedPopupMenuItem<String>, sort),
            );
            final names = order
                .split('')
                .map((i) => prefix + SortedStorage.entries[int.parse(i) - 1].$2)
                .toList();
            expectOrder(t, names);
          }
        }
        expect(api.pages, [null, 'page-two']);
      },
    );
    journey('Network reservation release checks network again after review', (
      t,
      tap,
    ) async {
      final api = WorkspaceActions();
      await openWorkspace(t, api, 4);
      await tap('Networking');
      await tap(
        find.text('Networks').evaluate().isEmpty
            ? 'Private networks'
            : 'Networks',
      );
      await tap('Fixture LAN');
      await tap('Reserved addresses');
      expect(find.text('192.0.2.7'), findsOneWidget);
      for (final stale in [true, false]) {
        await t.tapControl(find.byTooltip('Actions').last);
        await tap('Release address');
        expect(find.textContaining('lose connectivity'), findsOneWidget);
        expect(api.sent, isEmpty);
        api.stale = stale;
        await tap('Release address');
        if (stale) {
          expect(find.textContaining('Reservation changed'), findsOneWidget);
        }
      }
      expect(api.sent, ['private-network-ips/nlp/77']);
    });
    journey(
      'File sensitivity blocks pending and stale metadata before reviewed update',
      (t, tap) async {
        final api = WorkspaceActions();
        await openWorkspace(t, api, 5);
        await tap('Beta');
        for (final mode in ['pending', 'cancel', 'stale', 'ok']) {
          api.awaitingApproval = mode == 'pending';
          api.stale = false;
          final tile = find.widgetWithText(ListTile, 'item-alpha');
          await t.tapControl(
            find.descendant(of: tile, matching: find.byTooltip('Actions')),
          );
          await tap('Sensitivity');
          expect(api.sent, isEmpty);
          if (api.awaitingApproval) {
            expect(find.textContaining('already pending'), findsOneWidget);
            continue;
          }
          await tap('Confidential');
          await t.fillControl(find.byType(TextFormField), 'Synthetic review');
          await tap('Continue');
          expect(find.textContaining('INHERIT → CONFIDENTIAL'), findsOneWidget);
          api.stale = mode == 'stale';
          await tap(mode == 'cancel' ? 'Cancel' : 'Change sensitivity');
          if (api.stale) {
            expect(find.textContaining('Metadata changed'), findsOneWidget);
          }
        }
        expect(api.sent, ['files/metadata']);
        expect(api.metadata, {
          'fileId': '/2/item-alpha',
          'metadata': {
            'document': {'sensitivity': 'CONFIDENTIAL'},
            'version': '1.0.0',
            'changeLog': 'Synthetic review',
            'templateId': '9',
          },
        });
      },
    );
    journey(
      'Open invitation from inbox, check expiry, cancel project and accept folder',
      (t, tap) async {
        final api = WorkspaceActions();
        final dynamic state = await openWorkspace(t, api, 0);
        state.routeNotification(<String, dynamic>{'type': 'PROJECT_INVITE'});
        await t.pumpAndSettle();
        for (final mode in ['expired', 'cancel', 'accept']) {
          api.stale = mode == 'expired';
          await tap('Open invitation link');
          final kind = mode == 'accept' ? 'shares' : 'projects';
          await t.fillControl(
            find.byType(TextFormField),
            '${api.origin}/app/$kind/invite/fixture',
          );
          await tap('Preview');
          expect(api.sent, isEmpty);
          if (api.stale) {
            expect(
              find.textContaining('invitation has expired'),
              findsOneWidget,
            );
            continue;
          }
          expect(find.textContaining('Personal workspace'), findsWidgets);
          if (mode == 'cancel') {
            expect(find.textContaining('Fixture project'), findsOneWidget);
            await tap('Cancel');
          } else {
            expect(find.textContaining('/2/fixture'), findsOneWidget);
            await tap('Accept folder');
          }
        }
        expect(api.sent, ['shares/links/accept']);
        expect(state.project, 'nlp');
        expect(find.textContaining('Fixture refresh failed'), findsOneWidget);
        await tap('Retry');
        expect(find.textContaining('Fixture refresh failed'), findsNothing);
        expect(api.sent, hasLength(1));
      },
    );
    journey(
      'Module prerequisites and workflow replacement preserve unrelated settings',
      (t, tap) async {
        final api = WorkspaceActions();
        final options = JobOptions()
          ..applicationName = 'example'
          ..common = [
            {
              'name': 'modules',
              'type': 'modules',
              'supportedModules': <Json>[
                {
                  'name': 'solver',
                  'dependsOn': [
                    ['base'],
                    ['alt'],
                  ],
                },
                {'name': 'base'},
                {'name': 'alt'},
              ],
            },
            {
              'name': 'run',
              'type': 'workflow',
              'defaultValue': <String, dynamic>{
                'job': 'echo first',
                'inputs': <Json>[
                  {'name': 'extra', 'type': 'text'},
                ],
              },
            },
          ];
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: Configuration(
                  options,
                  {
                    'category': {'provider': 'demo'},
                  },
                  api: api,
                  project: 'nlp',
                  workspace: 'Language lab',
                  mounts: false,
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        await tap('Choose module');
        await tap('solver');
        await tap('alt');
        expect(options.values['modules']['modules'], ['alt', 'solver']);
        await t.fillControl(
          find.widgetWithText(TextFormField, 'Job script'),
          'echo edited',
        );
        for (final approve in [false, true]) {
          await tap('Load workflow');
          expect(find.text('Wrong app'), findsNothing);
          await tap('Batch example');
          await tap(approve ? 'Confirm' : 'Cancel');
          expect(
            options.values['run']['specification']['job'],
            approve ? 'echo batch' : 'echo edited',
          );
          expect(options.values.containsKey('extra'), !approve);
          expect(options.values['modules']['modules'], ['alt', 'solver']);
        }
        await tap('Load workflow');
        await tap('Application default');
        await tap('Confirm');
        expect(options.values['run']['specification']['job'], 'echo first');
        expect(api.sent, isEmpty);
      },
    );
    journey('Favorite to removal and folder sharing with read or edit access', (
      t,
      tap,
    ) async {
      final api = WorkspaceActions();
      await openWorkspace(t, api, 5);
      await tap('Beta');
      Future<void> action(String name) async {
        await t.tapControl(
          find.descendant(
            of: find.widgetWithText(ListTile, 'item-alpha'),
            matching: find.byTooltip('Actions'),
          ),
        );
        await tap(name);
      }

      await action('Favorite');
      await tap('Add favorite');
      expect(api.metadata!['fileId'], '/2/item-alpha');
      expect(api.metadata!['metadata']['document'], {'favorite': true});
      await tap('Favorites');
      expect(find.text('/2/item-alpha'), findsOneWidget);
      await t.tapControl(find.byTooltip('Remove favorite'));
      await tap('Remove favorite');
      expect(api.sent, ['files/metadata', 'files/metadata/nlp/favorite-id']);
      await tap('Files');
      for (final level in ['Read only', 'Read and write']) {
        await action('Share folder');
        await t.fillControl(find.byType(TextFormField), 'friend');
        await tap('Continue');
        await tap(level);
        expect(find.textContaining('friend · $level'), findsOneWidget);
        await tap('Share folder');
        expect(api.shared.last['permissions'], [
          'READ',
          if (level == 'Read and write') 'EDIT',
        ]);
        expect(api.shared.last['sourceFilePath'], '/2/item-alpha');
      }
      expect(api.shared, hasLength(2));
    });
    journey('All workspaces sort by workspace then restore default ordering', (
      t,
      tap,
    ) async {
      await openWorkspace(t, Preview(), 1);
      await tap('Switch workspace');
      await tap('All workspaces');
      await tap('Running');
      await tap('Filters & sort');
      await tap('Default');
      await t.tapControl(find.text('Workspace').last);
      await tap('Apply');
      expectOrder(t, ['Corpus analysis', 'Segmentation', 'Model training']);
      await t.tapControl(find.widgetWithIcon(OutlinedButton, Icons.tune).first);
      await tap('Reset');
      expect(find.text('Filters & sort'), findsOneWidget);
      expect(find.text('Corpus analysis'), findsOneWidget);
    });
    journey(
      'Notification job chooser removes duplicates and rejects a different workspace',
      (t, tap) async {
        final api = WorkspaceActions();
        final dynamic state = await openWorkspace(t, api, 0);
        Future<void> trigger() async {
          state.routeNotification(<String, dynamic>{
            'type': 'JOB',
            'meta': <String, dynamic>{
              'jobIds': [23, '23', 42, 'bad'],
            },
          });
          await t.pumpAndSettle();
          expect(
            find.widgetWithText(SimpleDialogOption, '#23'),
            findsOneWidget,
          );
          expect(find.byType(SimpleDialogOption), findsNWidgets(2));
          await t.tapControl(find.widgetWithText(SimpleDialogOption, '#42'));
        }

        api.stale = true;
        await trigger();
        expect(find.textContaining('Cannot verify this item'), findsOneWidget);
        expect(find.byType(JobView), findsNothing);
        api.stale = false;
        await trigger();
        expect(find.byType(JobView), findsOneWidget);
        expect(find.textContaining('Selected fixture'), findsWidgets);
        await t.pageBack();
        await t.pumpAndSettle();
        expect(state.project, 'nlp');
        expect(api.sent, isEmpty);
      },
    );
    journey(
      'Same-name workspaces, invalid threshold, decimal input, pause and restore',
      (t, tap) async {
        final d = FixtureAlerts();
        addTearDown(d.dispose);
        await t.pumpWidget(
          MaterialApp(home: Scaffold(body: d.tile({'a': 'Lab', 'b': 'Lab'}))),
        );
        await tap('System alerts');
        await tap('Add alert');
        await tap('Lab · a');
        await tap('Lab · b');
        await tap('Job time left (min)');
        await tap('Storage quota left (%)');
        await t.fillControl(find.byType(TextFormField), '101');
        await tap('Save alert');
        expect(d.saved, isEmpty);
        expect(find.textContaining('100'), findsWidgets);
        await t.fillControl(find.byType(TextFormField), '12,5');
        await tap('Enabled');
        await tap('Save alert');
        final r = d.rules.all.single;
        expect(r.project, 'b');
        expect(r.enabled, isFalse);
        expect(r.metric, Metric.storagePercent);
        expect(r.below, 12.5);
        await tap(r.label);
        await tap('Enabled');
        await tap('Cancel');
        expect(d.rules.all.single.enabled, isFalse);
        await tap(r.label);
        await tap('Enabled');
        await tap('Save alert');
        final loaded = AlertRules((_) async {})..restore(d.saved);
        expect(loaded.all.single.enabled, isTrue);
        expect(loaded.all.single.id, r.id);
        expect(loaded.all.single.project, 'b');
      },
    );
  }
}
