import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/assistant_reply.dart';

void main() {
  testWidgets('Replies render selectable Markdown without fetching images', (
    t,
  ) async {
    for (final brightness in Brightness.values) {
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 310,
                child: AssistantReply(
                  '<final_answer> **Running**\n\n- One\n- Two\n\n```sh\necho ok\n```\n\n'
                  '| Job | Count |\n|---|---|\n| Test | 2 |\n\n'
                  '![chart](https://example.invalid/chart.png)\n\n'
                  '[Details](https://example.invalid/job) </final_answer>',
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(
        find.textContaining('final_answer', findRichText: true),
        findsNothing,
      );
      expect(find.byType(SelectionArea), findsOneWidget);
      expect(find.text('Running', findRichText: true), findsOneWidget);
      expect(
        find.textContaining('echo ok', findRichText: true),
        findsOneWidget,
      );
      expect(find.byType(Table), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(find.text('[Image: chart]'), findsOneWidget);
      await t.tap(find.text('Details', findRichText: true));
      await t.pumpAndSettle();
      expect(find.text('https://example.invalid/job'), findsOneWidget);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
    }
  });
}
