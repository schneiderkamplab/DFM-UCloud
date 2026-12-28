import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/allocation.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';

class _LaunchFixture extends Preview {
  Completer<Json>? delayed;
  int calls = 0;
  bool unknown = false;
  bool failNext = false;
  bool pagination = false, failedOnce = false;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    expect(project, 'lab');
    if (path == 'files/browse' && pagination && query['path'] == '/1') {
      expect(body, isNull);
      if (!failedOnce) {
        failedOnce = true;
        throw Problem('Fixture failure');
      }
      if (query['next'] == null) {
        return {
          'items': [
            {
              'id': '/2/other',
              'status': {'type': 'DIRECTORY'},
            },
            {
              'id': '/1/file',
              'status': {'type': 'FILE'},
            },
            {
              'id': '/1/folder',
              'status': {'type': 'DIRECTORY'},
            },
          ],
          'next': 'page2',
        };
      }
      expect(query['next'], 'page2');
      if (failNext) throw Problem('Fixture unavailable');
      return {
        'items': [
          {
            'id': '/1/paged',
            'status': {'type': 'DIRECTORY'},
          },
        ],
      };
    }
    if (path == 'jobs/retrieve') {
      final job = Preview.job('74', 'Analysis', 'Ubuntu', 'RUNNING');
      job['specification']['openedFile'] = '/1/start.sh';
      job['specification']['resources'] = [
        {'type': 'file', 'path': '/77/inputs', 'readOnly': true},
      ];
      return job;
    }
    if (path == 'jobs' && delayed != null) {
      calls++;
      return delayed!.future;
    }
    if (path == 'jobs' && unknown) throw Problem('Response unavailable.');
    return super.request(path, project: project, body: body, query: query);
  }
}

