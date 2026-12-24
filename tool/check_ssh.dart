import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/ssh/connection.dart';
import 'package:ucloud_app/ssh/keyboard.dart';
import 'package:ucloud_app/ssh/tmux.dart';
import 'package:ucloud_app/ssh/sessions.dart';
import 'package:ucloud_app/ssh_target.dart';

Future<void> checkSsh(
  List<String> fields, {
  Future<void> Function(ShellTerminal)? prefix,
}) async {
  final modes = [
    ShellMode.plain,
    ShellMode.plain,
    ShellMode.tmux,
    ShellMode.integrated,
    ShellMode.integrated,
    ShellMode.plain,
  ];
  for (final (i, mode) in modes.indexed) {
    bool verified = false;
    String? error;
    SshConnection connection() => SshConnection(
      target: SshTarget.parse('ssh -p ${fields.first} 127.0.0.1')!,
      mode: mode,
      session: 'fixture',
      current: () => true,
      verify: (f) async {
        verified = f == fields[1];
        return verified && i > 0;
      },
      changed: () {},
      ended: (m, l) {
        error = m;
      },
      cols: 91,
      rows: 30,
    );
    final key = utf8.decode(base64.decode(fields.last));
    final rejected = i == modes.length - 1;
    TmuxSession? existing;
    if (i == 4) {
      final query = connection();
      try {
        List<TmuxSession>? found;
        await query.connect(
          'fixture',
          ShellIdentity(key.trim(), null),
          null,
          onSessions: (sessions) => found = sessions,
        );
        expect(
          found?.map((s) => s.name),
          unorderedEquals(['fixture', 'manual', 'standard']),
          reason: error,
        );
        existing = found!.singleWhere((s) => s.name == 'fixture');
      } finally {
        query.close();
      }
    }
    final c = connection();
    final pending = c.connect(
      rejected ? 'unauthorized' : 'fixture',
      ShellIdentity(key.trim(), null),
      null,
      existing: existing,
    );
    Future<void> wait(bool Function() check) async {
      for (var n = 0; n < 100; n++) {
        if (check()) return;
        if (error != null) fail('$mode $i $error');
        await Future.delayed(const Duration(milliseconds: 40));
      }
      fail(
        'Timed out waiting for fixture. Pane count ${c.control?.panes.length}, grid ${c.terminal.viewWidth}',
      );
    }

    Future<void> newWindow() async {
      if (prefix != null) {
        await prefix(c.terminal);
      } else {
        c.terminal.textInput('\x02');
      }
      c.terminal.textInput('c');
    }

    try {
      if (rejected) {
        await pending.timeout(const Duration(seconds: 8));
        expect(verified, true);
        expect(error, startsWith('SSH authentication failed'));
        continue;
      }
      if (i == 0) {
        await pending;
        expect(verified, true, reason: error);
        expect(error, isNotNull);
        continue;
      }
      if (mode != ShellMode.integrated) {
        await wait(() => c.connected);
        expect(verified, true);
        c.resize(100, 32);
        expect(c.terminal.viewWidth, 100);
        final marker = 'echo-${mode.name}';
        c.input('$marker\r');
        await wait(() => c.terminal.buffer.getText().contains(marker));
        final manual = mode == ShellMode.plain;
        if (manual) c.terminal.textInput('tmux\r');
        final name = manual ? 'manual' : 'standard';
        await wait(() => c.terminal.buffer.getText().contains('$name-0'));
        await newWindow();
        await wait(() => c.terminal.buffer.getText().contains('$name-1'));
        c.terminal.textInput('\x02p');
        await wait(() => c.terminal.buffer.getText().contains('$name-0'));
        continue;
      }
      await wait(
        () => c.control?.panes.length == 2 && c.terminal.viewWidth == 91,
      );
      await Future.delayed(const Duration(milliseconds: 120));
      expect(verified, true);
      final tmux = c.control!;
      if (i == 4) {
        tmux.select(tmux.panes.last);
        await wait(() => tmux.selected?.id == tmux.panes.last.id);
      }
      if (i == 3) c.input('fixture-one\r');
      await wait(() => c.terminal.buffer.getText().contains('fixture-one'));
      tmux.select(tmux.panes.first);
      await wait(() => tmux.selected?.id == tmux.panes.first.id);
      await Future.delayed(const Duration(milliseconds: 120));
      if (i == 3) c.input('fixture-two\r');
      await wait(() => c.terminal.buffer.getText().contains('fixture-two'));
      if (i == 4) {
        await newWindow();
        await wait(
          () =>
              tmux.panes.length == 3 && tmux.selected?.id == tmux.panes.last.id,
        );
        final window = tmux.selected!.id;
        tmux.perform(TmuxAction.horizontal);
        await wait(() => tmux.panes.length == 4 && tmux.selected?.id != window);
        c.input('split-marker\r');
        await wait(() => c.terminal.buffer.getText().contains('split-marker'));
        tmux.perform(TmuxAction.cycle);
        await wait(() => tmux.selected?.id == window);
        tmux.perform(TmuxAction.zoom);
        await wait(() => tmux.selected?.width == 91);
        tmux.perform(TmuxAction.zoom);
        await wait(() => tmux.selected!.width < 91);
        tmux.perform(TmuxAction.vertical);
        await wait(() => tmux.panes.length == 5 && tmux.selected?.id != window);
        tmux.perform(TmuxAction.next);
        await wait(() => tmux.selected?.id == tmux.panes.first.id);
        await wait(() => c.terminal.buffer.getText().contains('fixture-two'));
        tmux.perform(TmuxAction.previous);
        await wait(() => tmux.selected!.label.startsWith('Window 2 '));
        c.input('\x02');
        c.input('1');
        await wait(() => tmux.selected!.label.startsWith('Window 1 '));
        tmux.perform(TmuxAction.detach);
        await pending.timeout(const Duration(seconds: 5));
        expect(error, 'Session ended.');
      }
    } finally {
      c.close();
      await pending;
    }
  }
}
