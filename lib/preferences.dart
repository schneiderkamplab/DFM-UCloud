part of 'main.dart';

enum _Hub {
  access('Access', Icons.key_outlined, [
    'SSH keys',
    'API tokens',
    'Connect devices',
    'Agent access',
  ]),
  settings('Settings', Icons.settings_outlined, [
    'Account',
    'Appearance',
    'Notifications',
    'Assistant',
    'About',
  ]);

  const _Hub(this.title, this.icon, this.tabs);
  final String title;
  final IconData icon;
  final List<String> tabs;
}

extension _Preferences on _HomeState {
  String get signInMethod => api.demo
      ? 'Demo'
      : api is PlatformCloud
      ? 'Workspace tokens'
      : 'Browser sign-in';
  void openHub(_Hub target, [int? page]) {
    if (busy || starting || panelBusy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    updateHome(() {
      if (target != hub || (page != null && page != accessTab)) resetTransfer();
      hub = target;
      if (page != null) {
        if (target == _Hub.access) {
          accessTab = page;
        } else {
          settingsTab = page;
        }
      }
    });
  }

  void closeHub() {
    if (!panelBusy && !starting) {
      updateHome(() {
        resetTransfer();
        hub = null;
      });
    }
  }

  List<Widget> hubItems(VoidCallback close) => [
    for (final item in _Hub.values)
      ListTile(
        dense: true,
        horizontalTitleGap: 8,
        minLeadingWidth: 20,
        leading: Icon(item.icon, size: 19),
        title: Text(item.title),
        selected: item == hub,
        selectedTileColor: selectionTint,
        selectedColor: blue,
        onTap: () {
          close();
          openHub(item);
        },
      ),
    ListTile(
      dense: true,
      horizontalTitleGap: 8,
      minLeadingWidth: 20,
      leading: const Icon(Icons.help_outline, size: 19),
      title: const Text('Help & guides'),
      onTap: () {
        close();
        help();
      },
    ),
    const Divider(height: 1),
    ListTile(
      leading: const Icon(Icons.account_circle_outlined),
      horizontalTitleGap: 8,
      minLeadingWidth: 20,
      title: Text(api.user, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        signInMethod,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () {
        close();
        openHub(_Hub.settings, 0);
      },
    ),
  ];

  Widget hubPage(bool wide) {
    final current = hub!;
    final access = current == _Hub.access;
    final page = access ? accessTab : settingsTab;
    return Column(
      children: [
        Material(
          color: surfaceCard,
          child: Padding(
            padding: EdgeInsets.only(left: wide ? 18 : 4, right: 6, top: 4),
            child: Row(
              children: [
                if (!wide)
                  Builder(
                    builder: (c) => IconButton(
                      tooltip: 'Navigation',
                      icon: const Icon(Icons.menu),
                      onPressed: () => Scaffold.of(c).openDrawer(),
                    ),
                  ),
                Expanded(
                  child: Text(
                    current.title,
                    style: strong.copyWith(fontSize: wide ? 22 : 18),
                  ),
                ),
                guideButton(),
                IconButton(
                  tooltip: 'Return to workspace',
                  onPressed: panelBusy ? null : closeHub,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: _SectionBar(
                current.tabs,
                page,
                (i) => openHub(current, i),
                level: detail,
                hideAgent: access && agent == null && !detail.full,
              ),
            ),
            hubMenu(),
          ],
        ),
        if (access)
          accessSegments()
        else if (settingsTab == 2)
          if (hubDetail.basic && notificationsPage != 1)
            Subtabs(
              const ['Inbox', 'Preferences'],
              notificationsPage == 0 ? 0 : 1,
              (i) => updateHome(() => notificationsPage = i == 0 ? 0 : 2),
            )
          else
            Subtabs(
              const ['Inbox', 'Rules', 'Preferences'],
              notificationsPage,
              (i) => updateHome(() => notificationsPage = i),
            ),
        if (access && accessTab == 1 && accessPages[1] == 0 && !api.demo)
          ListTile(
            leading: const Icon(Icons.workspaces_outline),
            title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: const Icon(Icons.unfold_more),
            onTap: () => switchWorkspace(() {}, keepHub: true),
          ),
        if (widget.automaticGuides &&
            !api.demo &&
            MediaQuery.sizeOf(context).height > 590)
          if (access && accessTab == 3 && agent == null)
            tip(Guide.agent)
          else if (!access &&
              settingsTab == 2 &&
              alerts.ready &&
              notificationsPage == 1 &&
              alerts.rules.all.isEmpty)
            tip(Guide.alerts)
          else if (!access &&
              settingsTab == 2 &&
              notificationsPage == 2 &&
              !alerts.enabled &&
              !alerts.busy)
            tip(Guide.notifications),
        Expanded(
          child: KeyedSubtree(
            key: ValueKey((current, page, access ? project : null)),
            child: access ? accessContent() : settingsContent(),
          ),
        ),
      ],
    );
  }

  Widget settingsContent() => switch (settingsTab) {
    0 => accountPanel(),
    1 => _AppearancePanel(this),
    2 =>
      api.demo
          ? _settingList([
              const SettingNotice(
                'Sign in to configure notifications for your workspaces.',
              ),
            ])
          : alerts.settings(
              accountSpaces,
              notificationsPage,
              open: routeNotification,
            ),
    3 => _AssistantPreferences(this),
    _ => const _AboutPanel(),
  };

  Widget accountPanel() => _settingList([
    SettingsSection('Signed in as', [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(
          child: Text(
            api.user.isEmpty ? '?' : api.user.characters.first.toUpperCase(),
          ),
        ),
        title: Text(api.user, style: strong),
        subtitle: Text(signInMethod),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: () async {
            if (busy || starting) return;
            if (!api.demo &&
                !await confirm(
                  context,
                  'Sign out?',
                  'This clears the current sign-in on this device. SSH keys and saved drafts stay here. Running jobs continue.',
                )) {
              return;
            }
            if (!mounted || busy || starting) return;
            sharing.revoke();
            widget.logout();
          },
          icon: const Icon(Icons.logout),
          label: const Text('Sign out'),
        ),
      ),
    ]),
    const StartupSetting(),
    ListTile(
      leading: const Icon(Icons.restart_alt),
      title: const Text('Reset guides'),
      subtitle: const Text('Restore setup suggestions and tour progress'),
      onTap: resetGuides,
    ),
    SettingsSection('Current workspace', [
      SettingDetail('Workspace', title),
      if (project != null && status['myRole'] != null)
        SettingDetail('Role', _roleName(status['myRole'])),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.swap_horiz),
          label: const Text('Switch workspace'),
          onPressed: () => switchWorkspace(() {}, keepHub: true),
        ),
      ),
    ]),
    if (!api.demo)
      SettingsSection('Sign-in', [
        if (widget.useTokens != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.key),
            title: const Text('Sign-in tokens'),
            subtitle: api is PlatformCloud
                ? Text('$workspaceCount connected workspace(s)')
                : const Text('Manage tokens saved on this device'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => localTokens(),
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.devices),
          title: const Text('Connect another device'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openHub(_Hub.access, 2),
        ),
      ]),
    SettingsSection('Activity and connections', [
      for (final name in accountPages.where(
        (name) => _visibleAt(name, hubDetail),
      ))
        ListTile(
          title: Text(name),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => accountPage(name),
        ),
    ]),
  ]);
}