void main() {
  Future<void> tap(WidgetTester t, String label) async {
    final f = find.text(label).last;
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets(
    'Folder browser retries, scopes pages and cancels without changing mounts',
    (t) async {
      final api = _LaunchFixture()..pagination = true;
      await t.pumpWidget(
        MaterialApp(home: Launch(api, 'lab', 'Example lab', sourceId: '74')),
      );
      await t.pumpAndSettle();
      await tap(t, 'Add folder');
      await tap(t, 'Browse folders');
      await tap(t, 'Research data');
      await tap(t, 'Retry');
      api.failNext = true;
      await tap(t, 'Load more');
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Use entire drive'),
            )
            .onPressed,
        isNotNull,
      );
      api.failNext = false;
      await tap(t, 'Retry');
      expect(find.text('file'), findsNothing);
      expect(find.text('other'), findsNothing);
      expect(find.text('folder'), findsOneWidget);
      await tap(t, 'paged');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('folder'), findsOneWidget);
      await tap(t, 'Load more');
      await tap(t, 'paged');
      await tap(t, 'Use folder');
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Folders · 1'), findsOneWidget);
      expect(find.text('Research data / paged'), findsNothing);
      expect(api.jobs, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('JSON edits are validated and applied together', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 800);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: Launch(_LaunchFixture(), 'lab', 'Example lab', sourceId: '74'),
      ),
    );
    await t.pumpAndSettle();
    await tap(t, 'Edit JSON');
    await t.enterText(
      find.byType(TextField).last,
      '{"threads":{"type":"integer","value":7}}',
    );
    await tap(t, 'Resources');
    await t.enterText(find.byType(TextField).last, '[{');
    await t.pumpAndSettle();
    expect(find.textContaining('Line 1'), findsOneWidget);
    expect(
      t
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Apply to draft'),
          )
          .onPressed,
      isNull,
    );
    await tap(t, 'Restore section');
    await t.enterText(
      find.byType(TextField).last,
      '[{"type":"file","path":"/2/jobs","readOnly":false}]',
    );
    await t.pumpAndSettle();
    await tap(t, 'Apply to draft');
    expect(find.text('Shared results / jobs'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    await tap(t, 'Edit JSON');
    await t.enterText(find.byType(TextField).last, '{}');
    await t.pumpAndSettle();
    await tap(t, 'Discard edits');
    await tap(t, 'Confirm');
    expect(find.text('7'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Added folders are writable and existing access stays unchanged',
    (t) async {
      final api = _LaunchFixture();
      await t.pumpWidget(
        MaterialApp(home: Launch(api, 'lab', 'Example lab', sourceId: '74')),
      );
      await t.pumpAndSettle();
      final add = find.text('Add folder');
      await t.ensureVisible(add);
      await t.pumpAndSettle();
      await t.tap(add);
      await t.pumpAndSettle();
      expect(
        t
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Read & write'))
            .selected,
        isTrue,
      );
      await tap(t, 'Browse folders');
      await tap(t, 'Research data');
      await tap(t, 'input');
      await tap(t, 'sample');
      await tap(t, 'Use folder');
      await tap(t, 'Save folder');
      expect(find.text('Research data / input / sample'), findsOneWidget);
      expect(find.text('Read only'), findsOneWidget);
      expect(find.text('Read & write'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  test(
    'Estimate uses priced nodes, elapsed billing periods and MIG fraction',
    () {
      final category = {
        'name': 'g',
        'provider': 'test',
        'productType': 'COMPUTE',
        'accountingFrequency': 'PERIODIC_MINUTE',
        'accountingUnit': {'name': 'GPU', 'displayFrequencySuffix': true},
      };
      final product = {
        'category': category,
        'price': 1,
        'fraction': {'numerator': 1, 'denominator': 4},
      };
      final wallet = Allocation.from({
        'paysFor': category,
        'activeUsage': 60,
        'activeQuota': 600,
      });
      expect(
        launchImpact(product, 2, 7200, wallet),
        'Est. 1 GPU-hours · 9 GPU-hours remaining',
      );
      expect(
        launchImpact({'category': category}, 2, 7200, null),
        'Cost unavailable · Balance unavailable',
      );
    },
  );
  for (final width in [320.0, 1180.0]) {
    testWidgets('Configure, edit review and preserve the draft at $width', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 800);
      addTearDown(t.view.reset);
      final api = _LaunchFixture();
      await t.pumpWidget(MaterialApp(home: Launch(api, 'lab', 'Example lab')));
      await t.pumpAndSettle();
      expect(find.text('Recently used in this workspace'), findsOneWidget);
      await tap(t, 'Terminal Ubuntu · terminal-ubuntu');
      await tap(t, 'Compare machines');
      await tap(t, 'GPU');
      expect(find.textContaining('No matching machines'), findsOneWidget);
      await tap(t, 'CPU only');
      await tap(t, 'ucloud / uc / uc-4');
      await tap(t, 'Use machine');
      await t.enterText(find.widgetWithText(TextFormField, 'Hours'), '0');
      await t.pumpAndSettle();
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Review launch'),
            )
            .onPressed,
        isNull,
      );
      await t.enterText(find.widgetWithText(TextFormField, 'Hours'), '5');
      await tap(t, 'Enable SSH');
      await tap(t, 'Change version');
      await t.enterText(
        find.widgetWithText(TextField, 'Exact version'),
        'Nov2026',
      );
      await tap(t, 'Use version');
      await tap(t, 'Review launch');
      expect(find.textContaining('5h 0m 0s'), findsWidgets);
      expect(find.textContaining('Nov2026'), findsOneWidget);
      expect(find.text('SSH on'), findsOneWidget);
      await tap(t, 'Edit');
      expect(find.text('Advanced settings'), findsOneWidget);
      expect(api.jobs, isEmpty);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'Clone keeps its opened file and checks unlisted drives before review',
    (t) async {
      final api = _LaunchFixture()..unknown = true;
      await t.pumpWidget(
        MaterialApp(home: Launch(api, 'lab', 'Example lab', sourceId: '74')),
      );
      await t.pumpAndSettle();
      await tap(t, 'Review launch');
      expect(find.text('Unlisted drive'), findsOneWidget);
      await tap(t, 'Cancel');
      expect(api.jobs, isEmpty);
      await tap(t, 'Review launch');
      await tap(t, 'Confirm');
      expect(find.text('Open file · /1/start.sh'), findsOneWidget);
      await tap(t, 'Start job');
      expect(find.textContaining('Check Jobs before retrying'), findsOneWidget);
      await tap(t, 'Save settings as draft');
      expect(find.textContaining('Settings saved.'), findsOneWidget);
      expect(find.text('Review launch'), findsNothing);
    },
  );

  for (final success in [true, false]) {
    testWidgets('Back while submitting preserves result $success', (t) async {
      final api = _LaunchFixture()..delayed = Completer<Json>();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () => Navigator.push(
                  c,
                  MaterialPageRoute(
                    builder: (_) =>
                        Launch(api, 'lab', 'Example lab', sourceId: '74'),
                  ),
                ),
                child: const Text('Go'),
              ),
            ),
          ),
        ),
      );
      await tap(t, 'Go');
      await tap(t, 'Review launch');
      await tap(t, 'Confirm');
      await t.tap(find.text('Start job'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      await t.binding.handlePopRoute();
      await t.pump();
      expect(find.textContaining('Submitting'), findsOneWidget);
      if (success) {
        api.delayed!.complete({
          'responses': [
            {'id': '89'},
          ],
        });
      } else {
        api.delayed!.completeError(Problem('Response unavailable.'));
      }
      await t.pumpAndSettle();
      expect(api.calls, 1);
      expect(
        find.textContaining(
          success ? 'Submitted' : 'Check Jobs before retrying',
        ),
        findsOneWidget,
      );
    });
  }

  testWidgets('Clone saves and restores unsent settings only on request', (
    t,
  ) async {
    final api = _LaunchFixture();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => Navigator.push(
                c,
                MaterialPageRoute(
                  builder: (_) =>
                      Launch(api, 'lab', 'Example lab', sourceId: '74'),
                ),
              ),
              child: const Text('Go'),
            ),
          ),
        ),
      ),
    );
    await tap(t, 'Go');
    await t.enterText(find.widgetWithText(TextFormField, 'Hours'), '7');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await tap(t, 'Save draft');
    await tap(t, 'Go');
    await tap(t, 'Resume draft');
    await t.enterText(find.widgetWithText(TextFormField, 'Hours'), '9');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await tap(t, 'Discard unsaved changes');
    await tap(t, 'Go');
    await tap(t, 'Resume draft');
    await tap(t, 'Review launch');
    await tap(t, 'Confirm');
    expect(find.textContaining('7h 15m 0s'), findsWidgets);
    expect(api.jobs, isEmpty);
  });
}
