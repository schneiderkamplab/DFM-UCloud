import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:file_selector/file_selector.dart';

import '../apple_transport.dart';
import '../cloud.dart';
import '../sections.dart';
import 'portable_keys.dart';
import 'identities.dart';
import 'key_qr.dart';

part 'registrations.dart';

enum KeyPane { cloud, local, send, receive }

const keyLocations = ['Registered on UCloud', 'On this device'];
const shortLocations = ['UCloud', 'This device'];

class KeyManager extends StatefulWidget {
  const KeyManager(
    this.api,
    this.project,
    this.workspace, {
    this.pane,
    this.onTransfer,
    this.selectedFingerprint,
    super.key,
  });
  final KeyPane? pane;
  final String? selectedFingerprint;
  final void Function(String? fingerprint)? onTransfer;
  final Cloud api;
  final String? project;
  final String workspace;
  @override
  State<KeyManager> createState() => _KeyManagerState();
}

class _KeyManagerState extends State<KeyManager> {
  late final account = widget.api.user;
  late final ring = KeyRing(account);
  List<DeviceKey> keys = [];
  bool busy = false, localKnown = false;
  KeyPane standalone = KeyPane.local;
  KeyPane get pane => widget.pane ?? standalone;
  bool get desktop =>
      Platform.isMacOS || Platform.isLinux || Platform.isWindows;
  List<Json>? remote;
  String? status;
  final registered = <String>{};
  @override
  void initState() {
    super.initState();
    run(
      pane == KeyPane.send || pane == KeyPane.receive ? () async {} : readCloud,
    );
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = null;
    });
    try {
      await task();
      localKnown = false;
      keys = await ring.list();
      localKnown = true;
    } catch (e) {
      status = e is Problem ? e.text : 'Could not access the SSH key. Check secure storage access and key format.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<String?> chooseFile() async {
    if (Platform.isMacOS) return keyOperation('chooseKey');
    final file = await openFile(confirmButtonText: 'Select SSH key');
    if (file == null) return null;
    if (await file.length() > 16384) {
      throw Problem('Choose a private key of at most 16 KiB.');
    }
    return file.readAsString();
  }

  Future<void> add(Future<String?> source, {bool send = false}) async {
    final pem = (await source)?.trim();
    if (pem == null || !mounted) return;
    final key = await DeviceKey.inspect(pem);
    if (!mounted) return;
    if (send) return sendKey(context, pem, key);
    if (keys.any((k) => k.public == key.public)) {
      throw Problem('This key is already saved.');
    }
    if (await reviewKey(
      context,
      'Save on this device?',
      'For $account on this device. Compare imported fingerprints with the source. Registration is a separate step.\n\n${key.fingerprint}',
      'Save key',
    )) {
      await ring.put(key, pem);
      status = 'Key saved on this device. Check registration under SSH keys.';
    }
  }

  Future<void> register(DeviceKey key) async {
    if (!await reviewKey(
          context,
          'Register public key?',
          'Account: $account\nActive workspace: ${widget.workspace}\n\n${key.fingerprint}\n\nThis authorizes the key across your UCloud account. Providers may update running jobs. Only the public key is sent.',
          'Register',
        ) ||
        !mounted) {
      return;
    }
    try {
      await key.register(widget.api, account, widget.project);
      await readCloud();
      registered.add(_keyIdentity(key.public));
      status =
          'Registered. Some providers install new keys only when a job starts.';
    } catch (_) {
      status = 'Registration could not be confirmed. Check SSH keys in UCloud before retrying.';
    }
  }

  Future<void> remove(DeviceKey key) async {
    if (await reviewKey(
      context,
      'Delete local key?',
      '${key.fingerprint}\n\nThis may be the only copy. Access through this key will be lost on this device. Remove the public key separately in UCloud to revoke access.',
      'Delete local key',
    )) {
      await ring.put(key, null);
    }
  }

  Widget fingerprintRow(String value) => Row(
    children: [
      Expanded(child: SelectableText(value)),
      IconButton(
        tooltip: 'Copy fingerprint',
        icon: const Icon(Icons.copy, size: 18),
        onPressed: () => Clipboard.setData(ClipboardData(text: value)),
      ),
    ],
  );

  Widget copyPublic(String value) => OutlinedButton.icon(
    onPressed: () async {
      await Clipboard.setData(ClipboardData(text: value));
      if (mounted) setState(() => status = 'Public key copied.');
    },
    icon: const Icon(Icons.copy, size: 16),
    label: const Text('Copy public key'),
  );

  Widget localKey(DeviceKey key) {
    final known = registered.contains(_keyIdentity(key.public));
    return SettingsSection(
      key.label,
      [
        Text(
          known
              ? 'Registered on UCloud'
              : remote == null
              ? 'Registration unknown'
              : 'Not registered on UCloud',
        ),
        fingerprintRow(key.fingerprint),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            if (!known)
              OutlinedButton(
                onPressed: busy ? null : () => run(() => register(key)),
                child: const Text('Register on UCloud'),
              ),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => widget.onTransfer != null
                        ? widget.onTransfer!(key.fingerprint)
                        : sendSaved(key),
              child: const Text('Send key'),
            ),
            copyPublic(key.public),
          ],
        ),
      ],
      action: PopupMenuButton<String>(
        enabled: !busy,
        tooltip: 'Key options',
        onSelected: (_) => run(() => remove(key)),
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'delete', child: Text('Delete local key')),
        ],
      ),
    );
  }

  void sendSaved(DeviceKey key) => run(() => add(ring.read(key), send: true));
  void receive() => run(() => add(receiveKey(context)));

  List<Widget> transfer() {
    if (pane == KeyPane.receive) {
      return [
        SettingsSection('Receive SSH key', [
          const Text(
            'Pair with the sending device by QR or text. Check the fingerprint before saving.',
          ),
          FilledButton.icon(
            icon: const Icon(Icons.qr_code_scanner),
            onPressed: busy ? null : receive,
            label: const Text('Start pairing'),
          ),
        ]),
      ];
    }
    final selected = widget.selectedFingerprint;
    return [
      if (!busy &&
          selected != null &&
          !keys.any((k) => k.fingerprint == selected))
        const SettingNotice(
          'The selected key is no longer available.',
          warning: true,
        ),
      if (!busy && keys.isEmpty && localKnown)
        const SettingNotice('No SSH keys saved on this device.'),
      for (final key in keys)
        if (selected == null || key.fingerprint == selected)
          SettingsSection(key.label, [
            fingerprintRow(key.fingerprint),
            FilledButton(
              onPressed: busy ? null : () => sendSaved(key),
              child: const Text('Pair and send key'),
            ),
          ]),
      if (desktop && selected == null)
        OutlinedButton(
          onPressed: busy
              ? null
              : () => run(() => add(chooseFile(), send: true)),
          child: const Text('Send key file'),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: widget.pane != null ? null : AppBar(title: const Text('SSH keys')),
    body: SafeArea(
      child: Column(
        children: [
          if (widget.pane == null)
            Subtabs(
              keyLocations,
              standalone.index,
              busy
                  ? null
                  : (i) => setState(() => standalone = KeyPane.values[i]),
              short: shortLocations,
            ),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 650),
                child: ListView(
                  key: ValueKey(pane),
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                  children: [
                    if (busy) const Text('Working…'),
                    if (status != null) SettingNotice(status!),
                    if (pane == KeyPane.cloud) ...[
                      SettingDetail('Public keys', account),
                      ...cloudKeys(),
                    ] else if (pane == KeyPane.local) ...[
                      SettingDetail(
                        'Private keys on this device',
                        '${keys.length}',
                      ),
                      for (final key in keys) localKey(key),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.qr_code_scanner),
                        onPressed: busy
                            ? null
                            : () => widget.onTransfer != null
                                  ? widget.onTransfer!(null)
                                  : receive(),
                        label: const Text('Receive SSH key'),
                      ),
                      const SizedBox(height: 12),
                      SettingsSection('Add a key', [
                        const Text(
                          'Generate a device key or import an unencrypted OpenSSH RSA-4096, OpenSSH Ed25519 or ECDSA PEM private key.',
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          icon: const Icon(Icons.key),
                          onPressed: busy
                              ? null
                              : () => run(
                                  () => add(
                                    appleTransport
                                        ? keyOperation('generateKey')
                                        : generatePortableKey(),
                                  ),
                                ),
                          label: const Text('Generate device key'),
                        ),
                        if (desktop) ...[
                          OutlinedButton(
                            onPressed: busy
                                ? null
                                : () => run(() => add(chooseFile())),
                            child: const Text('Import key file'),
                          ),
                        ],
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => run(
                                  () => add(
                                    Clipboard.getData(Clipboard.kTextPlain)
                                        .then((v) => v?.text),
                                  ),
                                ),
                          child: const Text('Paste private key'),
                        ),
                        const Text(
                          'If you paste a key, clear the clipboard after import.',
                        ),
                      ]),

                      if (widget.pane == null && desktop)
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => run(() => add(chooseFile(), send: true)),
                          child: const Text('Send key file'),
                        ),
                    ] else
                      ...transfer(),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
