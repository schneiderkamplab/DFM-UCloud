part of 'main.dart';

enum _Transfer { workspaces, scan, manual, key }

extension _AccessPages on _HomeState {
  void resetTransfer() {
    selectedFingerprint = null;
    transfer = null;
  }

  void localTokens() {
    if (panelBusy || busy || starting) return;
    accessPages[1] = 1;
    openHub(_Hub.access, 1);
  }

  void transferKey(String? fingerprint) {
    if (panelBusy || busy || starting) return;
    openHub(_Hub.access, 2);
    accessPages[2] = fingerprint == null ? 1 : 0;
    selectedFingerprint = fingerprint;
    transfer = _Transfer.key;
  }

  Widget accessSegments() {
    final (labels, short) = switch (accessTab) {
      0 => (keyLocations, shortLocations),
      1 => (const ['Issued by UCloud', 'On this device'], shortLocations),
      2 => (
        const ['Send from this device', 'Receive on this device'],
        const ['Send', 'Receive'],
      ),
      _ => (const ['Connection', 'Permissions', 'Activity'], null),
    };
    return Subtabs(labels, accessPages[accessTab], (i) {
      if (panelBusy || busy || starting || accessPages[accessTab] == i) return;
      FocusManager.instance.primaryFocus?.unfocus();
      updateHome(() {
        resetTransfer();
        accessPages[accessTab] = i;
      });
    }, short: short);
  }

  Widget accessContent() {
    if (accessTab == 3) return agentPanel();
    if (api.demo) {
      return _settingList([
        const SettingNotice(
          'Sign in to manage keys, tokens and devices. The demo has no account credentials.',
        ),
      ]);
    }
    switch (accessTab) {
      case 0:
        final pane = accessPages[0] == 0 ? KeyPane.cloud : KeyPane.local;
        return KeyManager(
          api,
          project,
          title,
          key: ValueKey(pane),
          pane: pane,
          showExport: hubDetail.full,
          onTransfer: transferKey,
          missingKeyHelp: widget.automaticGuides ? tip(Guide.ssh) : null,
        );
      case 1:
        return accessPages[1] == 0 ? _Tokens(this) : deviceTokens();
      default:
        return devices();
    }
  }

  Widget deviceTokens({_Transfer? source}) {
    if (widget.useTokens == null) {
      return const Center(child: Text('Token management unavailable.'));
    }
    final platform = api;
    return TokenLogin(
      current: platform is PlatformCloud ? platform : null,
      switching: true,
      add: source != null,
      scan: source == _Transfer.scan,
      onUse: widget.useTokens,
      onCommit: (v) => panelBusy = v,
      onClose: () => updateHome(() {
        if (source == null) {
          accessPages[1] = 0;
        } else {
          resetTransfer();
        }
      }),
    );
  }

  Widget devices() {
    final send = accessPages[2] == 0;
    final step = transfer;
    void choose(_Transfer choice) => updateHome(() => transfer = choice);
    if (step != null) {
      return Column(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.arrow_back),
              onPressed: () {
                if (!panelBusy) updateHome(resetTransfer);
              },
              label: Text(send ? 'Send options' : 'Receive options'),
            ),
          ),
          Expanded(
            child: switch (step) {
              _Transfer.key => KeyManager(
                api,
                project,
                title,
                pane: send ? KeyPane.send : KeyPane.receive,
                selectedFingerprint: selectedFingerprint,
              ),
              _Transfer.scan || _Transfer.manual => deviceTokens(source: step),
              _Transfer.workspaces =>
                api.canProvision
                    ? ConnectDevice(
                        api: api,
                        initial: project,
                        embedded: true,
                        onBusy: (v) => panelBusy = v,
                      )
                    : existingTransfers(),
            },
          ),
        ],
      );
    }
    return _settingList([
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Text(
          send
              ? 'What would you like to send?'
              : 'What would you like to receive?',
          style: strong.copyWith(fontSize: 17),
        ),
      ),
      if (send) ...[
        if (api.canProvision || api is PlatformCloud)
          transferOption(
            Icons.workspaces_outline,
            'Workspace access',
            api.canProvision
                ? 'Choose from $workspaceCount workspaces and create one transfer QR code.'
                : 'Show a QR code for an existing verified token.',
            () => choose(_Transfer.workspaces),
          ),
        transferOption(
          Icons.key_outlined,
          'SSH key',
          'Choose a private key to transfer using encrypted pairing.',
          () => choose(_Transfer.key),
        ),
      ] else ...[
        SettingsSection('Workspace access', [
          const Text('Add workspace tokens from another device.'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_canScan)
                FilledButton.icon(
                  onPressed: () => choose(_Transfer.scan),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Scan QR code'),
                ),
              OutlinedButton(
                onPressed: () => choose(_Transfer.manual),
                child: const Text('Enter manually'),
              ),
            ],
          ),
        ]),
        transferOption(
          Icons.key_outlined,
          'SSH key',
          'Pair with the sending device to receive a private key.',
          () => choose(_Transfer.key),
        ),
      ],
    ]);
  }

  Widget transferOption(
    IconData icon,
    String name,
    String description,
    VoidCallback onTap,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: panel(
      ListTile(
        leading: Icon(icon),
        title: Text(name, style: strong),
        subtitle: Text(description),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    ),
  );

  Widget existingTransfers() {
    final platform = api;
    final entries = platform is PlatformCloud
        ? platform.connected
              .where((t) => t.expires.isAfter(DateTime.now()))
              .toList()
        : <WorkspaceToken>[];
    return _settingList([
      SettingsSection('Workspace access', [
        if (entries.isEmpty)
          const Text('No verified workspace tokens available.'),
        for (final t in entries)
          ListTile(
            title: Text(t.title),
            subtitle: Text(
              'Expires ${MaterialLocalizations.of(context).formatShortDate(t.expires.toLocal())}',
            ),
            trailing: const Icon(Icons.qr_code),
            onTap: () {
              if (!t.expires.isAfter(DateTime.now())) {
                notice(context, 'This token has expired.');
                return;
              }
              showTokenQr(context, t);
            },
          ),
        OutlinedButton(
          onPressed: localTokens,
          child: const Text('Manage sign-in tokens'),
        ),
      ]),
    ]);
  }
}
