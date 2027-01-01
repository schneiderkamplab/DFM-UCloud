import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/drive_scan_options.dart';
import 'package:ucloud_app/scan_plan.dart';

const reader = (job: '1', name: 'Viewer', path: '/work/Lab', readOnly: true);
const writer = (job: '2', name: 'Compute', path: '/work/Lab', readOnly: false);

ScanPlan plan({
  bool root = true,
  bool writable = true,
  bool preferDevice = false,
  bool incompatible = false,
  bool busy = false,
  bool failed = false,
}) => ScanPlan(
  mounts: [reader, if (writable) writer],
  root: root,
  incompatible: incompatible,
  preferDevice: preferDevice,
  busy: busy,
  lookupFailed: failed,
);

void main() {
  test('Full rescan consent does not follow a change of destination', () {
    final p = plan();
    expect(p.selected, writer);
    p.requestFull(true);
    expect(p.intent, ScanIntent.full);
    p.select(-1);
    expect(p.intent, ScanIntent.refresh);
    p.select(0);
    expect(p.intent, ScanIntent.read);
    expect(p.canManageIndex, isFalse);
    p.select(1);
    expect(p.full, isFalse);
    expect(plan(preferDevice: true).selected, isNull);
  });
  test('Only writable jobs replace incompatible indexes', () {
    final p = plan(incompatible: true);
    p.requestFull(false);
    expect(p.intent, ScanIntent.full);
    expect(p.canManageIndex, isFalse);
    p.select(0);
    expect(p.intent, isNull);
    p.select(-1);
    expect(p.intent, ScanIntent.refresh);
  });
  test(
    'Temporary job only after a successful root lookup without a writer',
    () {
      expect(plan(writable: false).canOfferTemporary, isTrue);
      for (final p in [
        plan(writable: false, root: false),
        plan(writable: false, busy: true),
        plan(writable: false, failed: true),
        plan(preferDevice: true),
      ]) {
        expect(p.canOfferTemporary, isFalse);
      }
    },
  );
  testWidgets('Folder scope follows destination on a narrow dark screen', (
    t,
  ) async {
    final p = plan(root: false);
    await t.binding.setSurfaceSize(const Size(340, 750));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, update) => DriveScanOptions(
                plan: p,
                cpus: const {'1': 2, '2': 16},
                minutes: 60,
                workers: 16,
                driveName: 'Lab',
                update: update,
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('whole drive (Lab)'), findsOneWidget);
    await t.tap(find.text('Full rescan'));
    await t.pumpAndSettle();
    expect(p.full, isTrue);
    await t.tap(find.textContaining('Compute').last);
    await t.pumpAndSettle();
    await t.tap(find.text('This device').last);
    await t.pumpAndSettle();
    expect(find.textContaining('whole drive (Lab)'), findsNothing);
    expect(find.textContaining('only this folder'), findsOneWidget);
    expect(p.full, isFalse);
  });
}
