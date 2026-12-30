part of 'key_manager.dart';

String _keyIdentity(String key) =>
    key.trim().split(RegExp(r'\s+')).take(2).join(' ');

Future<List<Json>> registeredKeys(Cloud api, String? project) async {
  final account = api.user;
  final entries = await api.list('ssh/browse', project: project);
  return entries
      .where(
        (e) =>
            e['owner'] == account &&
            e['id'] is String &&
            e['specification']?['key'] is String,
      )
      .toList();
}

enum KeyReadiness {
  ready('Matching SSH key registered'),
  local('No private key on this device'),
  remote('No public key registered on UCloud'),
  both('Set up your first SSH key'),
  mismatch('No matching SSH key'),
  unknown('Could not check SSH keys');

  const KeyReadiness(this.label);
  final String label;
  static KeyReadiness compare(
    Iterable<String> device,
    Iterable<String> registered,
  ) {
    if (device.isEmpty) return registered.isEmpty ? both : local;
    if (registered.isEmpty) return remote;
    final ids = registered.map(_keyIdentity).toSet();
    return device.any((v) => ids.contains(_keyIdentity(v))) ? ready : mismatch;
  }
}

extension _CloudKeys on _KeyManagerState {
  Future<void> readCloud() async {
    try {
      final items = await registeredKeys(widget.api, widget.project);
      if (!mounted || account != widget.api.user) return;
      remote = items;
      registered
        ..clear()
        ..addAll(remote!.map((e) => _keyIdentity(e['specification']['key'])));
    } catch (_) {
      remote = null;
      registered.clear();
    }
  }

  Future<void> revokeKey(Json item) async {
    final spec = item['specification'];
    if (!await reviewKey(
          context,
          'Revoke public key?',
          '$account · ${spec['title']}\n${item['fingerprint']}\nThis removes the registration across UCloud. Keys on your devices are unchanged.',
          'Revoke',
        ) ||
        !mounted ||
        widget.api.user != account) {
      return;
    }
    await widget.api.removeResource('ssh', widget.project, item['id']);
    await readCloud();
    status = 'Public key removed from UCloud.';
  }

  Future<void> addPublic() async {
    var name = '', value = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) {
          final valid = RegExp(
            r'^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(256|384|521)) [A-Za-z0-9+/]+=*( [^\r\n]*)?$',
          ).hasMatch(value);
          return AlertDialog(
            title: const Text('Register public key'),
            scrollable: true,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Applies across UCloud for $account. Only paste an OpenSSH public key.',
                ),
                TextField(
                  decoration: const InputDecoration(labelText: 'Key name'),
                  onChanged: (v) => update(() => name = v.trim()),
                ),
                TextField(
                  autocorrect: false,
                  enableSuggestions: false,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: 'Public key',
                    errorText: value.isNotEmpty && !valid
                        ? 'Expected one OpenSSH public key'
                        : null,
                  ),
                  onChanged: (v) => update(() => value = v.trim()),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: valid && name.isNotEmpty
                    ? () => Navigator.pop(c, true)
                    : null,
                child: const Text('Register'),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true ||
        !mounted ||
        account != widget.api.user ||
        widget.api.demo ||
        widget.api.closed) {
      return;
    }
    final created = await widget.api.bulk('ssh', widget.project, {
      'title': name,
      'key': _keyIdentity(value),
    });
    if (created['id'] is! String) {
      throw Problem('Check registered keys before retrying.');
    }
    await readCloud();
    status = 'Public key registered.';
  }

  List<Widget> cloudKeys() => [
    Wrap(
      spacing: 8,
      children: [
        FilledButton.icon(
          onPressed: busy ? null : () => run(addPublic),
          icon: const Icon(Icons.add),
          label: const Text('Register public key'),
        ),
        OutlinedButton(
          onPressed: busy ? null : () => run(readCloud),
          child: const Text('Refresh'),
        ),
      ],
    ),
    const SizedBox(height: 12),
    if (remote == null && !busy)
      const SettingNotice(
        'Could not read registered keys. Check account access and refresh.',
      ),
    if (remote?.isEmpty == true) const Text('No registered public keys.'),
    for (final item in remote ?? <Json>[])
      SettingsSection(item['specification']['title'] ?? item['id'], [
        if (item['fingerprint'] is String)
          fingerprintRow(item['fingerprint'])
        else
          const Text('Fingerprint unavailable'),
        Text(
          !localKnown
              ? 'Device key status unknown'
              : keys.any(
                  (k) =>
                      _keyIdentity(k.public) ==
                      _keyIdentity(item['specification']['key']),
                )
              ? 'Private key available on this device'
              : 'No matching private key on this device',
        ),
        Wrap(
          spacing: 8,
          children: [
            copyPublic(item['specification']['key']),
            OutlinedButton(
              onPressed: busy ? null : () => run(() => revokeKey(item)),
              child: const Text('Revoke'),
            ),
          ],
        ),
      ]),
  ];
}
