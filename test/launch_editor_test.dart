import 'dart:async';

import 'fixture_controls.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/allocation.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';

class _LaunchFixture extends Preview {
  Completer<Json>? delayed;
  int calls = 0;
  bool providerForm = false;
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
    if (project != 'lab') throw StateError('Unexpected fixture scope');
    if (providerForm && path == 'hpc/apps/byNameAndVersion') {
      return {
        ...await super.request(path, project: project, query: query),
        'invocation': {
          'tool': {
            'tool': {
              'description': {'backend': 'UCX'},
            },
          },
        },
      };
    }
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

class _IpLaunch extends _LaunchFixture {
  final creates = <Json>[];
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (project != 'lab') throw StateError('Unexpected fixture scope');
    if (path == 'jobs/requestDynamicParameters') {
      return {
        'parametersByProvider': {
          'ucloud': [
            {'name': 'address', 'type': 'network_ip', 'title': 'Public IP'},
          ],
        },
      };
    }
    if (path == 'networkips/retrieveProducts') {
      return {
        'productsByProvider': {
          'ucloud': [
            {
              'product': {
                'name': 'address',
                'price': 1500000,
                'category': {
                  'name': 'ip',
                  'provider': 'ucloud',
                  'accountingFrequency': 'PERIODIC_DAY',
                  'accountingUnit': {'name': 'Credits', 'floatingPoint': true},
                },
              },
              'support': {
                'enabled': true,
                'firewall': {'enabled': true},
              },
            },
          ],
        },
      };
    }
    if (path == 'networkips/browse') {
      return {
        'items': [
          if (creates.isNotEmpty)
            {
              'id': '71',
              'specification': creates.single,
              'status': {
                'state': 'READY',
                'ipAddress': '192.0.2.1',
                'boundTo': [],
              },
            },
        ],
      };
    }
    if (path == 'networkips') {
      creates.add(body!['items'].single as Json);
      return {
        'responses': [
          {'id': '71'},
        ],
      };
    }
    return super.request(path, project: project, body: body, query: query);
  }
}

Future<void> tap(WidgetTester t, String label) =>
    t.tapControl(find.text(label).last);

