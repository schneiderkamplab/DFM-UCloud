import 'check_ssh.dart';

import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Loopback trust rejection, plain SSH, tmux, control mode and reattachment',
    () async {
      final fixture = await Process.start('python3', ['tool/ssh_fixture.py']);
      fixture.stderr.listen((d) => stderr.add(d));
      try {
        final fields =
            (await fixture.stdout
                    .transform(utf8.decoder)
                    .transform(const LineSplitter())
                    .first)
                .split(' ');
        await checkSsh(fields);
      } finally {
        fixture.stdin.writeln('done');
        expect(await fixture.exitCode, 0);
      }
    },
  );
}
