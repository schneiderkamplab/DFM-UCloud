import 'package:flutter/material.dart';

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud.dart';
import 'sections.dart';
import 'ssh/key_manager.dart';
import 'token_qr.dart';

enum TokenLifetime {
  week('7 days', 7),
  thirtyDays('30 days', 30),
  ninetyDays('90 days', 90),
  sixMonths('6 months', 6),
  year('12 months', 12),
  specific('Specific date', 0);

  const TokenLifetime(this.label, this.count);
  final String label;
  final int count;

  DateTime expiration(DateTime today, {DateTime? specificDate}) {
    switch (this) {
      case specific:
        return DateUtils.dateOnly(specificDate!);
      case sixMonths:
      case year:
        final month = DateUtils.addMonthsToMonthDate(today, count);
        final last = DateUtils.getDaysInMonth(month.year, month.month);
        return DateTime(month.year, month.month, today.day.clamp(1, last));
      default:
        return DateUtils.addDaysToDate(today, count);
    }
  }
}

class ConnectDevice extends StatefulWidget {
  final Cloud api;
  final String? initial;
  final VoidCallback? manageTokens;
  final String? workspace;
  const ConnectDevice({
    this.manageTokens,
    this.workspace,
    super.key,
    required this.api,
    required this.initial,
  });
  @override
  State<ConnectDevice> createState() => _ConnectDeviceState();
}

class _ConnectDeviceState extends State<ConnectDevice> {
  late final account = widget.api.user;
  final spaces = <String?, String>{};
  final selected = <String?>{};
  final created = <WorkspaceToken>[];
  late final lifetimeKey =
      'device.lifetime.${sha256.convert(utf8.encode(account))}';
  TokenLifetime lifetime = TokenLifetime.thirtyDays;
  DateTime? specificDate;

  String expiryText(DateTime date) =>
      'Expires at the start of ${MaterialLocalizations.of(context).formatFullDate(date)} (local time).';

  Future<void> pickDate() async {
    final tomorrow = DateUtils.addDaysToDate(DateTime.now(), 1);
    final date = await showDatePicker(
      context: context,
      firstDate: tomorrow,
      lastDate: DateTime(9999, 12, 31),
      initialDate: specificDate?.isBefore(tomorrow) == false
          ? specificDate
          : tomorrow,
      helpText: 'Select expiration date',
    );
    if (!mounted || date == null) return;
    setState(() {
      specificDate = date;
      lifetime = TokenLifetime.specific;
    });
  }

  bool loading = true, busy = false, stop = false;
  String? label, error;
  String search = '';

  @override
  void initState() {
    super.initState();
    if (widget.api.canProvision) {
      load();
    } else {
      loading = false;
    }
  }

  Future<void> load() async {
    final api = widget.api;
    final owner = account;
    try {
      try {
        final saved = (await SharedPreferences.getInstance()).getString(
          lifetimeKey,
        );
        lifetime =
            TokenLifetime.values
                .where((v) => v != TokenLifetime.specific && v.name == saved)
                .firstOrNull ??
            TokenLifetime.thirtyDays;
      } catch (_) {}
      if (!mounted) return;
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

  Future<void> review(DateTime expires) async {
    if (!expires.isAfter(DateTime.now())) {
      await pickDate();
      return;
    }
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
            SettingDetail('Account', account),
            SettingDetail('Reusable API tokens', ids.length.toString()),
            Text(expiryText(expires)),
            const SettingNotice(
              'Each token carries your account permissions, including writes. Your browser session and SSH keys stay here.',
              warning: true,
            ),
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
    if (!expires.isAfter(now)) {
      await pickDate();
      return;
    }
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
    if (created.isNotEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (lifetime == TokenLifetime.specific) {
          await prefs.remove(lifetimeKey);
        } else {
          await prefs.setString(lifetimeKey, lifetime.name);
        }
      } catch (_) {}
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final expires = lifetime.expiration(
      DateTime.now(),
      specificDate: specificDate,
    );
    final all = selected.length == spaces.length;
    final tooMany = selected.length > WorkspaceTransfer.limit;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Connect another device'),
          automaticallyImplyLeading: !busy,
        ),
        bottomNavigationBar:
            loading ||
                error != null ||
                label != null ||
                !widget.api.canProvision
            ? null
            : SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${selected.length} of ${spaces.length} selected'),
                      Text(
                        expiryText(expires),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (tooMany)
                        const Text(
                          'One QR code holds up to ${WorkspaceTransfer.limit} workspaces. Choose a smaller batch.',
                        ),
                      FilledButton.icon(
                        icon: const Icon(Icons.qr_code_2),
                        label: const Text('Review transfer'),
                        onPressed: selected.isEmpty || tooMany
                            ? null
                            : () => review(expires),
                      ),
                    ],
                  ),
                ),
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
                  if (label == null) ...[
                    SettingsSection('SSH key', [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: const Text('Send or receive a key'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => KeyManager(
                              widget.api,
                              widget.initial,
                              widget.workspace ??
                                  spaces[widget.initial] ??
                                  widget.initial ??
                                  'My workspace',
                            ),
                          ),
                        ),
                      ),
                    ]),
                    if (!widget.api.canProvision)
                      SettingsSection('Workspace access', [
                        const Text(
                          'Open Manage on a verified workspace to show its QR code.',
                        ),
                        if (widget.manageTokens != null)
                          FilledButton(
                            onPressed: () {
                              Navigator.pop(context);
                              widget.manageTokens!();
                            },
                            child: const Text('Manage API tokens'),
                          ),
                      ])
                    else
                      Text(
                        'Workspace access',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                  ],
                  if (loading) const LinearProgressIndicator(),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  if (widget.api.canProvision &&
                      !loading &&
                      error == null &&
                      label == null) ...[
                    const Text('One QR code · One new API token per workspace'),
                    const SizedBox(height: 16),
                    InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Token lifetime',
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<TokenLifetime>(
                          value: lifetime,
                          isExpanded: true,
                          isDense: true,
                          items: [
                            for (final option in TokenLifetime.values)
                              DropdownMenuItem(
                                value: option,
                                child: Text(option.label),
                              ),
                          ],
                          onChanged: (v) {
                            if (v == TokenLifetime.specific) {
                              pickDate();
                            } else if (v != null) {
                              setState(() => lifetime = v);
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),

                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Select all workspaces'),
                      value: all,
                      onChanged: (v) => setState(() {
                        selected.clear();
                        if (v == true) selected.addAll(spaces.keys);
                      }),
                    ),
                    const Divider(),
                    if (spaces.length > 5)
                      TextField(
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          hintText: 'Find a workspace',
                        ),
                        onChanged: (v) =>
                            setState(() => search = v.trim().toLowerCase()),
                      ),
                    if (!spaces.values.any(
                      (name) => name.toLowerCase().contains(search),
                    ))
                      const Text('No matching workspaces'),
                    for (final e in spaces.entries.where(
                      (e) => e.value.toLowerCase().contains(search),
                    ))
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
                        'On your other device choose Scan a transfer code. Only confirmed workspaces are included.',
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
                    if (!busy)
                      for (final id in selected.skip(created.length))
                        ListTile(
                          leading: const Icon(Icons.info_outline),
                          title: Text(spaces[id]!),
                          subtitle: Text(
                            error != null &&
                                    id == selected.elementAt(created.length)
                                ? 'Unconfirmed · Check UCloud'
                                : 'Not attempted',
                          ),
                        ),
                    for (final t in created)
                      ListTile(
                        leading: const Icon(Icons.check),
                        title: Text(t.title),
                        subtitle: const Text('Confirmed'),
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
