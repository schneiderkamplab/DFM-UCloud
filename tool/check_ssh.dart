import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/ssh/connection.dart';
import 'package:ucloud_app/ssh_target.dart';

Future<void> checkSsh(List<String> fields) async {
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
    final c = SshConnection(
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
    final pending = c.connect(
      rejected ? 'unauthorized' : 'fixture',
      ShellIdentity(key.trim(), null),
      null,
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
        continue;
      }
      await wait(
        () => c.control?.panes.length == 2 && c.terminal.viewWidth == 91,
      );
      await Future.delayed(const Duration(milliseconds: 120));
      expect(verified, true);
      if (i == 3) c.input('fixture-one\r');
      await wait(() => c.terminal.buffer.getText().contains('fixture-one'));
      c.control!.select(c.control!.panes.first);
      await Future.delayed(const Duration(milliseconds: 120));
      if (i == 3) c.input('fixture-two\r');
      await wait(() => c.terminal.buffer.getText().contains('fixture-two'));
    } finally {
      c.close();
      await pending;
    }
  }
}
