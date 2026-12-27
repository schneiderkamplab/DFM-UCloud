import 'sections.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ssh_target.dart';
import 'ssh/shell.dart';
import 'ssh/viewport.dart';
import 'ssh/external.dart';
import 'ssh/preferences.dart';

const _channel = MethodChannel('ucloud/terminal');

class TerminalDialog extends StatefulWidget {
  final SshTarget target;
  final String jobId, account;
  final String? jobName;
  final WidgetBuilder? manageKeys;
  final bool demo;
  final bool Function() current;
  const TerminalDialog({
    required this.target,
    required this.jobId,
    this.jobName,
    this.manageKeys,
    required this.account,
    required this.demo,
    required this.current,
    super.key,
  });
  @override
  State<TerminalDialog> createState() => _TerminalDialogState();
}

class _TerminalDialogState extends State<TerminalDialog> {
  bool get mobile =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;
  bool get mac => defaultTargetPlatform == TargetPlatform.macOS;
  bool get iTerm => external == SshApp.iTerm;
  bool get macLauncher => mac && external != null;
  late final preferences = TerminalPreferences(widget.account, widget.jobId);
  List<SshApp> get available => [
    if (mobile) SshApp.termius,
    if (defaultTargetPlatform == TargetPlatform.iOS) ...[
      SshApp.blink,
      SshApp.handler,
    ] else if (mac) ...[
      SshApp.terminal,
      if (hasITerm) SshApp.iTerm,
    ] else if (mobile)
      SshApp.connectBot
    else if (defaultTargetPlatform == TargetPlatform.windows)
      SshApp.windows
    else if (defaultTargetPlatform == TargetPlatform.linux)
      SshApp.linux,
  ];
  SshApp? external;

