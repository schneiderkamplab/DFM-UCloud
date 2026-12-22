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

void terminalGestureTest() {
  testWidgets('pinch, diagonal pan and reset leave the PTY minimum intact', (
    t,
  ) async {
    final terminal = Terminal()..resize(100, 30);
    final sizes = <(int, int)>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 330,
            height: 240,
            child: TerminalViewport(
              terminal,
              minCols: 100,
              minRows: 30,
              resize: (w, h) => sizes.add((w, h)),
            ),
          ),
        ),
      ),
    );
    await t.pump();
    final view = find.byType(TerminalView);
    final before = t.getRect(view);
    final a = await t.startGesture(const Offset(120, 110), pointer: 1);
    final b = await t.startGesture(const Offset(200, 110), pointer: 2);
    for (var i = 1; i <= 5; i++) {
      await a.moveBy(const Offset(-12, 0));
      await b.moveBy(const Offset(12, 0));
      await t.pump();
    }
    await a.up();
    await b.up();
    await t.pump(const Duration(milliseconds: 350));
    final after = t.getRect(view);
    expect(after.width, greaterThan(before.width));
    await t.dragFrom(const Offset(215, 160), const Offset(-95, -90));
    await t.pump(const Duration(milliseconds: 350));
    expect(t.getTopLeft(view).dx, lessThan(after.left));
    expect(t.getTopLeft(view).dy, lessThan(after.top));
    await t.tapAt(const Offset(100, 90));
    await t.pump(const Duration(milliseconds: 80));
    await t.tapAt(const Offset(100, 90));
    await t.pump(const Duration(milliseconds: 350));
    expect(t.getRect(view), before);
    expect(sizes, [(100, 30)]);
    expect(terminal.viewWidth, 100);
    expect(terminal.viewHeight, 30);
  });
}
