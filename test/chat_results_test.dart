import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/agent.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/observations.dart';
import 'package:ucloud_app/telemetry_plot.dart';

void main() {
  resultTests();
  testWidgets(
    'Example categories reflect access, including inherited restrictions',
    (t) async {
      String? choice;
      Future<void> show(bool linked) async {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ExamplePrompts(
                (
                  lifetime: null,
                  notifications: !linked,
                  details: true,
                  launches: false,
                  stops: false,
                  grants: !linked,
                  runtime: false,
                  waived: <String>{},
                  workspaces: {'a': 'Lab'},
                ),
                linked: linked,
                onChoose: (v) => choice = v,
              ),
            ),
          ),
        );
        await t.tap(find.byTooltip('Example prompts'));
        await t.pumpAndSettle();
      }

      await show(true);
      expect(find.text('Alerts'), findsNothing);
      expect(find.text('Grants'), findsNothing);
      await t.tap(find.text('Resources'));
      await t.pumpAndSettle();
      expect(find.text('Compare costs'), findsNothing);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      expect(choice, isNull);
      await show(false);
      expect(find.text('Alerts'), findsOneWidget);
      await t.tap(find.text('Grants'));
      await t.pumpAndSettle();
      await t.tap(find.text('Draft a renewal'));
      await t.pumpAndSettle();
      expect(choice, contains('Do not submit'));
    },
  );
}