  ({ShellMode mode, String session})? previous;
  Future<void> openTerminal({bool reconnect = false}) async {
    if (busy || widget.demo) return;
    if (!widget.current()) {
      setState(
        () => error = 'The job or SSH address changed. Check the job again.',
      );
      return;
    }
    if (external == null) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => EmbeddedShell(
            reconnect: reconnect,
            account: widget.account,
            jobId: widget.jobId,
            target: widget.target,
            mode: mode,
            session: session,
            current: widget.current,
            manageKeys: widget.manageKeys,
            onReady: (name) {
              if (mounted && SshTarget.validSession(name)) {
                setState(() {
                  session = name;
                  revision++;
                });
              }
            },
          ),
        ),
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final ok = await ExternalSsh(
        widget.target,
        mode,
        session,
      ).open(external!, ios: defaultTargetPlatform == TargetPlatform.iOS);
      if (ok) await preferences.save(external, mode, session);
      if (!ok && mounted) {
        setState(
          () => error = 'Could not hand off this address. Use Copy command and connect manually.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'App unavailable. Check the installation or use Copy command.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  int revision = 0;
  bool hasITerm = false, busy = false;
  ShellMode mode = ShellMode.plain;
  late String session;
  String? error;

  @override
  void initState() {
    super.initState();
    session = preferences.suggested;
    if (!widget.demo) {
      busy = true;
      loadPreference();
    }
  }

  Future<void> loadPreference() async {
    SshApp? fallback;
    if (mac) {
      fallback = SshApp.terminal;
      try {
        final prefs = await _channel.invokeMapMethod<String, bool>(
          'preferences',
        );
        hasITerm = prefs?['available'] == true;
        if (hasITerm && prefs?['preferITerm'] == true) fallback = SshApp.iTerm;
      } on PlatformException {
        // Terminal remains available without iTerm2 detection.
      } on MissingPluginException {
        // Tests and unsupported builds can still copy the command.
      }
    }
    final saved = await preferences.load(
      available: available,
      fallback: fallback,
    );
    final returning =
        !widget.demo &&
        saved.app == null &&
        await canReconnect(
          widget.account,
          widget.jobId,
          widget.target,
          saved.mode,
          saved.session,
        );
    if (!mounted) return;
    setState(() {
      if (returning) previous = (mode: saved.mode, session: saved.session);
      external = saved.app;
      mode = saved.mode;
      session = saved.session;
      busy = false;
    });
  }

  Future<void> perform({required bool copy}) async {
    if (busy || widget.demo) return;
    if (!widget.current()) {
      setState(
        () => error = 'The job or SSH address changed. Close this dialog and check the job again.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final command = widget.target.command(mode, session);
      if (copy) {
        await Clipboard.setData(ClipboardData(text: command));
        await preferences.save(external, mode, session);
      } else {
        final opened = await _channel.invokeMethod<String>('open', {
          'iTerm': iTerm,
          if (iTerm && mode == ShellMode.integrated) 'tmuxSession': session,
          'host': widget.target.host,
          'port': widget.target.port,
          'user': ?widget.target.user,
        });
        if (opened == null) throw StateError('No terminal');
        await preferences.save(external, mode, session);
        if (mode != ShellMode.plain &&
            !(opened == 'iTerm2' && mode == ShellMode.integrated)) {
          final remoteMode = opened == 'Terminal' ? ShellMode.tmux : mode;
          await Clipboard.setData(
            ClipboardData(text: SshTarget.remote(remoteMode, session)),
          );
        }
        if (mounted && iTerm && opened == 'Terminal') {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('iTerm2 was unavailable. Opened Terminal instead.'),
            ),
          );
        }
      }
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = copy ? 'Could not copy. Select the command above.' : 'Could not open a terminal. Copy the command and paste it into your terminal.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final valid = mode == ShellMode.plain || SshTarget.validSession(session);
    final enabled = !busy && valid && !widget.demo;
    return AlertDialog(
      scrollable: true,
      title: const Text('SSH terminal'),
      insetPadding: const EdgeInsets.all(14),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      content: SizedBox(
        width: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SettingsSection(widget.jobName ?? 'Destination', [
              SettingDetail('Job #${widget.jobId}', widget.target.endpoint),
              if (previous == (mode: mode, session: session) &&
                  external == null) ...[
                Text(
                  'Last connected · Embedded · ${mode == ShellMode.plain
                      ? "Plain SSH"
                      : mode == ShellMode.integrated
                      ? "tmux -CC · $session"
                      : "tmux · $session"}',
                ),
                FilledButton(
                  onPressed: enabled
                      ? () => openTerminal(reconnect: true)
                      : null,
                  child: const Text('Reconnect'),
                ),
              ],
              if (widget.target.user != null)
                SettingDetail('User', widget.target.user!),
            ]),
            SettingsSection('Open with', [
              if (!widget.demo) ...[
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(labelText: 'Terminal app'),
                  key: ValueKey(external),
                  initialValue: external?.name ?? 'embedded',
                  isExpanded: true,
                  items: [
                    const DropdownMenuItem(
                      value: 'embedded',
                      child: Text('Embedded terminal'),
                    ),
                    for (final app in available)
                      DropdownMenuItem(value: app.name, child: Text(app.label)),
                  ],
                  onChanged: busy
                      ? null
                      : (v) => setState(() {
                          external = SshApp.values
                              .where((e) => e.name == v)
                              .firstOrNull;
                          if (external != null &&
                              !iTerm &&
                              mode == ShellMode.integrated) {
                            mode = ShellMode.tmux;
                          }
                          error = null;
                        }),
                ),
                const SizedBox(height: 12),
              ],
              DropdownButtonFormField<ShellMode>(
                key: ValueKey((mode, external)),
                initialValue: mode,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Connection'),
                items: [
                  const DropdownMenuItem(
                    value: ShellMode.plain,
                    child: Text('Plain SSH'),
                  ),
                  const DropdownMenuItem(
                    value: ShellMode.tmux,
                    child: Text('tmux'),
                  ),
                  if (!widget.demo && external == null)
                    const DropdownMenuItem(
                      value: ShellMode.integrated,
                      child: Text('tmux -CC · Window and pane picker'),
                    ),
                  if (iTerm)
                    const DropdownMenuItem(
                      value: ShellMode.integrated,
                      child: Text('tmux -CC · Tabs in a new window'),
                    ),
                ],
                onChanged: busy
                    ? null
                    : (value) => setState(() => mode = value!),
              ),
              if (mode != ShellMode.plain) ...[
                const SizedBox(height: 12),
                TextFormField(
                  key: ValueKey(revision),
                  initialValue: session,
                  enabled: !busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'tmux session',
                    errorMaxLines: 3,
                    errorText: valid ? null : 'Use 1–64 letters, digits, underscores or hyphens. Start with a letter, digit or underscore.',
                  ),
                  onChanged: (v) => setState(() => session = v),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Rejoin this session or create it if missing. Requires tmux on the job. The session ends when the job stops.',
                ),
                if (external == null)
                  const Text(
                    'You can also browse existing sessions after entering your SSH credentials.',
                  ),
                if (mode == ShellMode.integrated)
                  const Text('Use control mode only with a trusted host.'),
              ],
            ]),
            if (valid)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('SSH command'),
                children: [
                  SelectableText(
                    widget.target.command(mode, session),
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            if (widget.demo)
              const Text('Offline preview only. Connections are disabled.')
            else if (iTerm && mode == ShellMode.integrated)
              const Text(
                'In iTerm2, choose “Run in New Window” to start SSH and attach tmux. Each tmux window opens as a tab with the attaching-window preference.',
              )
            else if (mac && external != null)
              Text(
                'Opens an SSH link using the terminal app’s SSH settings. The command above is for manual use.${mode == ShellMode.plain ? "" : " Copies the tmux command to paste after login."}',
              )
            else if (mobile && external == SshApp.blink)
              const Text(
                'Copies the Blink SSH command. Paste it in Blink Shell after opening.',
              )
            else if (defaultTargetPlatform == TargetPlatform.iOS &&
                external == SshApp.termius)
              const Text(
                'Create an iOS shortcut named “Open Termius” with the Open App action for Termius. This copies the command and runs that shortcut. For SSH links, choose Default SSH app.',
              )
            else if (mobile && external != null)
              Text(
                'Shares the SSH address with the selected app.${mode == ShellMode.plain ? "" : " Copies the tmux command to paste after login."}',
              )
            else if (isDesktopShell && !mac && external != null)
              const Text(
                'Opens the system OpenSSH client. If unavailable, use the embedded terminal or copy the command.',
              ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        if (!widget.demo)
          TextButton(
            onPressed: enabled ? () => perform(copy: true) : null,
            child: const Text('Copy command'),
          ),
        if (!macLauncher && !widget.demo)
          FilledButton(
            onPressed: enabled ? openTerminal : null,
            child: Text(
              external == null
                  ? 'Continue to login'
                  : external == SshApp.blink ||
                        defaultTargetPlatform == TargetPlatform.iOS &&
                            external == SshApp.termius ||
                        mobile && mode != ShellMode.plain
                  ? 'Copy & open ${external!.label}'
                  : 'Open ${external!.label}',
            ),
          ),
        if (macLauncher && !widget.demo)
          FilledButton(
            onPressed: enabled ? () => perform(copy: false) : null,
            child: Text(iTerm ? 'Open iTerm2' : 'Open Terminal'),
          ),
      ],
    );
  }
}
