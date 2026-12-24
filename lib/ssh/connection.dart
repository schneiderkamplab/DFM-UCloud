import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'diagnostics.dart';

import 'package:crypto/crypto.dart';
import 'package:dartssh2/dartssh2.dart';

import '../ssh_target.dart';
import 'tmux.dart';
import 'sessions.dart';
import 'portable_keys.dart';
import 'keyboard.dart';
import '../apple_transport.dart';
import 'native_session.dart';

class ShellIdentity {
  final String? pem;
  final List<SSHKeyPair>? keys;
  ShellIdentity(String text, String? passphrase)
    : pem = appleTransport ? text : null,
      keys = appleTransport
          ? null
          : SSHKeyPair.fromPem(portablePem(text), passphrase) {
    if (keys?.isEmpty == true) throw const FormatException();
  }
}

String hostFingerprint(List<int> blob) =>
    'SHA256:${base64.encode(sha256.convert(blob).bytes).replaceAll('=', '')}';

class SshConnection {
  final SshLog? log;
  final void Function(String)? notice;
  final SshTarget target;
  final ShellMode mode;
  final String session;
  final bool Function() current;
  final Future<bool> Function(String) verify;
  final void Function() changed;
  final void Function(String message, bool lost) ended;
  final terminal = ShellTerminal();
  NativeSession? _native;
  SSHClient? _client;
  SSHSession? _channel;
  TmuxControl? control;
  bool _closed = false;
  bool connected = false;
  int cols, rows;

  SshConnection({
    this.log,
    this.notice,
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
    _native?.close();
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
    _native?.write(text);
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
      _native?.resize(cols, rows);
      _channel?.resizeTerminal(cols, rows);
    }
  }

  Future<void> connect(
    String user,
    ShellIdentity? identity,
    String? password, {
    TmuxSession? existing,
    void Function(List<TmuxSession>)? onSessions,
  }) async {
    final remote = onSessions != null
        ? TmuxSession.query
        : existing?.attach(mode) ?? SshTarget.remote(mode, session);
    try {
      if (!current()) return _end('Job or SSH address changed.');
      log?.add(SshEvent.connecting);
      Future<bool> check(String pin) async {
        log?.add(SshEvent.verify);
        final accepted =
            !_closed && current() && await verify(pin) && !_closed && current();
        if (accepted) log?.add(SshEvent.trusted);
        return accepted;
      }

      final Stream<List<int>> output;
      if (appleTransport) {
        final native = _native = NativeSession(check, log);
        await native.start(
          target,
          user,
          identity?.pem,
          password,
          remote,
          cols,
          rows,
        );
        if (_closed || !current()) return _end('Job or SSH address changed.');
        output = native.stdout;
      } else {
        final socket = await SSHSocket.connect(
          target.host,
          target.port,
          timeout: const Duration(seconds: 15),
        );
        if (_closed || !current()) {
          socket.destroy();
          return _end('Job or SSH address changed.');
        }
        log?.add(SshEvent.tcp);
        final client = _client = SSHClient(
          socket,
          username: user,
          identities: identity?.keys ?? [],
          onPasswordRequest: password == null ? null : () => password,
          authTimeout: const Duration(seconds: 90),
          onVerifyHostKeyBlob: (type, _, blob) => check(hostFingerprint(blob)),
        );
        await client.authenticated;
        log?.add(SshEvent.authenticated);
        if (_closed || !current()) return _end('Job or SSH address changed.');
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

        channel.stderr.listen(
          (_) {},
          onError: (_) => _end('SSH interrupted.', true),
        );
        output = channel.stdout.cast<List<int>>();
      }
      if (onSessions != null) {
        final sessions = await TmuxSession.read(output)
            .timeout(const Duration(seconds: 10));
        if (_closed || !current()) return _end('Job or SSH address changed.');
        log?.add(SshEvent.closed);
        close();
        onSessions(sessions);
        return;
      }
      terminal.resize(cols, rows);
      terminal.onOutput = input;
      connected = true;
      log?.add(SshEvent.ready);
      if (mode == ShellMode.integrated) {
        bool sized = false;
        final controller = control = TmuxControl(
          _write,
          terminal.write,
          () {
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
          },
          _end,
          notice: notice,
        );
        changed();
        await for (final line
            in output
                .transform(latin1.decoder)
                .transform(const LineSplitter())) {
          if (_closed) return;
          controller.line(line);
        }
      } else {
        changed();
        await for (final text in output.transform(
          const Utf8Decoder(allowMalformed: true),
        )) {
          if (_closed) return;
          terminal.write(text);
        }
      }
      log?.add(SshEvent.closed);
      final status = _native?.status ?? _channel?.exitCode;
      if (status is int && status != 0 && remote.isNotEmpty ||
          control?.ready == false) {
        _end(
          existing == null
              ? 'Could not start tmux. Try plain SSH.'
              : 'Could not attach. Refresh the tmux session list.',
        );
      } else {
        // tmux may confirm detachment before the SSH server closes without
        // an exit status. Never auto-reattach after that confirmation.
        final lost =
            control?.exited != true &&
            status is! int &&
            _channel?.exitSignal == null;
        _end(lost ? 'SSH interrupted.' : 'Session ended.', lost);
      }
    } catch (error) {
      final reason = switch (error) {
        SSHAuthError() => 'auth',
        SSHHostkeyError() => 'host',
        TimeoutException() => 'timeout',
        SocketException() || SSHSocketError() => 'connect',
        SSHHandshakeError() => 'handshake',
        SSHChannelOpenError() || SSHChannelRequestError() => 'exec',
        _ => _native?.status,
      };
      final event = SshEvent.failure(reason);
      log?.add(event);
      _end(switch (event) {
        SshEvent.host => 'Host key verification failed. Check the fingerprint with the provider.',
        SshEvent.invalidKey => 'Use an unencrypted OpenSSH RSA-4096, OpenSSH Ed25519 or ECDSA PEM key, or an external client.',
        SshEvent.auth =>
          'SSH authentication failed. Check your username and key or password.',
        SshEvent.connect => 'Could not reach the SSH server. Check your network and the job’s SSH address and port.',
        SshEvent.timeout =>
          'SSH setup timed out. Check your connection and try again.',
        SshEvent.hostAlgorithm => 'No compatible server host key algorithm. Your login key has not been checked. Try an external SSH client.',
        SshEvent.keyExchange ||
        SshEvent.cipher ||
        SshEvent.mac => '${event.label}. Try an external SSH client.',
        SshEvent.negotiation =>
          'No compatible SSH algorithms. Try an external SSH client.',
        SshEvent.handshake => 'SSH handshake failed before host verification. Check the SSH address and port.',
        SshEvent.authClosed => 'SSH disconnected during authentication. Check the SSH username and authorized key.',
        SshEvent.closed =>
          'The SSH server closed the connection before the terminal opened.',
        SshEvent.pty => 'The SSH server could not open a pseudo-terminal.',
        SshEvent.protocol => 'SSH protocol error while opening the terminal.',
        SshEvent.exec => 'Could not start the remote terminal. Try plain SSH.',
        _ => connected ? 'SSH interrupted. Check your network and reconnect.' : 'Could not open SSH. View the SSH log to see how far the connection got.',
      }, connected);
    }
  }
}
