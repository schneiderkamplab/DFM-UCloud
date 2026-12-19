import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';

import 'main.dart' as app;
import 'cloud.dart';

String stage = 'startup';
bool uiError = false;
dynamic stateOf(Type type) {
  dynamic found;
  void visit(Element e) {
    if (e.widget.runtimeType == type && e is StatefulElement) found = e.state;
    e.visitChildren(visit);
  }

  visit(WidgetsBinding.instance.rootElement!);
  return found;
}

Future<void> until(bool Function() check) async {
  for (int n = 0; n < 1500; n++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (check()) return;
  }
  throw StateError('timeout');
}

Future<String> probe(String value) async {
  stage = 'entry';
  await until(() => stateOf(app.Entry)?.restoring == false);
  final dynamic entry = stateOf(app.Entry);
  if (entry.cloud != null || entry.stored) throw StateError('profile');
  final Future<void> connect = entry.connectTokens();
  stage = 'form';
  await until(() => stateOf(app.TokenLogin)?.busy == false);
  final dynamic form = stateOf(app.TokenLogin);
  if (form.saved || form.save || form.api.connected.isNotEmpty)
    throw StateError('storage');
  stage = 'verify';
  final PlatformCloud api = form.api;
  final token = await api.check(value);
  form.api.add(token);
  form.setState(() {});
  await Future<void>.delayed(const Duration(milliseconds: 500));
  if (form.save || form.saved) throw StateError('storage');
  stage = 'continue';
  await form.finish();
  await connect;
  stage = 'dashboard';
  await until(() => stateOf(app.Home)?.board.checked != null);
  await Future<void>.delayed(const Duration(seconds: 3));
  final dynamic h = stateOf(app.Home);
  final dynamic s = h.board.spaces[token.project];
  final ok =
      h.agent == null &&
      !h.api.remembered &&
      h.errors.isEmpty &&
      s.problems.isEmpty &&
      h.board.spaces.length == 1 &&
      !uiError;
  final report = ok
      ? 'PASS running=${s.running.length} queued=${s.waiting.length} allocations=${s.balances.length} ips=${s.addresses.length}'
      : 'FAIL dashboard errors=${h.errors.length} reads=${s.problems.length} render=$uiError';
  stage = 'logout';
  await entry.signOut();
  await until(() => stateOf(app.Home) == null);
  if (!api.closed || api.connected.isNotEmpty) throw StateError('cleanup');
  return report;
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    uiError = true;
  };
  runApp(const app.UCloud());
  const pin =
      'af540ed4ec2cb27a1b9e1eee48ed82c98422de5e4f1a78dac0578a9ae67acda6';
  if (!Platform.isLinux && !Platform.isWindows) exit(1);
  final socket = await SecureSocket.connect(
    '10.0.2.2',
    48619,
    context: SecurityContext(withTrustedRoots: false),
    onBadCertificate: (cert) => sha256.convert(cert.der).toString() == pin,
    timeout: const Duration(seconds: 30),
  );
  if (sha256.convert(socket.peerCertificate!.der).toString() != pin) exit(1);
  socket.writeln(Platform.operatingSystem);
  await socket.flush();
  String result;
  try {
    final value = await socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .first
        .timeout(const Duration(minutes: 4));
    if (value.isEmpty) exit(1);
    result = await probe(value);
  } catch (e) {
    result = 'FAIL $stage ${e.runtimeType}';
  }
  final report = await SecureSocket.connect(
    '10.0.2.2',
    48620,
    context: SecurityContext(withTrustedRoots: false),
    onBadCertificate: (cert) => sha256.convert(cert.der).toString() == pin,
    timeout: const Duration(seconds: 30),
  );
  if (sha256.convert(report.peerCertificate!.der).toString() != pin) exit(1);
  report.writeln(result);
  await report.flush();
  await report.first.timeout(const Duration(seconds: 15));
  await report.close();
  exit(0);
}
