import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:xterm/xterm.dart';

import '../ssh_target.dart';
import 'tmux.dart';

String hostFingerprint(List<int> blob) =>
    'SHA256:${base64.encode(sha256.convert(blob).bytes).replaceAll('=', '')}';

class SshConnection {
  final SshTarget target;
  final ShellMode mode;
  final String session;
  final bool Function() current;
  final Future<bool> Function(String) verify;
  final void Function() changed;
  final void Function(String message, bool lost) ended;
  final terminal = Terminal(maxLines: 5000);
  SSHClient? _client;
  SSHSession? _channel;
  TmuxControl? control;
  bool _closed = false;
  bool connected = false;
  int cols, rows;

  SshConnection({
    required this.target,
    required this.mode,
    required this.session,
    required this.current,
    required this.verify,
    required this.changed,
    required this.ended,
    required this.cols,
    required this.rows,
  });

  void close() {
    _closed = true;
    connected = false;
    terminal.onOutput = null;
    _channel?.close();
    _client?.close();
  }

  void _end(String message, [bool lost = false]) {
    if (_closed) return;
    close();
    ended(message, lost);
  }

  void _write(String text) {
    if (_closed) return;
    if (!current()) return _end('Job or SSH address changed.');
    _channel?.write(utf8.encode(text));
  }

  void input(String text) {
    if (control == null) {
      _write(text);
    } else {
      control!.input(text);
    }
  }

  void resize(int width, int height) {
    if (cols == width && rows == height) return;
    cols = width;
    rows = height;
    if (_closed) return;
    if (control != null) {
      control!.resize(cols, rows);
    } else {
      terminal.resize(cols, rows);
      _channel?.resizeTerminal(cols, rows);
    }
  }

  Future<void> connect(
    String user,
    List<SSHKeyPair> keys,
    String? password,
  ) async {
    final remote = SshTarget.remote(mode, session);
    try {
      if (!current()) return _end('Job or SSH address changed.');
      final socket = await SSHSocket.connect(
        target.host,
        target.port,
        timeout: const Duration(seconds: 15),
      );
      if (_closed || !current()) {
        socket.destroy();
        return _end('Job or SSH address changed.');
      }
      final client = _client = SSHClient(
        socket,
        username: user,
        identities: keys,
        onPasswordRequest: password == null ? null : () => password,
        authTimeout: const Duration(seconds: 90),
        onVerifyHostKeyBlob: (type, _, blob) async =>
            !_closed &&
            await verify(hostFingerprint(blob)) &&
            !_closed &&
            current(),
      );
      await client.authenticated;
      if (_closed || !current()) return _end('Job or SSH address changed.');
      terminal.resize(cols, rows);
      final pty = SSHPtyConfig(width: cols, height: rows);
      final channel = _channel =
          await (remote.isEmpty
                  ? client.shell(pty: pty)
                  : client.execute(remote, pty: pty))
              .timeout(const Duration(seconds: 15));
      if (_closed) {
        channel.close();
        return;
      }
      terminal.onOutput = input;
      connected = true;
      channel.stderr.listen(
        (_) {},
        onError: (_) => _end('SSH interrupted.', true),
      );
      if (mode == ShellMode.integrated) {
        bool sized = false;
        final controller = control = TmuxControl(_write, terminal.write, () {
          if (_closed) return;
          if (!sized) {
            sized = true;
            control!.resize(cols, rows);
          }
          final p = control!.selected;
          if (p != null &&
              (terminal.viewWidth != p.width ||
                  terminal.viewHeight != p.height)) {
            terminal.resize(p.width, p.height);
          }
          changed();
        }, _end);
        changed();
        await for (final line
            in channel.stdout
                .cast<List<int>>()
                .transform(latin1.decoder)
                .transform(const LineSplitter())) {
          if (_closed) return;
          controller.line(line);
        }
      } else {
        changed();
        await for (final text in channel.stdout.cast<List<int>>().transform(
          const Utf8Decoder(allowMalformed: true),
        )) {
          if (_closed) return;
          terminal.write(text);
        }
      }
      if (channel.exitCode != null &&
              channel.exitCode != 0 &&
              remote.isNotEmpty ||
          control?.ready == false) {
        _end('Could not start tmux. Try plain SSH.');
      } else {
        final lost = channel.exitCode == null && channel.exitSignal == null;
        _end(lost ? 'SSH interrupted.' : 'Session ended.', lost);
      }
    } on SSHAuthError {
      _end(
        'SSH authentication failed. Check your username and key or password.',
      );
    } on SSHHostkeyError {
      _end(
        'Host key verification failed. Check the fingerprint with the provider.',
      );
    } catch (_) {
      _end('Could not maintain the SSH connection.', connected);
    }
  }
}
