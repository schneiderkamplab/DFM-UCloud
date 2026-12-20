import 'dart:io';
import 'dart:convert';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/ssh/connection.dart';
import 'package:ucloud_app/ssh_target.dart';

void main() {
  test('loopback host key rejection then actual tmux -CC attach input pane change and reconnect', () async {
    final fixture = await Process.start('python3', ['tool/ssh_fixture.py']);
    fixture.stderr.listen((d) => stderr.add(d));
    try {
      final fields =
          (await fixture.stdout
                  .transform(utf8.decoder)
                  .transform(const LineSplitter())
                  .first)
              .split(' ');
      for (var i = 0; i < 3; i++) {
        bool verified = false;
        String? error;
        final c = SshConnection(
          target: SshTarget.parse('ssh -p ${fields.first} 127.0.0.1')!,
          mode: ShellMode.integrated,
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
        final pending = c.connect(
          'fixture',
          SSHKeyPair.fromPem(key.trim()),
          null,
        );
        Future<void> wait(bool Function() check) async {
          for (var n = 0; n < 100; n++) {
            if (check()) return;
            if (error != null) fail(error!);
            await Future.delayed(const Duration(milliseconds: 40));
          }
          fail(
            'Timed out waiting for fixture. Pane count ${c.control?.panes.length}, grid ${c.terminal.viewWidth}',
          );
        }

        try {
          if (i == 0) {
            await pending;
            expect(verified, true);
            expect(error, isNotNull);
            continue;
          }
          await wait(
            () => c.control?.panes.length == 2 && c.terminal.viewWidth == 91,
          );
          await Future.delayed(const Duration(milliseconds: 120));
          expect(verified, true);
          if (i == 1) c.input('fixture-one\r');
          await wait(() => c.terminal.buffer.getText().contains('fixture-one'));
          c.control!.select(c.control!.panes.first);
          await Future.delayed(const Duration(milliseconds: 120));
          if (i == 1) c.input('fixture-two\r');
          await wait(() => c.terminal.buffer.getText().contains('fixture-two'));
        } finally {
          c.close();
          await pending;
        }
      }
    } finally {
      fixture.stdin.writeln('done');
      expect(await fixture.exitCode, 0);
    }
  });
}
