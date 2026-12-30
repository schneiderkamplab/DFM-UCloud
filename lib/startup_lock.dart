import 'package:flutter/material.dart';

import 'cloud.dart';
import 'device_auth.dart';
import 'sections.dart';
import 'ssh/identities.dart' show sshStore;

const _slot = 'security.requireDeviceAtStartup';

Future<bool> _required() async => await sshStore.read(key: _slot) != 'off';

/// Entry (including account restoration and MCP) is only mounted after unlock.
class StartupGate extends StatefulWidget {
  const StartupGate({
    super.key,
    required this.child,
    this.authenticate = authenticateStartup,
  });
  final Widget child;
  final DeviceAuthentication authenticate;
  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  bool unlocked = false, checking = false;
  String? message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unlock();
    });
  }

  Future<void> unlock() async {
    if (checking || unlocked) return;
    setState(() {
      checking = true;
      message = null;
    });
    try {
      final required = await _required();
      if (!mounted) return;
      unlocked =
          !required ||
          await widget.authenticate('Unlock UCloud on this device');
      if (!unlocked) message = 'Verification canceled or unsuccessful.';
    } catch (e) {
      message = e is Problem ? e.text : 'Could not read the startup setting. Unlock device storage and retry.';
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (unlocked) return widget.child;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.lock_outline,
                    size: 44,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'UCloud is locked',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    message ??
                        'Verify your identity on this device to continue.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  if (checking)
                    const CircularProgressIndicator()
                  else
                    FilledButton(
                      onPressed: unlock,
                      child: const Text('Unlock UCloud'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class StartupSetting extends StatefulWidget {
  const StartupSetting({super.key, this.authenticate = authenticateStartup});
  final DeviceAuthentication authenticate;
  @override
  State<StartupSetting> createState() => _StartupSettingState();
}

class _StartupSettingState extends State<StartupSetting> {
  bool enabled = true, busy = true;
  String? error;
  @override
  void initState() {
    super.initState();
    update();
  }

  Future<void> update([bool? next]) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (next != null) {
        final approved = await widget.authenticate(
          'Change UCloud startup authentication',
        );
        if (!approved || !mounted) return;
        await sshStore.write(key: _slot, value: next ? 'on' : 'off');
      }
      enabled = await _required();
      if (next != null && enabled != next) throw const FormatException();
    } catch (e) {
      error = e is Problem
          ? e.text
          : 'Could not verify the startup setting. Check device storage.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SettingsSection('Device security', [
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Require authentication at startup'),
      subtitle: const Text(
        'Applies to all accounts on this device. Sending or exporting a private key always requires verification.',
      ),
      value: enabled,
      onChanged: busy ? null : update,
    ),
    if (error != null) SettingNotice(error!, warning: true),
  ]);
}