Widget _settingList(List<Widget> children) => Align(
  alignment: Alignment.topCenter,
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 720),
    child: ListView(padding: const EdgeInsets.all(16), children: children),
  ),
);

class _ScanControls extends StatelessWidget {
  const _ScanControls(this.settings);
  final ScanSettings settings;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settings,
    builder: (context, _) => SettingsSection('Storage scans', [
      for (final setting in ScanSetting.values)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: DropdownButtonFormField<int>(
            key: ValueKey((setting, settings[setting], settings.saving)),
            initialValue: settings[setting],
            isExpanded: true,
            decoration: InputDecoration(labelText: setting.label),
            items: [
              for (final value in setting.options)
                DropdownMenuItem(
                  value: value,
                  child: Text(
                    setting == ScanSetting.preferDevice
                        ? (value == 0
                              ? 'Running job when available'
                              : 'This device')
                        : value == setting.standard
                        ? '$value (default)'
                        : '$value',
                  ),
                ),
            ],
            onChanged: settings.saving
                ? null
                : (value) async {
                    if (value == null || value == settings[setting]) return;
                    final saved = await settings.save(setting, value);
                    if (!saved && context.mounted) {
                      notice(context, 'Could not save scan settings.');
                    }
                  },
          ),
        ),
      Text(
        'Applies when the next scan starts, including queued scans. More parallel reads help with many folders. Larger pages help with many files. Reduce these values if requests time out. Job-side threads run inside a selected job and share its CPU and storage bandwidth.',
        style: small,
      ),
    ]),
  );
}

