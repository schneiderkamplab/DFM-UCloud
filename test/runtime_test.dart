import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/agent.dart';
import 'package:ucloud_app/cloud.dart';

class Backend extends Preview {
  int expiry = DateTime.now()
      .add(const Duration(hours: 4))
      .millisecondsSinceEpoch;
  bool lose = false, reduce = true, edit = true;
  String state = 'RUNNING';
  final writes = <Json>[];
  Json get job => {
    'id': '41',
    'owner': {'project': 'lab'},
    'permissions': {
      'myself': [if (edit) 'EDIT'],
    },
    'specification': {'name': 'Research', 'replicas': 4},
    'status': {
      'state': state,
      'expiresAt': expiry,
      'resolvedApplication': {
        'invocation': {
          'tool': {
            'tool': {
              'description': {'backend': 'DOCKER'},
            },
          },
        },
      },
      'resolvedSupport': {
        'support': <String, dynamic>{
          'docker': <String, dynamic>{
            'timeExtension': true,
            if (reduce) 'timeReduction': true,
          },
        },
      },
    },
  };
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    expect(project, 'lab');
    if (path == 'jobs/retrieve') return job;
    expect(path, 'jobs/extend');
    final item = body!['items'].single;
    writes.add(item);
    final d = item['requestedTime'];
    expiry += Duration(hours: d['hours'], minutes: d['minutes']).inMilliseconds;
    if (lose) throw Problem('Response missing');
    return {
      'responses': [{}],
    };
  }
}