void resultTests({bool native = false}) {
  testWidgets(
    'Only expanded calls render native results and verified actions',
    (t) async {
      final desktop = ![
        TargetPlatform.iOS,
        TargetPlatform.android,
      ].contains(defaultTargetPlatform);
      if (!native) {
        await t.binding.setSurfaceSize(Size(desktop ? 760 : 330, 720));
        addTearDown(() => t.binding.setSurfaceSize(null));
      }
      String? action;
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      Future<void> show(ChatResult r) async {
        action = null;
        await t.pumpWidget(
          MaterialApp(
            theme: desktop ? ThemeData.dark() : ThemeData.light(),
            home: Scaffold(
              body: ListView(
                children: [
                  ChatToolTile(
                    'Completed · ${r.tool}',
                    key: PageStorageKey(UniqueKey()),
                    result: r,
                    openJob: (id) => action = id,
                    openWorkspace: (id, dest) => action = '$id/$dest',
                    editRule: (rule) => action = rule['id'],
                  ),
                ],
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('Tool receipt'), findsNothing);
        await tap(find.text(r.title));
        expect(find.text('Tool receipt'), findsOneWidget);
      }

      const scope = {'projectId': 'a', 'workspace': 'Lab'};
      await show(
        ChatResult('ucloud_jobs', {
          ...scope,
          'jobs': List.generate(
            6,
            (i) => {
              'id': '$i',
              'name': 'Training $i',
              if (i == 0) ...{
                'application': 'Ubuntu',
                'version': '1.0',
                'replicas': 2,
                'product': {'provider': 'lab', 'id': 'large'},
                'perNode': {'gpu': 2, 'gpuModel': 'H100', 'memoryInGigs': 64},
              },
              'state': 'RUNNING',
              'mine': true,
            },
          ),
        }),
      );
      expect(
        find.textContaining('Lab · #0, #1, #2, #3, +2 more'),
        findsOneWidget,
      );
      expect(find.text('You · Ubuntu 1.0'), findsOneWidget);
      expect(find.text('lab · large · 2 nodes'), findsOneWidget);
      expect(
        find.textContaining('2 × H100 · 64 GB RAM per node'),
        findsOneWidget,
      );
      expect(find.text('Training 5'), findsNothing);
      await tap(find.textContaining('Show more'));
      await tap(find.text('Job #5'));
      expect(action, '5');
      await show(
        const ChatResult(AgentProjects.counts, {
          'complete': false,
          'workspaces': [
            {...scope, 'running': 5, 'queued': 1, 'runningMine': 3},
            {'projectId': 'b', 'workspace': 'Lab', 'error': 'unknown'},
          ],
        }),
      );
      expect(find.text('5 (3)'), findsOneWidget);
      expect(find.text('Failed'), findsNWidgets(2));
      await tap(find.text('Lab · a'));
      expect(action, 'a/0');
      await show(
        const ChatResult('ucloud_allocations', {
          ...scope,
          'allocations': [
            {
              'category': 'CPU',
              'provider': 'Provider',
              'unit': 'h',
              'remaining': 25,
              'quota': 100,
            },
            {'category': 'Disk', 'provider': 'Provider'},
          ],
        }),
      );
      expect(
        t
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        .25,
      );
      expect(find.text('Balance unavailable'), findsOneWidget);
      await tap(find.text('Open Lab'));
      expect(action, 'a/4');
      await show(
        const ChatResult(AgentProjects.alerts, {
          ...scope,
          'systemAlerts': false,
          'rules': [
            {'id': '1', 'metric': 'jobMinutes', 'below': 10, 'enabled': false},
          ],
        }),
      );
      expect(find.text('Paused'), findsOneWidget);
      await tap(find.text('Edit alert'));
      expect(action, '1');
      await show(
        const ChatResult(AgentProjects.inspect, {
          ...scope,
          'section': 'prices',
          'copies': 3,
          'nodes': 2,
          'seconds': 3600,
          'products': [
            {
              'provider': 'Local',
              'id': 'Large',
              'category': 'GPU',
              'estimatedTotal': 24,
              'unit': 'credits',
              'remaining': 56,
            },
          ],
        }),
      );
      expect(find.text('32 credits'), findsOneWidget);
      await show(
        const ChatResult(AgentProjects.draft, {
          ...scope,
          'state': 'saved locally',
          'preview': {
            'start': '2027-01-01',
            'end': '2027-02-01',
            'forms': [
              {
                'title': 'Research',
                'resources': [
                  {'name': 'Cloud/CPU', 'amount': '32', 'unit': 'h'},
                ],
                'answers': [
                  {'title': 'Purpose', 'answer': 'Fixture work'},
                ],
              },
            ],
          },
        }),
      );
      expect(find.text('32 h'), findsOneWidget);
      expect(find.text('Fixture work'), findsOneWidget);
      await show(
        const ChatResult(AgentProjects.capacity, {
          ...scope,
          'matches': [
            {
              'product': {'id': 'A100', 'provider': 'Lab'},
              'availability': 'Unknown',
              'guidance': 'Check availability',
              'queuedSameProductAndNodes': 0,
            },
          ],
        }),
      );
      expect(find.text('Check availability'), findsOneWidget);
      final history = Observations();
      final now = DateTime.utc(2026);
      history.capture('a', '23', 0, [
        for (int i = 120; i >= 0; i--)
          [
            now.millisecondsSinceEpoch - i * 1000.0,
            0,
            0,
            0,
            0,
            0,
            0,
            50,
            1073741824,
          ],
      ]);
      final d = history.gpu('a', '23', now);
      final graph = history.chart('a', '23', rows(d['ranks']).single)!;
      expect(graph.times.length, lessThanOrEqualTo(96));
      expect(history.chart('b', '23', rows(d['ranks']).single), isNull);
      await show(
        ChatResult(
          AgentProjects.inspect,
          {...scope, ...d, 'section': 'gpu'},
          charts: {0: graph},
        ),
      );
      expect(find.text('Compute · 50 %'), findsOneWidget);
      expect(find.text('Memory · 1 GiB'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is TelemetryPlot,
        ),
        findsNWidgets(2),
      );
      await tap(find.text('Tool receipt'));
      expect(find.textContaining('Completed · ucloud_inspect'), findsOneWidget);
      await tap(find.text('GPU activity'));
      expect(find.text('Compute · 50 %'), findsNothing);
      expect(t.takeException(), isNull);
    },
    variant: native
        ? const DefaultTestVariant()
        : const TargetPlatformVariant({
            TargetPlatform.macOS,
            TargetPlatform.windows,
            TargetPlatform.linux,
            TargetPlatform.iOS,
            TargetPlatform.android,
          }),
  );
}
