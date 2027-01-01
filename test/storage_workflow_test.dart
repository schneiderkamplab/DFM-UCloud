import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/scan_discovery.dart';
import 'package:ucloud_app/scan_issue_groups.dart';
import 'package:ucloud_app/scan_plan.dart';
import 'package:ucloud_app/storage_activity.dart';
import 'package:ucloud_app/storage_entries.dart';

void main() {
  final job = Preview.job('42', 'Research', 'demo', 'RUNNING');
  job['specification']['resources'] = [
    {'type': 'file', 'path': '/d', 'mountPath': ''},
  ];
  for (final result in [
    'retry',
    'workspace changed',
    'closed',
    'user choice',
    'superseded',
  ]) {
    test('Delayed job discovery · $result', () async {
      final plan = ScanPlan(
        mounts: [],
        root: true,
        incompatible: false,
        preferDevice: false,
        busy: false,
        lookupFailed: false,
      );
      var current = true;
      final delayed = Completer<List<Json>>();
      var attempts = 0;
      final lookup = ScanDiscovery(
        drive: '/d',
        name: 'Lab',
        plan: plan,
        current: () => current,
        load: () async => ++attempts == 1 ? delayed.future : [job],
        timeout: result == 'retry' ? Duration.zero : const Duration(seconds: 5),
      );
      final first = lookup.lookup();
      expect(plan.loading, isTrue);
      expect(plan.canOfferTemporary, isFalse);
      switch (result) {
        case 'workspace changed':
          current = false;
        case 'closed':
          lookup.dispose();
        case 'user choice':
          plan.select(-1);
          plan.requestFull(true);
        case 'retry':
          await first;
          expect(plan.lookupFailed, isTrue);
          expect(plan.canOfferTemporary, isFalse);
          await lookup.lookup();
        case 'superseded':
          await lookup.lookup();
      }
      delayed.complete(result == 'superseded' ? [] : [job]);
      await first;
      if (result == 'retry' || result == 'superseded') {
        expect(plan.selected?.job, '42');
        lookup.manifestChanged(true);
        expect(plan.requiresFull, isTrue);
        lookup.manifestChanged(false);
        expect(plan.full, isFalse);
      } else {
        expect(plan.selected, isNull);
        if (result == 'user choice') {
          expect(plan.hasWriter, isTrue);
          expect(plan.full, isTrue);
        } else {
          expect(plan.mounts, isEmpty);
        }
      }
      if (result != 'closed') lookup.dispose();
    });
  }
  test('Groups exclude paths and keep workspaces and providers distinct', () {
    final grouped = groupScanIssues([
      'Lab · A · HTTP 502 · Gateway\n/a',
      'Lab · A · HTTP 502 · Gateway\n/b',
      'Lab · B · HTTP 401 · Session expired\n/quota',
      'Lab · B · HTTP 403 · Forbidden\n/a',
      'Lab · B · HTTP 507 · Storage full\n/a',
      'Test · B · Could not read folder\n/access denied',
    ]);
    expect(grouped.values.map((v) => v.length), [2, 2, 1, 1]);
    expect(grouped.keys.map((k) => k.reason), [
      ScanReason.provider,
      ScanReason.access,
      ScanReason.quota,
      ScanReason.listing,
    ]);
  });
  for (final platform in TargetPlatform.values.where(
    (p) => p != TargetPlatform.fuchsia,
  )) {
    testWidgets('Concurrent storage controls at phone width $platform', (
      t,
    ) async {
      await t.binding.setSurfaceSize(const Size(320, 600));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final count = ValueNotifier(2);
      addTearDown(count.dispose);
      await t.pumpWidget(
        MaterialApp(
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(c).copyWith(
              textScaler: TextScaler.linear(2),
              viewInsets: const EdgeInsets.only(bottom: 180),
            ),
            child: w!,
          ),
          home: Scaffold(
            bottomNavigationBar: StorageActivityBar(
              changes: count,
              items: () => [
                if (count.value > 1)
                  (
                    name: 'Drive scan',
                    summary: 'Scanning',
                    controls: TextButton(
                      onPressed: () => count.value = 1,
                      child: const Text('Pause scan'),
                    ),
                  ),
                (
                  name: 'Device cache',
                  summary: 'Updating',
                  controls: const Text('Download progress'),
                ),
              ],
            ),
          ),
        ),
      );
      await t.tap(find.textContaining('Storage activity (2)'));
      await t.pumpAndSettle();
      await t.tap(find.text('Pause scan'));
      await t.pumpAndSettle();
      expect(find.text('Drive scan'), findsNothing);
      expect(find.text('Download progress'), findsOneWidget);
      await t.tap(find.byTooltip('Close activity'));
      await t.pumpAndSettle();
      expect(find.textContaining('Storage activity (1)'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(platform));
  }
  testWidgets(
    'Search reaches unknown folders beyond the first page even with no totals',
    (t) async {
      String? opened;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: StorageEntries(
                entries: const [],
                unknown: {for (var i = 0; i < 91; i++) '/d/Folder$i': true},
                describe: (_) => fail('No sizes available'),
                open: (path) => opened = path,
              ),
            ),
          ),
        ),
      );
      expect(find.text('Folder90'), findsNothing);
      await t.enterText(find.byType(TextField), 'folder90');
      await t.pumpAndSettle();
      expect(find.text('Size unknown'), findsOneWidget);
      await t.tap(find.text('Folder90'));
      expect(opened, '/d/Folder90');
    },
  );
}