void main() {
  test(
    'One sign, presets, bounds, permissions and explicit reduction capability',
    () {
      expect(signedMinutes('-1', '30'), -90);
      expect(signedMinutes('0', '30', subtract: true), -30);
      for (final h in [1, 8, 24, -2]) {
        expect(signedMinutes('$h', '0'), h * 60);
      }
      for (final pair in [
        ('0', '0'),
        ('1', '60'),
        ('-2', '-1'),
        ('8761', '0'),
        ('foo', '4'),
      ]) {
        expect(() => signedMinutes(pair.$1, pair.$2), throwsA(isA<Problem>()));
      }
      final b = Backend()..reduce = false;
      RuntimeTarget read() => RuntimeTarget.from(b.job, '41', 'lab');
      expect(() => read().proposed(-120, 0), throwsA(isA<Problem>()));
      b.reduce = true;
      expect(
        () => read().proposed(-120, b.expiry - 7200000),
        throwsA(isA<Problem>()),
      );
      for (final d in [
        DateTime.utc(2026, 3, 29),
        DateTime.utc(2026, 10, 25),
        DateTime.utc(2026, 12, 31, 23),
      ]) {
        b.expiry = d.millisecondsSinceEpoch;
        expect(read().proposed(90, 0) - b.expiry, 5400000);
      }
      b.edit = false;
      expect(read, throwsA(isA<Problem>()));
      b.edit = true;
      b.state = 'SUCCESS';
      expect(read, throwsA(isA<Problem>()));
      expect(b.writes, isEmpty);
    },
  );
  test('Unknown, unavailable and limited backends fail closed', () {
    final backend = Backend();
    final job = backend.job;
    RuntimeTarget resolve() => RuntimeTarget.from(job, '41', 'lab');
    final support = job['status']['resolvedSupport']['support'] as Json;
    support['docker']['maxTimeExtensionMinutes'] = 60;
    expect(() => resolve().proposed(90, 0), throwsA(isA<Problem>()));
    for (final flags in [
      <String, dynamic>{'timeExtension': false},
      <String, dynamic>{},
      null,
    ]) {
      support['docker'] = flags;
      expect(resolve, throwsA(isA<Problem>()));
    }
    expect(backend.writes, isEmpty);
  });
  test('MCP confirmation defaults, separate waivers and replay', () async {
    final b = Backend();
    for (final waiver in [
      <String>{},
      {AgentJobs.extend},
      {AgentJobs.stop},
      {AgentJobs.shorten},
    ]) {
      final opened = <JobRequest>[];
      final access = AgentJobs(
        waived: waiver,
        runtimeReview: (r) async {
          opened.add(r);
          return '41';
        },
      );
      final view = AgentView('Lab', true, [b.job], [], DateTime.now());
      for (final tool in [AgentJobs.extend, AgentJobs.shorten]) {
        final args = {
          'jobId': '41',
          'requestId': tool,
          'hours': tool == AgentJobs.extend ? 1 : -1,
          'minutes': 30,
        };
        access.call(tool, args, view);
        await access.completion(tool);
        expect(opened.last.automatic, waiver.contains(tool));
        expect(access.call(tool, args, view)['state'], 'submitted');
        expect(
          access.valid(tool, {
            ...args,
            'hours': tool == AgentJobs.extend ? -1 : 1,
          }),
          false,
        );
      }
      expect(opened, hasLength(2));
    }
  });
  testWidgets(
    'Narrow runtime controls with large text and keyboard keep review accessible',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 680);
      t.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        t.view.resetViewInsets();
        t.platformDispatcher.clearTextScaleFactorTestValue();
      });
      final api = Backend();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () => reviewRuntime(
                  c,
                  api,
                  'lab',
                  'Example lab',
                  '41',
                  authorized: () => true,
                ),
                child: const Text('Go'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        await t.ensureVisible(find.text(label));
        await t.pumpAndSettle();
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }

      await tap('Go');
      await tap('Custom');
      t.view.viewInsets = const FakeViewPadding(bottom: 290);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, '-1');
      await t.pumpAndSettle();
      expect(find.text('Review shortening').hitTestable(), findsOneWidget);
      t.view.resetViewInsets();
      await tap('Review shortening');
      expect(find.text('New expiry'), findsOneWidget);
      await tap('Edit');
      expect(
        t.widget<TextField>(find.byType(TextField).first).controller!.text,
        '1',
      );
      await tap('Cancel');
      expect(api.writes, isEmpty);
    },
  );
  for (final negative in [true, false]) {
    testWidgets('Review detects expiry changes and never replays $negative', (
      t,
    ) async {
      final b = Backend()..lose = negative;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () => reviewRuntime(
                  c,
                  b,
                  'lab',
                  'Lab',
                  '41',
                  authorized: () => true,
                ),
                child: const Text('Go'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      b.edit = false;
      await tap(find.text('Go'));
      expect(find.text('Edit access required.'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      await tap(find.text('Back to job'));
      b.edit = true;
      await tap(find.text('Go'));
      await tap(find.text('+8 h'));
      await tap(find.text('Review extension'));
      expect(find.textContaining('32.00 node-hours'), findsOneWidget);
      await tap(find.text('Cancel'));
      expect(b.writes, isEmpty);
      await tap(find.text('Go'));
      await tap(find.text('Custom'));
      await t.enterText(find.byType(TextField).last, '30');
      if (negative) await tap(find.text('Shorten'));
      await tap(find.text(negative ? 'Review shortening' : 'Review extension'));
      final submit = find.text(negative ? 'Shorten job' : 'Extend job');
      b.expiry += 60000;
      await tap(submit);
      expect(b.writes, isEmpty);
      expect(find.textContaining('expiry changed'), findsOneWidget);
      await tap(submit);
      expect(b.writes.single['requestedTime'], {
        'hours': negative ? -1 : 1,
        'minutes': negative ? -30 : 30,
        'seconds': 0,
      });
      if (negative) {
        await tap(find.text('Check job'));
      }
      expect(find.text('Go'), findsOneWidget);
      expect(b.writes, hasLength(1));
      if (negative) {
        await tap(find.text('Go'));
        await tap(find.text('Review extension'));
        await tap(find.text('Extend job'));
        b.state = 'SUCCESS';
        await tap(find.text('Check job'));
        expect(find.textContaining('Job state · SUCCESS'), findsOneWidget);
        expect(find.text('Check job'), findsNothing);
        expect(b.writes, hasLength(2));
        await tap(find.text('Back to job'));
      }
    });
  }
}
