import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/ssh/tmux.dart';
import 'package:ucloud_app/ssh/viewport.dart';
import 'package:xterm/xterm.dart';

/// Exercises the actual platform renderer with synthetic control frames.
/// No login, host, clipboard, keychain or real terminal process is involved.
void terminalSurfaceTest() {
  testWidgets('Embedded terminal renders a tmux pane and routes input', (
    t,
  ) async {
    int columns = 0, rows = 0;
    final commands = <String>[];
    final term = Terminal()..resize(100, 30);
    final mux = TmuxControl(commands.add, term.write, () {}, fail);
    term.onOutput = mux.input;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 280,
              height: 180,
              child: TerminalViewport(
                term,
                minCols: 100,
                minRows: 30,
                resize: (w, h) {
                  columns = w;
                  rows = h;
                },
              ),
            ),
          ),
        ),
      ),
    );
    for (final frame in [
      '\x1bP1000p%begin 1 1 0',
      '%end 1 1 0',
      '%begin 2 2 1',
      '%7 1 0 100 30 0 0 11',
      '%end 2 2 1',
      '%begin 3 3 1',
      '%end 3 3 1',
      '%output %7 fixture',
    ]) {
      mux.line(frame);
    }
    await t.pump();
    expect(columns, greaterThanOrEqualTo(100));
    expect(rows, greaterThanOrEqualTo(30));
    expect(term.buffer.getText(), contains('fixture'));
    term.textInput('x');
    expect(commands.last, 'send-keys -H -t %7 78\n');
    expect(find.byType(TerminalView), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
