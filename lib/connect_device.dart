import 'package:flutter/material.dart';

import 'cloud.dart';
import 'token_qr.dart';

class ConnectDevice extends StatefulWidget {
  final Cloud api;
  final String? initial;
  const ConnectDevice({super.key, required this.api, required this.initial});
  @override
  State<ConnectDevice> createState() => _ConnectDeviceState();
}

class _ConnectDeviceState extends State<ConnectDevice> {
  late final account = widget.api.user;
  final spaces = <String?, String>{};
  final selected = <String?>{};
  final created = <WorkspaceToken>[];
  static const lengths = {1: '1 hour', 24: '24 hours', 168: '7 days'};
  int hours = 24;
  bool loading = true, busy = false, stop = false;
  String? label, error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final api = widget.api;
    final owner = account;
    try {
      final projects = await api.workspaceProjects();
      if (!mounted) return;
      if (!api.canProvision || api.user != owner) throw ExpiredSession();
      if (api.personalAvailable) spaces[null] = 'My workspace';
      for (final p in projects) {
        final id = p['id'], title = p['specification']['title'];
        if (id is! String ||
            id.trim().isEmpty ||
            title is! String ||
            title.trim().isEmpty) {
          throw const FormatException();
        }
        spaces[id] = title;
      }
      if (spaces.containsKey(widget.initial)) selected.add(widget.initial);
    } catch (_) {
      spaces.clear();
      error = 'Could not load workspaces. Go back and try again.';
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> review() async {
    if (busy ||
        label != null ||
        selected.isEmpty ||
        selected.length > WorkspaceTransfer.limit) {
      return;
    }
    final ids = selected.toList();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('Create device tokens?'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Create one reusable UCloud API token for each selection as $account. Each lasts ${lengths[hours]} and carries your account permissions, including writes.',
            ),
            const SizedBox(height: 12),
            for (final id in ids)
              Text('• ${spaces[id]}${id == null ? '' : ' ($id)'}'),
            const SizedBox(height: 12),
            const Text(
              'Anyone who sees the QR can use these tokens. Keep it private. Closing this page discards the QR. Revoke tokens separately in UCloud.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(
              'Create ${ids.length} ${ids.length == 1 ? 'token' : 'tokens'}',
            ),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || busy || label != null) return;
    final now = DateTime.now().toUtc();
    final expires = now.add(Duration(hours: hours));
    setState(() {
      busy = true;
      label = 'DFM UCloud ${now.toIso8601String().split('.').first}Z';
    });
    for (final id in ids) {
      if (!mounted || stop) break;
      try {
        final token = await widget.api.createDeviceToken(
          account: account,
          project: id,
          title: spaces[id]!,
          expires: expires,
          label: label!,
        );
        if (!mounted) return;
        setState(() => created.add(token));
      } catch (_) {
        error =
            'Stopped at ${spaces[id]}. A token may have been created there. Check API tokens in UCloud before retrying. No further requests were sent.';
        break;
      }
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final all = selected.length == spaces.length;
    final tooMany = selected.length > WorkspaceTransfer.limit;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Connect another device'),
          automaticallyImplyLeading: !busy,
        ),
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
                  if (loading) const LinearProgressIndicator(),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  if (!loading && error == null && label == null) ...[
                    const Text(
                      'Choose workspaces to connect with one QR code. UCloud will create a separate token for each workspace. Your browser session stays on this device.',
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<int>(
                      initialValue: hours,
                      decoration: const InputDecoration(
                        labelText: 'Token lifetime',
                      ),
                      items: [
                        for (final e in lengths.entries)
                          DropdownMenuItem(value: e.key, child: Text(e.value)),
                      ],
                      onChanged: (v) => setState(() => hours = v!),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Select all workspaces'),
                      subtitle: Text(
                        '${selected.length} of ${spaces.length} selected',
                      ),
                      value: all,
                      onChanged: (v) => setState(() {
                        selected.clear();
                        if (v == true) selected.addAll(spaces.keys);
                      }),
                    ),
                    if (tooMany)
                      const Text(
                        'One QR code holds up to ${WorkspaceTransfer.limit} workspaces. Choose a smaller batch.',
                      ),
                    FilledButton.icon(
                      icon: const Icon(Icons.qr_code_2),
                      label: const Text('Review transfer'),
                      onPressed: selected.isEmpty || tooMany ? null : review,
                    ),
                    const Divider(),
                    for (final e in spaces.entries)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(e.value),
                        value: selected.contains(e.key),
                        onChanged: (v) => setState(() {
                          if (v == true) {
                            selected.add(e.key);
                          } else {
                            selected.remove(e.key);
                          }
                        }),
                      ),
                  ],
                  if (label != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      '${created.length} of ${selected.length} tokens confirmed',
                    ),
                    if (busy) ...[
                      LinearProgressIndicator(
                        value: created.length / selected.length,
                      ),
                      TextButton(
                        onPressed: stop
                            ? null
                            : () => setState(() => stop = true),
                        child: const Text('Stop after current request'),
                      ),
                    ] else if (created.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'On your other device choose Connect with API tokens → Scan token QR code. Only confirmed workspaces are included.',
                      ),
                      FilledButton.icon(
                        onPressed: () =>
                            showTransferQr(context, WorkspaceTransfer(created)),
                        icon: const Icon(Icons.qr_code),
                        label: const Text('Show transfer QR'),
                      ),
                      Text(
                        'Expires ${created.first.expires.toLocal().toString().split('.').first} (local time)',
                      ),
                    ],
                    Text(
                      'To revoke, look for “$label” under API tokens in UCloud.',
                    ),
                    for (final t in created)
                      ListTile(
                        leading: const Icon(Icons.check),
                        title: Text(t.title),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