class _AppearancePanel extends StatelessWidget {
  final _HomeState home;
  const _AppearancePanel(this.home);
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _displaySettings,
    builder: (context, _) {
      final current = _appearance.value;
      return _settingList([
        SettingsSection('Interface detail', [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(home.detail.icon),
            title: Text(home.detail.label),
            subtitle: Text(home.detail.description),
            trailing: const Icon(Icons.unfold_more),
            onTap: home.chooseDetail,
          ),
        ]),
        home.refreshSettings(),
        _ScanControls(home.rescans.settings),
        SettingsSection('Theme', [
          LayoutBuilder(
            builder: (context, c) {
              final width = c.maxWidth < 410
                  ? c.maxWidth
                  : (c.maxWidth - 24) / 3;
              return Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  for (final mode in _choices.keys)
                    SizedBox(
                      width: width,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.all(10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          side: BorderSide(
                            color: current == mode
                                ? blue
                                : Theme.of(context).dividerColor,
                            width: current == mode ? 2 : 1,
                          ),
                        ),
                        onPressed: () => _changeAppearance(context, mode),
                        child: Column(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Row(
                                children: [
                                  for (final dark in [
                                    mode == ThemeMode.dark,
                                    mode != ThemeMode.light,
                                  ])
                                    Expanded(
                                      child: Container(
                                        height: 54,
                                        color: dark
                                            ? const Color(0xff202936)
                                            : const Color(0xffedf2fa),
                                        padding: const EdgeInsets.all(9),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Container(
                                              width: 25,
                                              height: 6,
                                              color: dark
                                                  ? Colors.lightBlueAccent
                                                  : Colors.blue,
                                            ),
                                            for (int i = 0; i < 2; i++)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  top: 6,
                                                ),
                                                child: Container(
                                                  height: 5,
                                                  color: dark
                                                      ? Colors.white38
                                                      : Colors.black26,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 4,
                              children: [
                                Icon(
                                  current == mode
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_off,
                                  size: 16,
                                ),
                                Text(_choices[mode]!.$1),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          if (current == ThemeMode.system)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('Follows the system appearance.'),
            ),
        ]),
        SettingsSection('Accent color', [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in _accents.entries)
                ChoiceChip(
                  label: Text(e.key),
                  avatar: CircleAvatar(
                    backgroundColor: darkAppearance ? e.value.$2 : e.value.$1,
                  ),
                  selected: _accent.value == e.key,
                  onSelected: (_) =>
                      _displayChoice(context, 'accent', _accent, e.key),
                ),
            ],
          ),
        ]),
        SettingsSection('Decimal separator', [
          Wrap(
            spacing: 8,
            children: [
              for (final v in ['.', ','])
                ChoiceChip(
                  label: Text('1 234${v}56'),
                  selected: _decimal.value == v,
                  onSelected: (_) =>
                      _displayChoice(context, 'decimal', _decimal, v),
                ),
            ],
          ),
          Text(
            'Balances, resource prices and file sizes on this device. Exported values stay unchanged.',
            style: small,
          ),
        ]),
        SettingsSection('Shortcuts', [
          for (final option in [
            ('pinDrives', 'Pin Drives on narrow screens', home.pinDrives),
            (
              'pinManagement',
              'Show job management on Overview',
              home.pinManagement,
            ),
          ])
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(option.$2),
              value: option.$3,
              onChanged: (value) async {
                final key = '${home.detailKey}.${option.$1}';
                home.updateHome(() {
                  if (option.$1 == 'pinDrives') {
                    home.pinDrives = value;
                  } else {
                    home.pinManagement = value;
                  }
                });
                try {
                  if (!await (await SharedPreferences.getInstance()).setBool(
                    key,
                    value,
                  )) {
                    throw StateError('Not saved');
                  }
                } catch (_) {
                  if (context.mounted) {
                    notice(context, 'Shortcut changed for this session only.');
                  }
                }
              },
            ),
        ]),
      ]);
    },
  );
}

class _AboutPanel extends StatefulWidget {
  const _AboutPanel();
  @override
  State<_AboutPanel> createState() => _AboutPanelState();
}

class _AboutPanelState extends State<_AboutPanel> {
  late final package = PackageInfo.fromPlatform();
  @override
  Widget build(BuildContext context) => _settingList([
    SettingsSection('DFM UCloud', [
      FutureBuilder(
        future: package,
        builder: (_, s) => SettingDetail(
          'Version',
          s.hasData
              ? '${s.data!.version} (build ${s.data!.buildNumber})'
              : s.hasError
              ? 'Unavailable'
              : '…',
        ),
      ),
      for (final (label, suffix) in [
        ('Releases and updates', '/releases/latest'),
        ('GitHub', ''),
      ])
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          trailing: const Icon(Icons.open_in_new),
          onTap: () async {
            try {
              if (await launchUrl(
                Uri.parse(
                  'https://github.com/schneiderkamplab/DFM-UCloud$suffix',
                ),
                mode: LaunchMode.externalApplication,
              )) {
                return;
              }
            } catch (_) {}
            if (context.mounted) notice(context, 'Could not open GitHub.');
          },
        ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Licenses'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () =>
            showLicensePage(context: context, applicationName: 'DFM UCloud'),
      ),
    ]),
  ]);
}
