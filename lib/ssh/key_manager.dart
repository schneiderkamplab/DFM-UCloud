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

class KeyManager extends StatefulWidget {
  const KeyManager(this.api, this.project, this.workspace, {super.key});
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
  bool busy = false;
  String? status;
  final registered = <String>{};
  @override
  void initState() {
    super.initState();
    run(() async {});
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = null;
    });
    try {
      await task();
      keys = await ring.list();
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
      status = 'Key saved. Use Register public key if UCloud does not already have it.';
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
      registered.add(key.public);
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('SSH keys')),
    body: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 580),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(account, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              Text(
                'On this device · ${keys.length}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Text(
                'Saved keys',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const Text('Saved keys stay in secure storage after sign-out.'),
              const SizedBox(height: 12),
              if (busy) const Text('Working…'),
              if (status != null)
                Text(status!, style: Theme.of(context).textTheme.titleSmall),
              for (final key in keys)
                SettingsSection(
                  key.label,
                  [
                    SettingDetail(
                      'UCloud registration',
                      registered.contains(key.public)
                          ? 'Confirmed'
                          : 'Not checked',
                    ),
                    SelectableText(key.fingerprint),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: busy
                              ? null
                              : () =>
                                    run(() => add(ring.read(key), send: true)),
                          child: const Text('Send SSH key'),
                        ),
                        TextButton(
                          onPressed: busy || registered.contains(key.public)
                              ? null
                              : () => run(() => register(key)),
                          child: Text(
                            registered.contains(key.public)
                                ? 'Registered'
                                : 'Register public key',
                          ),
                        ),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => run(() async {
                                  await Clipboard.setData(
                                    ClipboardData(text: key.public),
                                  );
                                  status = 'Public key copied.';
                                }),
                          child: const Text('Copy public key'),
                        ),
                      ],
                    ),
                  ],
                  action: PopupMenuButton<String>(
                    enabled: !busy,
                    tooltip: 'Key options',
                    onSelected: (_) => run(() => remove(key)),
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text('Delete local key'),
                      ),
                    ],
                  ),
                ),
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
                if (Platform.isMacOS ||
                    Platform.isLinux ||
                    Platform.isWindows) ...[
                  OutlinedButton(
                    onPressed: busy ? null : () => run(() => add(chooseFile())),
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
              SettingsSection('Transfer between devices', [
                if (Platform.isMacOS ||
                    Platform.isLinux ||
                    Platform.isWindows) ...[
                  OutlinedButton(
                    onPressed: busy
                        ? null
                        : () => run(() => add(chooseFile(), send: true)),
                    child: const Text('Send key file'),
                  ),
                ],
                OutlinedButton.icon(
                  icon: const Icon(Icons.qr_code_scanner),
                  onPressed: busy
                      ? null
                      : () => run(() => add(receiveKey(context))),
                  label: const Text('Receive SSH key'),
                ),
                const Text('Pair with the sending device by QR or text.'),
              ]),
            ],
          ),
        ),
      ),
    ),
  );
}
