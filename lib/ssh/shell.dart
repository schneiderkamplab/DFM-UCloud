import '../guides/catalog.dart';
import '../guides/progress.dart';
import '../guides/spotlight.dart';
import '../sections.dart';

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../cloud.dart' show Problem;
import 'key_files.dart';
import 'key_qr.dart' show reviewKey;
import 'key_import.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'identities.dart';

import '../ssh_target.dart';
import 'connection.dart';
import 'diagnostics.dart';
import 'viewport.dart';
import 'tmux.dart';
import 'sessions.dart';
import 'preferences.dart';

String _loginKey(String account, String job, SshTarget target) =>
    'ssh.login.${sha256.convert(utf8.encode(jsonEncode([account, job, target.host, target.port, target.user])))}';
String _connectionTag(ShellMode mode, String session) => sha256
    .convert(
      utf8.encode(
        jsonEncode([mode.name, if (mode != ShellMode.plain) session]),
      ),
    )
    .toString();
Future<bool> canReconnect(
  String account,
  String job,
  SshTarget target,
  ShellMode mode,
  String session,
) async {
  try {
    final data = jsonDecode(
      await sshStore.read(key: _loginKey(account, job, target)) ?? '{}',
    );
    return data['useKey'] == true &&
        data['connection'] == _connectionTag(mode, session);
  } catch (_) {
    return false;
  }
}

class EmbeddedShell extends StatefulWidget {
  final bool reconnect;
  final SshTarget target;
  final ShellMode mode;
  final String session, account, jobId;
  final bool Function() current;
  final WidgetBuilder? manageKeys;
  final ValueChanged<String>? onReady;
  const EmbeddedShell({
    required this.target,
    required this.account,
    required this.jobId,
    required this.mode,
    required this.session,
    required this.current,
    this.manageKeys,
    this.onReady,
    this.reconnect = false,
    super.key,
  });
  @override
  State<EmbeddedShell> createState() => _EmbeddedShellState();
}

