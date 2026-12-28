import 'dart:io';

enum ShellMode { plain, tmux, integrated }

/// Only accept the provider's simple SSH syntax. Never forward provider
/// options, remote commands, local paths or the original command line.
class SshTarget {
  final String host;
  final String? user;
  final int? _port;
  const SshTarget._(this.host, this.user, this._port);

  int get port => _port ?? 22;
  String get endpoint =>
      '${host.contains(':') ? '[$host]' : host}:$port${_port == null ? " (default)" : ""}';

  static SshTarget? parse(String input) {
    final words = input.trim().split(RegExp(r'[ \t]+'));
    if (words.first != 'ssh') return null;
    String? user, host;
    int? port;
    for (var i = 1; i < words.length; i++) {
      final word = words[i];
      if (word.startsWith('-p')) {
        if (port != null || (word == '-p' && i + 1 == words.length)) {
          return null;
        }
        final raw = word == '-p' ? words[++i] : word.substring(2);
        if (!RegExp(r'^[0-9]{1,5}$').hasMatch(raw)) return null;
        port = int.parse(raw);
        if (port < 1 || port > 65535) return null;
      } else if (word == '-l') {
        if (user != null || ++i == words.length) return null;
        user = words[i];
      } else {
        if (host != null || word.startsWith('-')) return null;
        final parts = word.split('@');
        if (parts.length > 2 || (parts.length == 2 && user != null)) {
          return null;
        }
        if (parts.length == 2) user = parts.first;
        host = parts.last;
      }
    }
    if (user != null && !_username.hasMatch(user)) return null;
    if (host == null || host.length > 253) return null;
    if (host.startsWith('[') && host.endsWith(']') && host.contains(':')) {
      host = host.substring(1, host.length - 1);
    }
    if (host.contains(':')) {
      if (!RegExp(r'^[a-fA-F0-9:.]+$').hasMatch(host) ||
          InternetAddress.tryParse(host) == null) {
        return null;
      }
    } else if (!RegExp(r'^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$').hasMatch(host)) {
      return null;
    }
    return SshTarget._(host, user, port);
  }

  static final _username = RegExp(r'^[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,127}$');

  SshTarget? withUser(String name) =>
      _username.hasMatch(name) ? SshTarget._(host, name, _port) : null;

  static bool validSession(String name) =>
      RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_-]{0,63}$').hasMatch(name);

  static String remote(ShellMode mode, String session) {
    final tmux = mode != ShellMode.plain;
    if (tmux && !validSession(session)) {
      throw const FormatException('Invalid session name');
    }
    if (!tmux) return '';
    return [
      'tmux',
      if (mode == ShellMode.integrated) '-CC',
      'new-session',
      '-A',
      '-s',
      session,
    ].join(' ');
  }

  String command(ShellMode mode, String session) =>
      ['ssh', ...arguments(mode, session)].join(' ');

  List<String> arguments(ShellMode mode, String session) {
    final tmux = mode != ShellMode.plain;
    return [
      '-a',
      '-x',
      if (tmux) '-t',
      '-p',
      '$port',
      if (user != null) ...['-l', user!],
      '--',
      host,
      if (tmux) remote(mode, session),
    ];
  }
}
