import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';

class History extends Preview {
  final past = Preview.job('51', 'Experiment', 'Shell', 'SUCCESS');
  final pages = <String?>[];
  Json? submitted;
  final retrieved = <String?>[];
  bool fail = false;
  History() {
    past['specification'].addAll({
      'hostname': 'compute',
      'openedFile': '/1/start.sh',
      'application': {'name': 'Shell', 'version': '2'},
      'parameters': {
        'startup': {'type': 'text', 'value': './start.sh'},
      },
      'resources': [
        {
          'type': 'file',
          'path': '/1/data',
          'readOnly': true,
          'mountPath': '/work',
        },
      ],
    });
  }
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'jobs/browse' && !query.containsKey('filterState')) {
      pages.add(query['next']);
      if (fail) throw Problem('Unavailable');
      if (query['next'] == 'older') {
        return {
          'items': [past, Preview.job('55', 'Timeout', 'Shell', 'EXPIRED')],
        };
      }
      return {
        'items': [
          past,
          Preview.job('52', 'Stopped', 'Shell', 'FAILURE'),
          for (final state in ['RUNNING', 'IN_QUEUE', 'SUSPENDED', 'CANCELING'])
            Preview.job(state, 'Active', 'Shell', state),
        ],
        'next': 'older',
      };
    }
    if (path == 'jobs/retrieve' && query['id'] == '51') {
      expect(query['includeParameters'], 'true');
      retrieved.add(project);
      return past;
    }
    if (path == 'jobs') submitted = body!['items'].single;
    return super.request(path, project: project, body: body, query: query);
  }
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  Future<void> tap(WidgetTester t, String label) async {
    final target = find.text(label);
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  Future<void> open(WidgetTester t, History api) async {
    await t.pumpWidget(MaterialApp(home: Home(api, () {})));
    await t.pumpAndSettle();
    if (find.text('Jobs').evaluate().isEmpty) {
      await t.tap(find.byTooltip('Navigation'));
      await t.pumpAndSettle();
    }
    await tap(t, 'Jobs');
    expect(api.pages, isEmpty);
    await tap(t, 'Past');
  }

  test('Archive destinations reject ambiguous paths and unknown formats', () {
    for (final format in archiveFormats.entries) {
      final spec = <String, dynamic>{
        'application': {'name': 'archiver'},
        'openedFile': '/1/scripts/input',
        'parameters': {
          'format': {'type': 'text', 'value': format.key},
        },
      };
      expect(
        ArchiveTarget.fromSpec(spec)?.destination,
        '/1/scripts/input${format.value}',
      );
      expect(
        ArchiveTarget.fromSpec({
          ...spec,
          'parameters': {'format': 'unknown'},
        }),
        isNull,
      );
      for (final path in ['/1', '/1/../input', '/1//input']) {
        expect(ArchiveTarget.fromSpec({...spec, 'openedFile': path}), isNull);
      }
    }
  });
  for (final extract in [true, false]) {
    testWidgets(
      'Finished archive job opens the parent folder · extraction $extract',
      (t) async {
        final api = History();

        api.past['specification'].addAll({
          'application': {
            'name': extract ? 'unarchiver' : 'archiver',
            'version': '1',
          },
          'openedFile': extract ? '/1/scripts/raw.zip' : '/1/scripts/raw',
          'parameters': {
            if (!extract) 'format': {'type': 'text', 'value': 'ZIP'},
          },
        });

        await open(t, api);

        final settings = find.descendant(
          of: find.byKey(const ValueKey<(String?, String)>((null, '51'))),
          matching: find.text('Settings'),
        );
        await t.ensureVisible(settings);
        await t.tap(settings);
        await t.pumpAndSettle();
        final title = extract ? 'Extraction finished' : 'Compression finished';
        expect(
          find.textContaining(
            extract
                ? 'Extract into · /1/scripts'
                : 'Expected archive · /1/scripts/raw.zip',
          ),
          findsOneWidget,
        );
        await tap(t, title);
        expect(find.text('start.sh'), findsOneWidget);
        expect(api.submitted, isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'All workspaces keeps duplicate job IDs scoped when inspecting settings',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1100, 1500));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = History();
      await open(t, api);
      await tap(t, 'Switch workspace');
      await tap(t, 'All workspaces');
      expect(find.text('Experiment'), findsAtLeastNWidgets(2));
      final tile = find.byKey(const ValueKey<(String?, String)>(('nlp', '51')));
      await t.tap(find.descendant(of: tile, matching: find.text('Settings')));
      await t.pumpAndSettle();
      expect(api.retrieved, ['nlp']);
      expect(api.submitted, isNull);
      await tap(t, 'Active');
      expect(find.text('All workspaces'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Switching tabs preserves loaded history, outcome and shared search',
    (t) async {
      final api = History();
      await open(t, api);
      await t.enterText(find.byType(TextField).first, 'Shell');
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Load older jobs'),
        180,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tap(t, 'Load older jobs');
      await t.ensureVisible(find.text('Expired').first);
      await t.pumpAndSettle();
      await t.tap(find.text('Expired').first);
      await t.pumpAndSettle();
      expect(find.text('Timeout'), findsOneWidget);
      expect(find.text('Experiment'), findsNothing);
      await tap(t, 'Active');
      expect(find.text('Shell'), findsOneWidget);
      await t.enterText(find.byType(TextField).first, '#41');
      await t.pumpAndSettle();
      expect(find.text('Model training'), findsOneWidget);
      expect(find.text('Data preparation'), findsNothing);
      await t.enterText(find.byType(TextField).first, 'absent-job');
      await t.pumpAndSettle();
      await tap(t, 'Clear all filters');
      expect(find.text('Data preparation'), findsOneWidget);
      await t.enterText(find.byType(TextField).first, 'Shell');
      await t.pumpAndSettle();
      await tap(t, 'Past');
      expect(find.text('Shell'), findsOneWidget);
      expect(find.text('Timeout'), findsOneWidget);
      expect(find.text('Experiment'), findsNothing);
      expect(api.pages, [null, 'older']);
      expect(api.submitted, isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Settings uses the original source without submitting or exposing parameter values',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = History();
      await open(t, api);
      await t.tap(find.text('Settings').first);
      await t.pumpAndSettle();
      expect(find.text('Enabled'), findsOneWidget);
      expect(find.text('/1/data'), findsOneWidget);
      expect(find.text('/1/start.sh'), findsOneWidget);
      expect(find.text('./start.sh'), findsNothing);
      expect(find.text('2h 15m 0s'), findsOneWidget);
      await t.tap(find.text('Settings').first);
      await t.pumpAndSettle();
      expect(find.text('/1/data'), findsNothing);
      api.past['status']['state'] = 'RUNNING';
      await t.tap(find.text('Settings').first);
      await t.pumpAndSettle();
      expect(find.text('Settings unavailable · Retry'), findsOneWidget);
      expect(api.submitted, isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Phone layout reviews exported duration and warns about exclusive bindings',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(375, 812);
      addTearDown(t.view.reset);
      final api = History();
      final spec = api.past['specification'];
      api.past['status']['jobParametersJson'] = {
        'request': {'timeAllocation': spec.remove('timeAllocation')},
      };
      spec['resources'].add({'type': 'network_ip', 'id': 'example'});
      await open(t, api);
      await tap(t, 'Experiment');
      expect(
        find.textContaining('Excluded bindings: Public IP ('),
        findsOneWidget,
      );
      await tap(t, 'Review launch');
      expect(find.textContaining('2h 15m 0s'), findsOneWidget);
      await tap(t, 'Cancel');
      expect(api.submitted, isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('History is on demand, retryable, searchable and paginated', (
    t,
  ) async {
    final api = History()..fail = true;
    await open(t, api);
    api.fail = false;
    await tap(t, 'Retry history');
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('Stopped'), findsOneWidget);
    await tap(t, 'Load older jobs');
    expect(api.pages, [null, null, 'older']);
    expect(find.text('Experiment'), findsOneWidget);
    expect(find.text('Timeout'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'expired');
    await t.pumpAndSettle();
    expect(find.text('Experiment'), findsNothing);
    expect(find.text('Timeout'), findsOneWidget);
    expect(api.submitted, isNull);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('A changed job state blocks rerun before launch', (t) async {
    final api = History();
    await open(t, api);
    api.past['status']['state'] = 'RUNNING';
    await tap(t, 'Experiment');
    expect(find.text('Retry source lookup'), findsOneWidget);
    expect(find.text('Review launch'), findsNothing);
    expect(api.submitted, isNull);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Past restores the original settings and requires confirmation after edits',
    (t) async {
      final api = History();
      await open(t, api);
      await tap(t, 'Experiment');
      expect(find.text('compute'), findsOneWidget);
      expect(find.text('/1/start.sh'), findsOneWidget);
      expect(find.text('./start.sh'), findsOneWidget);
      final script = find.byKey(const ValueKey('option-startup'));
      await t.ensureVisible(script);
      await t.enterText(script, './alternate.sh');
      await tap(t, 'Review launch');
      expect(find.textContaining('startup · ./alternate.sh'), findsOneWidget);
      expect(find.textContaining('/1/data (read only)'), findsOneWidget);
      await tap(t, 'Cancel');
      expect(api.submitted, isNull);
      await tap(t, 'Review launch');
      await tap(t, 'Start job');
      final spec = api.past['specification'];
      for (final key in [
        'name',
        'hostname',
        'openedFile',
        'resources',
        'replicas',
        'product',
        'timeAllocation',
        'sshEnabled',
        'application',
      ]) {
        expect(api.submitted![key], spec[key], reason: key);
      }
      expect(
        api.submitted!['parameters']['startup']['value'],
        './alternate.sh',
      );
      expect(spec['parameters']['startup']['value'], './start.sh');
      expect(api.jobs, hasLength(1));
      await t.pumpWidget(const SizedBox());
    },
  );
}