class _EmbeddedShellState extends State<EmbeddedShell>
    with WidgetsBindingObserver {
  late final user = TextEditingController(text: widget.target.user);
  final keyText = TextEditingController(), secret = TextEditingController();
  final width = TextEditingController(text: '80'),
      height = TextEditingController(text: '24');
  int get cols => int.tryParse(width.text) ?? 0;
  int get rows => int.tryParse(height.text) ?? 0;
  late String sessionName = widget.session;
  final sessionFocus = FocusNode();
  bool get validSession =>
      widget.mode == ShellMode.plain || SshTarget.validSession(sessionName);
  late final preferences = TerminalPreferences(widget.account, widget.jobId);
  bool useKey = true,
      remember = false,
      stored = false,
      loading = true,
      busy = false,
      background = false;
  bool lost = false, retried = false;
  final log = SshLog();
  final formScroll = ScrollController(keepScrollOffset: false);
  String? error;
  SshConnection? link;
  TmuxSession? attached;
  ShellIdentity? keys;
  Timer? retry, watch;
  late final hostId = sha256.convert(
    utf8.encode('${widget.target.host}:${widget.target.port}'),
  );
  late final loginPreference = _loginKey(
    widget.account,
    widget.jobId,
    widget.target,
  );
  late final ring = KeyRing(widget.account);
  List<DeviceKey> deviceKeys = [];
  DeviceKey? selected;
  bool returning = false;
  int resetZoom = 0;
  double zoom = 1;
  Timer? zoomTimer;
  String get host => 'ssh.pin.$hostId';
  late final identity = HostIdentity(hostId.toString());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  Future<void> load() async {
    try {
      deviceKeys = await ring.list();
      final saved = await identity.exists();
      final grid = await sshStore.read(key: 'ssh.grid');
      final login = await sshStore.read(key: loginPreference);
      final scale = double.tryParse(await sshStore.read(key: 'ssh.zoom') ?? '');
      if (!mounted) return;
      stored = saved;
      if (!stored && deviceKeys.length == 1) selected = deviceKeys.single;
      if (scale != null && scale >= .65 && scale <= 4) zoom = scale;
      if (login != null) {
        try {
          final settings = jsonDecode(login);
          if (settings case {'user': String name, 'useKey': bool key}) {
            final previous = settings['device'];
            if (previous is String) {
              selected = deviceKeys
                  .where((k) => k.fingerprint == previous)
                  .firstOrNull;
            }
            if (name.trim().isNotEmpty) {
              returning =
                  key &&
                  (previous is String ? selected != null : stored) &&
                  settings['connection'] ==
                      _connectionTag(widget.mode, sessionName);
              if (previous == null && stored) selected = null;
              user.text = name;
              useKey = key;
            }
          }
        } on FormatException {
          /* Keep provider defaults. */
        }
      }
      if (grid != null && RegExp(r'^\d{2,3}x\d{2,3}$').hasMatch(grid)) {
        width.text = grid.split('x').first;
        height.text = grid.split('x').last;
      }
    } catch (_) {
      error = 'Could not read secure storage. Check device access.';
    } finally {
      if (mounted) setState(() => loading = false);
      if (mounted &&
          error == null &&
          widget.reconnect &&
          returning &&
          widget.current()) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              widget.current() &&
              ModalRoute.of(context)?.isCurrent == true) {
            connect();
          }
        });
      }
    }
  }

  Future<void> saveSetting(String key, String value) async {
    try {
      await sshStore.write(key: key, value: value);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save terminal settings.')),
        );
      }
    }
  }

  void zoomChanged(double scale) {
    setState(() => zoom = scale);
    zoomTimer?.cancel();
    zoomTimer = Timer(const Duration(milliseconds: 350), saveZoom);
  }

  void saveZoom() => unawaited(saveSetting('ssh.zoom', zoom.toString()));

  Future<bool> verify(String fingerprint) async {
    final pin = await sshStore.read(key: host);
    if (!mounted || !widget.current()) return false;
    if (pin != null) {
      if (pin != fingerprint) {
        error =
            'Host key changed. Connection blocked. Verify the new key independently before forgetting the old one. Received $fingerprint';
      }
      return pin == fingerprint;
    }
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Verify SSH host key'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsSection('First connection', [
              SettingDetail('Host', widget.target.host),
              SettingDetail('Port', '${widget.target.port}'),
            ]),
            SettingsSection(
              'Fingerprint',
              [SelectableText(fingerprint)],
              action: IconButton(
                tooltip: 'Copy fingerprint',
                icon: const Icon(Icons.copy),
                onPressed: () =>
                    Clipboard.setData(ClipboardData(text: fingerprint)),
              ),
            ),
            const SettingNotice(
              'Compare this fingerprint with a trusted source before accepting.',
              warning: true,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Trust and save'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted || !widget.current()) return false;
    await sshStore.write(key: host, value: fingerprint);
    return true;
  }

  Future<void> forget(String action) async {
    final fingerprint = action == 'Forget host fingerprint';
    final login = action == 'Reset job login';

    retry?.cancel();
    lost = false;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$action?'),
        content: Text(
          '${fingerprint
              ? "Verify the server fingerprint again on the next connection. The saved identity and login stay in place."
              : login
              ? "Clear the username and login method for this job. The saved fingerprint and key stay in place."
              : "Remove the saved private key for this address only. The server fingerprint and job preferences stay in place."} Device library keys and public keys registered on UCloud are unchanged.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(login ? 'Reset' : 'Forget'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      if (fingerprint) {
        await sshStore.delete(key: host);
      } else if (login) {
        await sshStore.delete(key: loginPreference);
      } else {
        await identity.forget();
      }
      if (mounted) {
        setState(() {
          error = null;
          if (fingerprint) return;
          if (!login) {
            stored = false;
            return;
          }
          selected = null;
          user.text = widget.target.user ?? '';
          useKey = true;
          remember = false;
          secret.clear();
          keyText.clear();
          keys = null;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => error = 'Could not forget host.');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) background = true;
    if (state == AppLifecycleState.resumed) {
      background = false;
      reconnect();
    }
  }

  void reconnect() {
    if (!lost ||
        background ||
        retried ||
        busy ||
        keys == null ||
        widget.mode == ShellMode.plain ||
        !widget.current()) {
      return;
    }
    retry?.cancel();
    retry = Timer(const Duration(seconds: 2), () {
      if (mounted && !background && lost && !busy) connect(rejoin: true);
    });
  }

  void finish(String message, bool interrupted) {
    if (!mounted) return;
    watch?.cancel();
    setState(() {
      error ??= message;
      busy = false;
      link = null;
      lost = interrupted;
    });
    reconnect();
  }

  final credentialFocus = FocusNode();
  String? credentialHint;
  Future<void> connect({
    bool rejoin = false,
    bool browse = false,
    TmuxSession? existing,
  }) async {
    retry?.cancel();
    if (busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (browse &&
        user.text.trim().isNotEmpty &&
        (useKey
            ? !stored && selected == null && keyText.text.trim().isEmpty
            : secret.text.isEmpty)) {
      setState(
        () => credentialHint =
            'To list sessions, ${useKey ? "choose or paste an SSH key" : "enter your SSH password"}.',
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || credentialFocus.context == null) return;
        credentialFocus.requestFocus();
        Scrollable.ensureVisible(credentialFocus.context!, alignment: .45);
      });
      return;
    }
    credentialHint = null;
    if (formScroll.hasClients) formScroll.jumpTo(0);
    if (user.text.trim().isEmpty ||
        cols < 40 ||
        cols > 300 ||
        rows < 12 ||
        rows > 120) {
      setState(
        () => error = 'Enter a username, 40–300 columns and 12–120 rows.',
      );
      return;
    }
    setState(() {
      error = null;
      busy = true;
      lost = false;
      retried = rejoin;
    });
    log.begin(useKey: useKey, retry: rejoin);
    String? pem;
    try {
      if (!rejoin) {
        attached = existing;
        keys = null;
        if (useKey) {
          pem = selected != null
              ? await ring.read(selected!)
              : stored
              ? await identity.read()
              : keyText.text.trim();
          if (!mounted) return;
          if (pem == null || pem.isEmpty) {
            log.add(SshEvent.invalidKey);
            return finish('Enter a private key.', false);
          }
          try {
            // Older versions could remember a still-encrypted pasted key.
            if (selected == null && stored && needsUnlock(pem)) {
              final imported = await readIdentity(context, pem);
              if (!mounted) return;
              if (imported == null) {
                return finish('Key import canceled.', false);
              }
              if (!await reviewKey(
                context,
                'Update saved key?',
                'Store the unlocked copy for this address in device secure storage so future connections need no passphrase.',
                'Save key',
              )) {
                return finish('Key import canceled.', false);
              }
              if (!mounted || !widget.current()) return;
              await identity.save(imported);
              pem = imported;
            }
            keys = ShellIdentity(pem, null);
          } catch (_) {
            log.add(SshEvent.invalidKey);
            return finish(
              'Cannot read this SSH key. Check its format and passphrase.',
              false,
            );
          }
        } else if (secret.text.isEmpty) {
          log.add(SshEvent.failed);
          return finish('Enter an SSH password.', false);
        }
      }
      if (!mounted) return;
      var rememberConnection = !rejoin;
      final connection = link = SshConnection(
        log: log,
        target: widget.target,
        mode: widget.mode,
        session: sessionName,
        current: widget.current,
        verify: verify,
        cols: cols,
        rows: rows,
        ended: finish,
        notice: (message) {
          if (!mounted) return;
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
        },
        changed: () {
          if (!mounted) return;
          if (rememberConnection &&
              (widget.mode != ShellMode.integrated ||
                  link?.control?.selected != null)) {
            rememberConnection = false;
            final name = attached?.name ?? sessionName;
            if (SshTarget.validSession(name)) sessionName = name;
            unawaited(
              saveSetting(
                loginPreference,
                jsonEncode({
                  'user': user.text.trim(),
                  'useKey': useKey,
                  'device': selected?.fingerprint,
                  if (useKey &&
                      (selected != null || stored || remember) &&
                      (widget.mode == ShellMode.plain || name == sessionName))
                    'connection': _connectionTag(widget.mode, sessionName),
                }),
              ),
            );
            widget.onReady?.call(name);
            unawaited(preferences.connected(widget.mode, name));
          }
          if (busy) {
            if (!rejoin) {
              unawaited(saveSetting('ssh.grid', '${cols}x$rows'));
            }
            secret.clear();
            keyText.clear();
            if (selected == null &&
                remember &&
                !stored &&
                pem != null &&
                useKey) {
              save(pem!);
            }
            pem = null;
          }
          setState(() => busy = false);
        },
      );
      watch = Timer.periodic(const Duration(seconds: 2), (_) {
        if (!widget.current()) {
          connection.close();
          finish('Job or SSH address changed.', false);
        }
      });
      List<TmuxSession>? sessions;
      await connection.connect(
        user.text.trim(),
        keys,
        useKey ? null : secret.text,
        existing: attached,
        onSessions: browse ? (result) => sessions = result : null,
      );
      if (!mounted || !browse || link != connection || sessions == null) return;
      watch?.cancel();
      final last = await preferences.lastSession(sessions!.map((s) => s.name));
      if (!mounted || link != connection) return;
      bool create = false;
      final choice = await showDialog<TmuxSession>(
        context: context,
        builder: (c) => SessionPicker(
          sessions!,
          last: last,
          create: () {
            create = true;
            Navigator.pop(c);
          },
        ),
      );
      if (!mounted || link != connection) return;
      setState(() {
        link = null;
        busy = false;
      });
      if (choice != null) await connect(existing: choice);
      if (create) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && sessionFocus.context != null) {
            sessionFocus.requestFocus();
            Scrollable.ensureVisible(sessionFocus.context!, alignment: .4);
          }
        });
      }
    } catch (_) {
      link?.close();
      log.add(SshEvent.failed);
      finish('Could not open SSH or access secure storage.', false);
    }
  }

  String? get commandPreview {
    if (!validSession) return null;
    final name = user.text.trim();
    final target = name.isEmpty ? widget.target : widget.target.withUser(name);
    return target?.command(widget.mode, sessionName);
  }

  Future<void> copyCommand(String command) async {
    if (!widget.current()) {
      setState(() => error = 'Job or SSH address changed.');
      return;
    }
    final name = sessionName;
    try {
      await Clipboard.setData(ClipboardData(text: command));
      if (mounted) widget.onReady?.call(name);
      await preferences.save(null, widget.mode, name);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('SSH command copied')));
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not copy the SSH command.');
      }
    }
  }

  Future<void> save(String pem) async {
    try {
      await identity.save(pem);
      if (mounted) setState(() => stored = true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save SSH identity.')),
        );
      }
    }
  }

  @override
  void dispose() {
    if (zoomTimer?.isActive == true) {
      zoomTimer!.cancel();
      saveZoom();
    }
    WidgetsBinding.instance.removeObserver(this);
    retry?.cancel();
    watch?.cancel();
    link?.close();
    for (final c in [user, secret, keyText, width, height]) {
      c.dispose();
    }
    credentialFocus.dispose();
    sessionFocus.dispose();
    formScroll.dispose();
    super.dispose();
  }

  void showLog() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('SSH log'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (error != null) SettingNotice(error!, warning: true),
            if (log.stages.isNotEmpty)
              SettingsSection('Connection steps', [
                for (final e in log.stages.entries)
                  SettingDetail(e.key, e.value),
              ]),
            if (log.hint != null) SettingNotice(log.hint!),
            const Text(
              'Elapsed time and connection steps only. Cleared on the next manual attempt or when you leave this screen.',
            ),
            const Divider(),
            SelectableText(log.text),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          if (error != null)
            FilledButton(
              onPressed: () {
                Navigator.pop(context);
                if (formScroll.hasClients) {
                  formScroll.jumpTo(0);
                }
              },
              child: const Text('SSH settings'),
            ),
        ],
      ),
    );
  }

  Future<void> manageKeys() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: widget.manageKeys!),
    );
    if (!mounted) return;
    try {
      final latest = await ring.list();
      if (!mounted) return;
      setState(() {
        deviceKeys = latest;
        selected =
            latest.where((k) => k.public == selected?.public).firstOrNull ??
            (!stored && latest.length == 1 ? latest.single : null);
      });
    } catch (_) {
      if (mounted) setState(() => error = 'Cannot load device keys.');
    }
  }

  Widget form() => SingleChildScrollView(
    controller: formScroll,
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null)
          Card(
            margin: const EdgeInsets.only(bottom: 16),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error!,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  if (!log.isEmpty)
                    TextButton.icon(
                      onPressed: showLog,
                      icon: const Icon(Icons.receipt_long_outlined),
                      label: const Text('View SSH log'),
                    ),
                ],
              ),
            ),
          ),
        Text(
          '${widget.target.endpoint} · #${widget.jobId}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        if (widget.mode != ShellMode.plain)
          SettingsSection(
            widget.mode == ShellMode.integrated ? 'tmux -CC' : 'tmux',
            [
              OutlinedButton.icon(
                onPressed: () => connect(browse: true),
                icon: const Icon(Icons.list_alt),
                label: const Text('Browse existing tmux sessions'),
              ),
              const SizedBox(height: 12),
              TmuxSessionField(
                name: sessionName,
                focusNode: sessionFocus,
                onChanged: (value) => setState(() => sessionName = value),
              ),
              if (commandPreview case final String command)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('SSH command'),
                  children: [
                    SelectableText(command),
                    TextButton(
                      onPressed: () => copyCommand(command),
                      child: const Text('Copy command'),
                    ),
                  ],
                ),
            ],
          ),
        SettingsSection('Account', [
          TextField(
            controller: user,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'SSH username'),
            autocorrect: false,
            enableSuggestions: false,
          ),
          const SizedBox(height: 16),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Private key')),
              ButtonSegment(value: false, label: Text('Password')),
            ],
            selected: {useKey},
            onSelectionChanged: (v) => setState(() {
              credentialHint = null;
              useKey = v.single;
              secret.clear();
            }),
          ),
          if (useKey && deviceKeys.isNotEmpty)
            DropdownButtonFormField<String>(
              key: ValueKey(selected?.fingerprint),
              initialValue: selected?.fingerprint ?? '',
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'SSH identity'),
              items: [
                DropdownMenuItem(
                  value: '',
                  child: Text(
                    stored ? 'Saved for this address' : 'Paste a private key',
                  ),
                ),
                for (final k in deviceKeys)
                  DropdownMenuItem(value: k.fingerprint, child: Text(k.label)),
              ],
              onChanged: (v) => setState(() {
                credentialHint = null;
                selected = deviceKeys
                    .where((k) => k.fingerprint == v)
                    .firstOrNull;
                keyText.clear();
                remember = false;
              }),
            ),
          if (credentialHint != null)
            SettingNotice(credentialHint!, warning: true),
          if (useKey && !stored && selected == null) ...[
            const Text(
              'Generate or import a key under Access → SSH keys → On this device.',
            ),
            OutlinedButton.icon(
              focusNode: credentialFocus,
              icon: const Icon(Icons.content_paste),
              label: Text(
                keyText.text.isEmpty
                    ? 'Paste OpenSSH or PEM key'
                    : 'Key pasted · Replace',
              ),
              onPressed: () async {
                try {
                  final data = await Clipboard.getData(Clipboard.kTextPlain);
                  if (!mounted || data?.text == null) return;
                  final imported = await readIdentity(context, data!.text!);
                  if (!mounted || imported == null) return;
                  setState(() {
                    keyText.text = imported;
                    credentialHint = null;
                  });
                } catch (e) {
                  if (mounted) {
                    setState(
                      () => credentialHint = e is Problem
                          ? e.text
                          : 'Could not import the private key.',
                    );
                  }
                }
              },
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: remember,
              onChanged: (v) => setState(() => remember = v!),
              title: const Text('Save key securely for this address'),
            ),
          ],
          if (useKey && stored && selected == null)
            const Text('Using the saved key for this address.'),
          if (!useKey)
            TextField(
              controller: secret,
              focusNode: credentialFocus,
              onChanged: (_) {
                if (credentialHint != null) {
                  setState(() => credentialHint = null);
                }
              },
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(labelText: 'SSH password'),
            ),
          if (useKey && widget.manageKeys != null)
            TextButton.icon(
              onPressed: manageKeys,
              icon: const Icon(Icons.key),
              label: const Text('Manage or receive SSH keys'),
            ),
        ]),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Minimum terminal size'),
          subtitle: Text('${width.text} × ${height.text}'),
          children: [
            Row(
              children: [
                for (final pair in [(width, 'Columns'), (height, 'Rows')])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: TextField(
                        controller: pair.$1,
                        onChanged: (_) => setState(() {}),
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(labelText: pair.$2),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              isDesktopShell
                  ? 'Drag to pan. Scroll vertically, Shift-scroll horizontally or Ctrl-scroll to zoom. Double-click to reset.'
                  : 'Tap for the keyboard. Pinch to zoom, drag to pan, hold to find the cursor and double-tap to reset.',
            ),
          ],
        ),
        if (widget.mode != ShellMode.plain && useKey)
          const Text(
            'If interrupted, SSH will try to rejoin once while this screen is open.',
          ),
        const SizedBox(height: 12),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Host trust'),
          children: [
            for (final action in [
              'Forget host fingerprint',
              if (stored) 'Forget saved identity',
              'Reset job login',
            ])
              TextButton(onPressed: () => forget(action), child: Text(action)),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = link;
    final control = c?.control;
    final live = c?.connected == true;
    final tmux = widget.mode != ShellMode.plain;
    final compact =
        live &&
        MediaQuery.sizeOf(context).height -
                MediaQuery.viewInsetsOf(context).bottom <
            195;
    return PopScope(
      canPop: !live,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || !live) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(!tmux ? 'Disconnect SSH?' : 'Detach tmux?'),
            content: Text(
              !tmux
                  ? 'Foreground programs may exit. Disconnecting does not stop the job.'
                  : control?.selected != null
                  ? 'The tmux session and job will keep running.'
                  : 'The tmux session normally stays available to reattach. Disconnecting does not stop the job.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(!tmux ? 'Disconnect' : 'Detach'),
              ),
            ],
          ),
        );
        if (leave == true && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        backgroundColor: live ? Colors.black : null,
        bottomNavigationBar: live || busy || loading
            ? null
            : SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: FilledButton(
                    onPressed: validSession ? () => connect() : null,
                    child: Text(
                      returning && useKey && sessionName == widget.session
                          ? 'Reconnect'
                          : 'Connect',
                    ),
                  ),
                ),
              ),
        appBar: compact
            ? null
            : AppBar(
                title: Text(
                  control?.prefix == true
                      ? 'Ctrl+B · tmux'
                      : live
                      ? widget.target.host
                      : 'SSH connection',
                ),
                actions: [
                  IconButton(
                    tooltip: 'Terminal tour',
                    icon: const Icon(Icons.help_outline),
                    onPressed: () => spotlight(
                      context,
                      GuideBook(widget.account),
                      Guide.terminal,
                    ),
                  ),
                  if (live)
                    IconButton(
                      tooltip: 'View SSH log',
                      onPressed: showLog,
                      icon: const Icon(Icons.receipt_long_outlined),
                    ),
                  if (live)
                    TextButton(
                      onPressed: () {
                        zoomChanged(1);
                        setState(() => resetZoom++);
                      },
                      child: Tooltip(
                        message: 'Reset zoom',
                        child: Text('${(zoom * 100).round()}%'),
                      ),
                    ),
                  if (live) TmuxMenu(control, c!.input),
                  if (live)
                    IconButton(
                      tooltip: !tmux ? 'Disconnect' : 'Detach tmux',
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(Icons.link_off),
                    ),
                ],
              ),
        body: SafeArea(
          child: loading || busy
              ? const Center(child: CircularProgressIndicator())
              : c == null
              ? Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: form(),
                  ),
                )
              : Column(
                  children: [
                    if (!compact && control != null)
                      TmuxTabs(control, attached?.name ?? sessionName),
                    Expanded(
                      child: TerminalViewport(
                        c.terminal,
                        key: ValueKey(resetZoom),
                        initialZoom: zoom,
                        onZoom: zoomChanged,
                        minCols: cols,
                        minRows: rows,
                        resize: (w, h) {
                          c.resize(w, h);
                          if (mounted) setState(() {});
                        },
                      ),
                    ),
                    if (!isDesktopShell || compact)
                      Material(
                        child: Row(
                          children: [
                            if (compact) TmuxMenu(control, c.input),
                            if (!isDesktopShell)
                              Expanded(child: KeyBar(c.terminal)),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

class TmuxMenu extends StatelessWidget {
  const TmuxMenu(this.control, this.input, {super.key});
  final TmuxControl? control;
  final void Function(String) input;

  @override
  Widget build(BuildContext context) => PopupMenuButton<Object>(
    tooltip: 'tmux windows and panes',
    icon: const Icon(Icons.view_quilt_outlined),
    onSelected: (item) {
      final control = this.control;
      if (control == null) {
        if (item is TmuxAction) input('\x02${item.key}');
        return;
      }
      control.prefix = false;
      if (item is TmuxAction) {
        control.perform(item);
      } else if (item is Pane) {
        control.select(item);
      } else {
        control.refresh();
      }
    },
    itemBuilder: (_) => [
      if (control == null)
        const PopupMenuItem<Object>(
          enabled: false,
          child: Text('Sends Ctrl+B shortcuts. Use only inside tmux.'),
        ),
      for (final action in TmuxAction.values)
        PopupMenuItem<Object>(
          value: action,
          enabled: control == null || control?.selected != null,
          child: Text(action.label),
        ),
      if (control case final control?) ...[
        const PopupMenuDivider(),
        for (final pane in control.panes)
          CheckedPopupMenuItem<Object>(
            value: pane,
            checked: pane.id == control.selected?.id,
            child: Text(pane.label),
          ),
        const PopupMenuItem<Object>(
          value: 'refresh',
          child: Text('Refresh panes'),
        ),
      ],
    ],
  );
}

class TmuxTabs extends StatelessWidget {
  final TmuxControl control;
  final String name;
  const TmuxTabs(this.control, this.name, {super.key});
  Widget windowTab(Pane pane) {
    final selected = control.selected?.window == pane.window;
    // The terminal strip stays dark even when the app theme changes.
    return Semantics(
      selected: selected,
      child: TextButton(
        style: TextButton.styleFrom(
          foregroundColor: selected ? const Color(0xff132841) : Colors.white,
          backgroundColor: selected
              ? const Color(0xff7be5cd)
              : const Color(0xff132841),
        ),
        onPressed: () => control.select(pane),
        child: Text(
          'Window ${pane.window}',
          style: selected ? const TextStyle(fontWeight: FontWeight.bold) : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final windows = <int, Pane>{};
    for (final pane in control.panes) {
      if (pane.active || !windows.containsKey(pane.window)) {
        windows[pane.window] = pane;
      }
    }
    return Material(
      color: const Color(0xff132841),
      child: Row(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * .3,
            ),
            child: Padding(
              padding: const EdgeInsets.only(left: 10),
              child: Tooltip(
                message: name,
                child: Text(
                  name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff7be5cd),
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final entry in windows.entries) windowTab(entry.value),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'New tmux window',
            color: Colors.white,
            onPressed: control.selected == null
                ? null
                : () => control.perform(TmuxAction.create),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
    );
  }
}
