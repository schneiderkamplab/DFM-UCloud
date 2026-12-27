import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ucloud_app/job_choices.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/telemetry_series.dart';
import 'package:ucloud_app/telemetry_plot.dart';

void main() {
  final row = <double>[
    1000,
    30,
    1,
    0,
    0,
    0,
    0,
    for (int i = 0; i < 8; i++) ...[98.0 + i % 3, (i + 1) * 1073741824.0],
  ];
  test(
    'Missing GPU readings leave gaps without shifting device identities',
    () {
      final data = TelemetrySeries([
        row,
        row.sublist(0, row.length - 2),
        [...row]..[7] = 0,
      ]);
      expect(data.count, 8);
      expect(data.minimum[0], 98);
      expect(data.maximum[0], 100);
      expect(data.total[0], 36);
      expect(data.total[1].isNaN, isTrue);
      expect(data.minimum[1].isNaN, isTrue);
      expect(data.compute.last.length, 3);
      expect(data.idle, [1]);
      expect(data.total.last, 36);
    },
  );
  testWidgets(
    'Side-by-side GPU summary, eight lines, synchronized focus and saved view',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      await t.binding.setSurfaceSize(const Size(320, 920));
      addTearDown(() => t.binding.setSurfaceSize(null));
      Future<void> render(String id) async {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: TelemetryCharts(
                  [
                    row,
                    [...row]..[0] = 2000,
                  ],
                  key: ValueKey(id),
                  preferences: JobChoices('alice', id, 'gpu-view'),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      Finder chart(int i) => find.byKey(ValueKey('chart-$i'));
      TelemetryPlot plot(int i) =>
          t
                  .widget<CustomPaint>(
                    find.descendant(
                      of: chart(i),
                      matching: find.byWidgetPredicate(
                        (w) => w is CustomPaint && w.painter is TelemetryPlot,
                      ),
                    ),
                  )
                  .painter
              as TelemetryPlot;
      await render('41');
      expect(t.getTopLeft(chart(7)).dy, t.getTopLeft(chart(8)).dy);
      expect(t.getTopRight(chart(7)).dx, lessThan(t.getTopLeft(chart(8)).dx));
      expect(find.text('98–100%'), findsOneWidget);
      expect(find.text('36.00 GiB'), findsOneWidget);
      expect(plot(7).band, isTrue);
      await t.tap(find.text('Expand per GPU'));
      await t.pumpAndSettle();
      for (final i in [7, 8]) {
        expect(plot(i).lines.length, 8);
      }
      await t.tap(find.widgetWithText(ChoiceChip, 'GPU 7'));
      await t.pumpAndSettle();
      expect(find.text('7.00 GiB'), findsOneWidget);
      for (final i in [7, 8]) {
        expect(plot(i).highlight, 6);
      }
      await render('42');
      expect(find.text('Expand per GPU'), findsOneWidget);
      await render('41');
      expect(find.text('Collapse to summary'), findsOneWidget);
      await t.tap(find.text('Collapse to summary'));
      await t.pumpAndSettle();
      expect(plot(8).lines.length, 1);
    },
  );

  testWidgets(
    'Chart inspection follows time across metrics and saves filter preferences',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final samples = [
        for (int i = 0; i <= 15; i++)
          <double>[60000.0 * i, 1.0 * i, 1073741824.0 * i],
      ];
      Future<void> show(int n) async {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TelemetryCharts(
                samples,
                key: ValueKey(n),
                preferences: JobChoices('alice', '98', 'gpu-view'),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      await show(1);
      await t.tap(find.text('5 min'));
      await t.pumpAndSettle();
      final plot = find
          .byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is TelemetryPlot,
          )
          .first;
      expect(
        (t.widget<CustomPaint>(plot).painter as TelemetryPlot).times.length,
        6,
      );
      await t.tapAt(t.getTopLeft(plot) + const Offset(1, 10));
      await t.pumpAndSettle();
      expect(find.text('10%'), findsOneWidget);
      expect(find.text('10.00 GiB'), findsOneWidget);
      await t.tap(find.widgetWithText(FilterChip, 'CPU'));
      await t.pumpAndSettle();
      await show(2);
      expect(find.byKey(const ValueKey('chart-2')), findsNothing);
    },
  );
}
