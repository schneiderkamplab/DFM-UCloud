import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/agent.dart';

void main() {
  for (final label in [
    '24 hours',
    '30 minutes',
    '4 hours',
    'Custom duration',
    'Until I turn it off',
  ]) {
    testWidgets('MCP consent • $label', (t) async {
      SharingChoice? result;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () async {
                  result = await showDialog<SharingChoice>(
                    context: c,
                    builder: (_) => const SharingOptions('Lab', false),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String text) async {
        await t.ensureVisible(find.text(text).last);
        await t.pumpAndSettle();
        await t.tap(find.text(text).last);
        await t.pumpAndSettle();
      }

      await tap('Open');
      expect(find.text('24 hours'), findsOneWidget);
      if (label != '24 hours') {
        await tap('24 hours');
        await tap(label);
      }
      if (label == 'Custom duration') {
        await t.enterText(find.byType(TextFormField), '0');
        await t.pumpAndSettle();
        expect(
          t
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Enable access'),
              )
              .onPressed,
          isNull,
        );
        await t.enterText(find.byType(TextFormField), '73');
        await t.pumpAndSettle();
      }
      await tap('Enable access');
      expect(result, isNotNull);
      expect(
        result!.lifetime?.inMinutes,
        {
          '24 hours': 1440,
          '30 minutes': 30,
          '4 hours': 240,
          'Custom duration': 73,
        }[label],
      );
      expect(
        result!.details &&
            result!.launches &&
            result!.runtime &&
            result!.grants,
        isTrue,
      );
      expect(result!.stops, isFalse);
      expect(result!.notifications, isFalse);
      expect(result!.waived, isEmpty);
    });
  }
  testWidgets(
    'Bulk selection respects search and chat uses reviewed 24-hour defaults',
    (t) async {
      SharingChoice? result;
      await t.binding.setSurfaceSize(const Size(350, 740));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () async {
                  result = await showDialog<SharingChoice>(
                    context: c,
                    builder: (_) => SharingOptions(
                      'Personal',
                      false,
                      internal: true,
                      canManageAlerts: true,
                      previous: result,
                      choices: {
                        for (int i = 1; i <= 6; i++)
                          'p$i': i <= 2 ? 'Lab $i' : 'Other $i',
                      },
                    ),
                  );
                },
                child: const Text('Choose'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String caption) async {
        final f = find.text(caption).last;
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap('Choose');
      expect(find.text('1 selected'), findsOneWidget);
      await tap('Select all');
      expect(find.text('7 selected'), findsOneWidget);
      await tap('Clear all');
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Enable access'),
            )
            .onPressed,
        isNull,
      );
      await tap('Select all');
      await t.enterText(find.byType(TextField), 'lab');
      await t.pumpAndSettle();
      await tap('Clear matches');
      expect(find.text('5 selected outside this search'), findsOneWidget);
      await tap('Select matches');
      expect(find.text('7 selected'), findsOneWidget);
      await tap('Clear matches');
      await tap('Enable access');
      expect(result!.lifetime, const Duration(hours: 24));
      expect(
        result!.workspaces.keys,
        unorderedEquals(['personal', 'p3', 'p4', 'p5', 'p6']),
      );
      expect(
        result!.notifications &&
            result!.details &&
            result!.grants &&
            result!.launches &&
            result!.runtime,
        isTrue,
      );
      expect(result!.waived, isEmpty);
      expect(result!.stops, isFalse);
      await tap('Choose');
      expect(find.text('5 selected'), findsOneWidget);
      await tap('Threshold alerts');
      await tap('Enable access');
      await tap('Choose');
      await tap('Enable access');
      expect(result!.notifications, isFalse);
    },
  );
  test('Earlier grants never inherit stop permission', () {
    final grant = SavedSharing(
      'project',
      'Lab',
      4096,
      base64Url.encode(List.filled(32, 0)),
      true,
      true,
      stops: true,
    );
    expect(SavedSharing.decode(grant.encode()).stops, isTrue);
    final old = jsonDecode(grant.encode()) as Map;
    old.remove('stops');
    expect(SavedSharing.decode(jsonEncode(old)).stops, isFalse);
  });
  test('Invalid saved sharing cannot silently bind a random port', () {
    expect(
      () => SavedSharing.decode('{"port":0,"project":null}'),
      throwsFormatException,
    );
  });
}
