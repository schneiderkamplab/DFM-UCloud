import 'dart:io';

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ssh_target.dart';

enum SshApp {
  terminal('Terminal'),
  iTerm('iTerm2'),
  windows('Windows Terminal'),
  linux('System terminal'),
  blink('Blink Shell'),
  termius('Termius'),
  connectBot('ConnectBot'),
  handler('Default SSH app');

  const SshApp(this.label);
  final String label;
}

class ExternalSsh {
  final SshTarget target;
  final ShellMode mode;
  final String session;
  const ExternalSsh(this.target, this.mode, this.session);
  Uri get uri => Uri(
    scheme: 'ssh',
    host: target.host,
    userInfo: target.user ?? '',
    port: target.port,
  );
  String get remote => SshTarget.remote(
    mode == ShellMode.integrated ? ShellMode.tmux : mode,
    session,
  );
  String get blinkCommand => [
    'ssh',
    '-p',
    '${target.port}',
    if (remote.isNotEmpty) '-t',
    if (target.user != null) '${target.user}@${target.host}' else target.host,
    if (remote.isNotEmpty) remote,
  ].join(' ');

  Uri iosDestination(SshApp app) => switch (app) {
    SshApp.blink => Uri.parse('blinkshell://'),
    SshApp.termius => Uri.parse('shortcuts://run-shortcut?name=Open%20Termius'),
    _ => uri,
  };

  /// Never pass a provider command to a shell. Only known apps and separate
  /// OpenSSH arguments are allowed, with standard tmux for external clients.
  Future<bool> openDesktop(
    SshApp app,
    Map<String, String> env,
    Future<void> Function(String, List<String>) start,
  ) async {
    final args = target.arguments(
      mode == ShellMode.integrated ? ShellMode.tmux : mode,
      session,
    );
    final local = env['LOCALAPPDATA'], root = env['SystemRoot'];
    final candidates = switch (app) {
      SshApp.windows => [
        if (local != null && root != null)
          (
            '$local\\Microsoft\\WindowsApps\\wt.exe',
            ['new-tab', '$root\\System32\\OpenSSH\\ssh.exe', ...args],
          ),
      ],
      SshApp.linux => [
        for (final name in [
          'x-terminal-emulator',
          'gnome-terminal',
          'konsole',
          'xterm',
        ])
          (
            '/usr/bin/$name',
            [name == 'gnome-terminal' ? '--' : '-e', '/usr/bin/ssh', ...args],
          ),
      ],
      _ => throw ArgumentError('Expected desktop app'),
    };
    for (final (program, arguments) in candidates) {
      try {
        await start(program, arguments);
        return true;
      } on ProcessException {
        continue;
      }
    }
    return false;
  }

  Future<bool> open(SshApp app, {required bool ios}) async {
    if (app == SshApp.windows || app == SshApp.linux) {
      return openDesktop(app, Platform.environment, (program, args) async {
        await Process.start(program, args, mode: ProcessStartMode.detached);
      });
    }
    if (ios && app == SshApp.blink) {
      await Clipboard.setData(ClipboardData(text: blinkCommand));
      return launchUrl(
        iosDestination(app),
        mode: LaunchMode.externalApplication,
      );
    }
    if (ios && app == SshApp.termius) {
      await Clipboard.setData(
        ClipboardData(
          text: target.command(
            remote.isEmpty ? ShellMode.plain : ShellMode.tmux,
            session,
          ),
        ),
      );
      return launchUrl(
        iosDestination(app),
        mode: LaunchMode.externalApplication,
      );
    }
    if (remote.isNotEmpty) await Clipboard.setData(ClipboardData(text: remote));
    if (ios) return launchUrl(uri, mode: LaunchMode.externalApplication);
    return await const MethodChannel('ucloud/ssh').invokeMethod<bool>('open', {
          'app': app.name,
          'uri': uri.toString(),
        }) ??
        false;
  }
}
