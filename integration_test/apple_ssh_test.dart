import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ucloud_app/apple_transport.dart';

import '../tool/check_ssh.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  test('Apple SSH rejects untrusted host, tests plain SSH, tmux and tmux -CC reattachment', () async {
    expect(appleTransport, isTrue);
    const port = int.fromEnvironment('FIXTURE_PORT');
    expect(port, greaterThan(0));
    final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
    try {
      final line = await utf8.decodeStream(socket);
      await checkSsh(line.trim().split(' '));
    } finally {
      socket.destroy();
    }
  });
}
