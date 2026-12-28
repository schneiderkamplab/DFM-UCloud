import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ucloud_app/terminal.dart';
import 'package:ucloud_app/ssh_target.dart';

import '../test/terminal_surface.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  terminalSurfaceTest();
  terminalGestureTest();
  if (!const bool.fromEnvironment('UCLOUD_DISPOSABLE_DEVICE')) return;
  const restore = bool.fromEnvironment('CHECK_RELAUNCH');
  testWidgets(
    restore
        ? 'Restore control mode and session after relaunch'
        : 'Choose a custom embedded tmux session',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TerminalDialog(
              account: 'fixture',
              jobId: '42',
              target: SshTarget.parse('ssh fixture@127.0.0.1')!,
              current: () => true,
              demo: false,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Embedded terminal'), findsOneWidget);
      const mode = 'tmux -CC · Window and pane picker';
      if (!restore) {
        await t.tap(find.text('Plain SSH'));
        await t.pumpAndSettle();
        await t.tap(find.text(mode).last);
        await t.pumpAndSettle();
      }
      expect(find.text(mode), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
      await t.tap(find.text('Continue to login'));
      await t.pumpAndSettle();
      expect(find.text('Browse existing tmux sessions'), findsOneWidget);
      if (!restore) {
        await t.enterText(find.byType(TextFormField), 'phone-fixture');
        await t.pumpAndSettle();
      }
      expect(find.text('phone-fixture'), findsOneWidget);
      await t.tap(find.text('SSH command'));
      await t.pumpAndSettle();
      expect(
        find.textContaining('tmux -CC new-session -A -s phone-fixture'),
        findsOneWidget,
      );
      if (!restore) {
        await t.ensureVisible(find.text('Copy command'));
        await t.pumpAndSettle();
        await t.tap(find.text('Copy command'));
        await t.pumpAndSettle();
      }
      expect(find.text('Minimum terminal size'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
}
