import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/agent.dart';

void main() {
  for (final label in [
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
      expect(find.text('30 minutes'), findsOneWidget);
      if (label != '30 minutes') {
        await tap('30 minutes');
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
        {'30 minutes': 30, '4 hours': 240, 'Custom duration': 73}[label],
      );
      expect(result!.details || result!.launches || result!.stops, false);
    });
  }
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
