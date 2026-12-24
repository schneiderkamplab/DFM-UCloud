import 'dart:async';

import '../apple_transport.dart';
import 'diagnostics.dart';
import '../ssh_target.dart';

class NativeSession {
  final _ready = Completer<void>();
  final _output = StreamController<List<int>>();
  late final AppleCall _call;
  Stream<List<int>> get stdout => _output.stream;
  Object? status;
  bool _closed = false;

  NativeSession(Future<bool> Function(String) verify, [SshLog? log]) {
    _call = AppleCall((event, value) async {
      switch (event) {
        case 'tcp':
          log?.add(SshEvent.tcp);
        case 'authenticated':
          log?.add(SshEvent.authenticated);
        case 'verify':
          var ok = false;
          try {
            ok = await verify(value as String);
          } catch (_) {
            // A failed keychain read must reject the connection.
          }
          if (!_closed) await _call.send('verify', {'ok': ok});
        case 'ready':
          if (!_ready.isCompleted) _ready.complete();
        case 'data':
          _output.add(value as List<int>);
        case 'end':
          status = value;
          close();
      }
    });
  }

  Future<void> start(
    SshTarget target,
    String user,
    String? pem,
    String? password,
    String command,
    int cols,
    int rows,
  ) async {
    final result = await _call.send('ssh', {
      'host': target.host,
      'port': target.port,
      'user': user,
      'pem': pem,
      'password': password,
      'command': command,
      'cols': cols,
      'rows': rows,
    });
    if (result != true) {
      status = result;
      close();
    }
    await _ready.future;
    if (_closed) throw StateError('SSH unavailable');
  }

  void write(String text) => _call.send('write', {'text': text});
  void resize(int cols, int rows) =>
      _call.send('resize', {'cols': cols, 'rows': rows});

  void close() {
    if (_closed) return;
    _closed = true;
    _call.close();
    if (!_ready.isCompleted) _ready.complete();
    _output.close();
  }
}