void registerIpLaunch() {
  testWidgets(
    'New IP survives cancelling launch review without resetting the job',
    (t) async {
      final api = _IpLaunch();
      Finder field(String label) => find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == label,
        description: label,
      );

      await t.pumpWidget(
        MaterialApp(
          home: Launch(
            api,
            'lab',
            'Example lab',
            initialApp: 'terminal-ubuntu',
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.pump(const Duration(milliseconds: 450));
      await t.waitForControl(field('Hours'));
      Future<void> fill(String name, String value) async {
        final input = field(name);
        await t.waitForControl(input);
        await t.ensureVisible(input);
        await t.pumpAndSettle();
        await t.tapControl(input);
        await t.enterText(input, value);
        await t.pump(const Duration(milliseconds: 350));
        await t.pumpAndSettle();
        expect(
          t
              .widget<EditableText>(
                find.descendant(of: input, matching: find.byType(EditableText)),
              )
              .controller
              .text,
          value,
        );
      }

      await fill('Hours', '7');
      await tap(t, 'Compare machines');
      await tap(t, 'ucloud / uc / uc-4');
      await tap(t, 'Use machine');
      await tap(t, 'Public IP');
      await tap(t, 'Create resource');
      await t.tapControl(find.byType(SimpleDialogOption));
      await t.pumpAndSettle();
      await tap(t, 'Review rules');
      await t.waitForControl(find.textContaining('Add at least one port'));
      expect(find.textContaining('Add at least one port'), findsOneWidget);
      await tap(t, 'SSH · 22');
      await t.waitForControl(find.text('TCP 22'));
      expect(
        t
            .widget<ActionChip>(find.widgetWithText(ActionChip, 'SSH · 22'))
            .onPressed,
        isNull,
      );
      await t.tapControl(find.byTooltip('Remove TCP 22'));
      await fill('First port', '8443');
      await tap(t, 'Add rule');
      await t.waitForControl(find.text('TCP 8443'));
      await fill('First port', '8400');
      await fill('Last (optional)', '8443');
      await tap(t, 'Review rules');
      await t.waitForControl(find.text('Overlapping TCP ranges.'));
      expect(find.text('Overlapping TCP ranges.'), findsOneWidget);
      await tap(t, 'UDP');
      await fill('Last (optional)', '8450');
      await tap(t, 'Add rule');
      await t.waitForControl(find.text('UDP 8400-8450'));
      expect(find.text('UDP 8400-8450'), findsOneWidget);
      await t.ensureVisible(find.byTooltip('Remove UDP 8400-8450'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Remove UDP 8400-8450'));
      await t.pumpAndSettle();
      await tap(t, 'Review rules');
      await t.waitForControl(find.textContaining('Open ports · TCP 8443'));
      expect(find.textContaining('Open ports · TCP 8443'), findsOneWidget);
      await t.waitForControl(find.textContaining('1.5 Credits per day'));
      expect(find.textContaining('1.5 Credits per day'), findsOneWidget);
      expect(api.creates, isEmpty);
      await tap(t, 'Confirm');
      await tap(t, '192.0.2.1');
      await t.waitForControl(find.textContaining('Public IP #71'));
      expect(find.textContaining('Public IP #71'), findsOneWidget);
      await tap(t, 'Review launch');
      await t.waitForControl(find.textContaining('Public IP #71'));
      expect(find.textContaining('Public IP #71'), findsOneWidget);
      await t.waitForControl(find.textContaining('7h 0m 0s'));
      expect(find.textContaining('7h 0m 0s'), findsWidgets);
      await tap(t, 'Cancel');
      await t.waitForControl(find.textContaining('Public IP #71'));
      expect(find.textContaining('Public IP #71'), findsOneWidget);
      await t.waitForControl(find.text('71'));
      expect(find.text('71'), findsOneWidget);
      expect(api.creates, hasLength(1));
      expect(api.creates.single['firewall'], {
        'openPorts': [
          {'start': 8443, 'end': 8443, 'protocol': 'TCP'},
        ],
      });
      expect(api.jobs, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
}

void registerGuidedLaunch({bool native = false}) {
  testWidgets(
    'Guided launch keeps access and machine through review',
    (t) async {
      if (!native) {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(340, 780);
        addTearDown(t.view.reset);
      }
      final api = _LaunchFixture();
      await t.pumpWidget(MaterialApp(home: Launch(api, 'lab', 'Example lab')));
      await t.pumpAndSettle();
      await tap(t, 'Guided launch');
      await tap(t, 'Terminal Ubuntu · terminal-ubuntu');
      await tap(t, 'Compare machines');
      await tap(t, 'ucloud / uc / uc-4');
      await tap(t, 'Use machine');
      await t.enterText(find.widgetWithText(TextFormField, 'Hours'), '5');
      await tap(t, 'Job access');
      await tap(t, 'Enable SSH');
      expect(find.textContaining('Check Access'), findsOneWidget);
      await tap(t, 'Folders');
      await tap(t, 'Back');
      expect(
        t
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, 'Enable SSH'),
            )
            .value,
        isTrue,
      );
      await tap(t, 'Folders');
      await tap(t, 'Review launch');
      expect(find.textContaining('5h 0m 0s'), findsWidgets);
      expect(find.text('SSH on'), findsOneWidget);
      await tap(t, 'Edit');
      await tap(t, 'Full editor');
      expect(find.text('Enable SSH'), findsOneWidget);
      expect(api.jobs, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
    variant: native
        ? const DefaultTestVariant()
        : TargetPlatformVariant.all(excluding: {TargetPlatform.fuchsia}),
  );
}

void main() {
  registerGuidedLaunch();
  registerIpLaunch();
  testWidgets('A provider form cannot use standard submission', (t) async {
    final api = _LaunchFixture()..providerForm = true;
    await t.pumpWidget(
      MaterialApp(
        home: Launch(api, 'lab', 'Example lab', initialApp: 'terminal-ubuntu'),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Provider-managed form'), findsOneWidget);
    expect(find.text('Review launch'), findsNothing);
    expect(api.calls, 0);
  });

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
  testWidgets('A personal setting opens in a new editor without submitting', (
    t,
  ) async {
    final api = _LaunchFixture();
    Future<void> start() async {
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(MaterialApp(home: Launch(api, 'lab', 'Example lab')));
      await t.pumpAndSettle();
    }

    await start();
    await tap(t, 'Terminal Ubuntu · terminal-ubuntu');
    await t.enterText(find.widgetWithText(TextFormField, 'Hours'), '7');
    await tap(t, 'Save settings');
    await t.enterText(
      find.widgetWithText(TextFormField, 'Settings name'),
      'Fixture template',
    );
    await tap(t, 'Review');
    await tap(t, 'Confirm');
    await start();
    await tap(t, 'My saved settings');
    await tap(t, 'Fixture template');
    expect(find.text('7'), findsWidgets);
    expect(api.calls, 0);
    await t.pumpWidget(const SizedBox());
  });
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
