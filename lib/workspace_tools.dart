part of 'main.dart';

class _Tokens extends StatefulWidget {
  const _Tokens(this.home);
  final _HomeState home;
  @override
  State<_Tokens> createState() => _TokensState();
}

class _TokensState extends State<_Tokens> {
  _HomeState get home => widget.home;
  late final scope = home.project;
  late final account = home.api.user;
  late final workspace = home.title;
  int index = 0, revision = 0;
  bool pending = false;
  String label = '';
  TokenLifetime lifetime = TokenLifetime.thirtyDays;
  Future<void> create() async {
    final expiry = lifetime.expiration(DateTime.now());
    WorkspaceToken? result;
    setState(() => pending = true);
    final accepted = await home.reviewed(
      'Create token',
      '$label\n$account · $workspace\nFull workspace API access until ${_dateLabel(expiry.millisecondsSinceEpoch)}.',
      () async {
        result = await home.api.createDeviceToken(
          account: account,
          project: scope,
          title: workspace,
          expires: expiry,
          label: label,
        );
      },
    );
    if (!mounted) return;
    setState(() => pending = false);
    if (accepted && result != null) {
      await showTokenQr(context, result!);
      if (mounted) {
        setState(() {
          index = 0;
          revision++;
          label = '';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          if (index == 1)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.arrow_back),
                label: const Text('Issued tokens'),
                onPressed: pending ? null : () => setState(() => index = 0),
              ),
            ),
          Expanded(
            child: index == 0
                ? _Directory(
                    'tokens',
                    () async =>
                        (await home.api.list(
                              'tokens/browse',
                              project: scope,
                              query: const {'filterHidden': 'true'},
                            ))
                            .where(
                              (v) =>
                                  v['owner']?['project'] == scope &&
                                  v['owner']?['createdBy'] == account,
                            )
                            .toList(),
                    _specName,
                    (item, reload) {
                      final spec = item['specification'],
                          id = item['id'],
                          name = _specName(item);
                      final expiry = spec?['expiresAt'];
                      return _entry(
                        Icons.key,
                        name,
                        _describe([
                          spec?['provider'] ?? 'UCloud',
                          expiry is int &&
                                  expiry < DateTime.now().millisecondsSinceEpoch
                              ? 'Expired'
                              : 'Expires',
                          _dateLabel(expiry),
                        ]),
                        open: () => _details(context, name, {
                          'Workspace': workspace,
                          'ID': id,
                          'Description': spec?['description'],
                          'Expires': _dateLabel(expiry),
                          'Permissions':
                              (spec?['requestedPermissions'] as List?)
                                  ?.map(
                                    (e) => e is Map ? e['name'] ?? e['id'] : e,
                                  )
                                  .join(', '),
                        }),
                        trailing: IconButton(
                          tooltip: 'Revoke token',
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: id is! String
                              ? null
                              : () async {
                                  if (await home.reviewed(
                                    'Revoke token',
                                    '$name · #$id\nDevices using this token will lose access.',
                                    () async {
                                      await home.api.request(
                                        'tokens/revoke',
                                        project: scope,
                                        body: {'id': id},
                                      );
                                    },
                                  )) {
                                    reload();
                                  }
                                },
                        ),
                      );
                    },
                    key: ValueKey(revision),
                    actions: (reload) => Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: reload,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Refresh'),
                        ),
                        if (home.api.canProvision)
                          FilledButton.icon(
                            icon: const Icon(Icons.add),
                            label: const Text('Create token'),
                            onPressed: () => setState(() => index = 1),
                          )
                        else
                          const Text(
                            'Browser sign-in required to create tokens.',
                          ),
                      ],
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (!home.api.canProvision)
                        const SettingNotice(
                          'Sign in with a browser to create a workspace token.',
                        )
                      else
                        SettingsSection('Workspace access', [
                          TextFormField(
                            initialValue: label,
                            decoration: const InputDecoration(
                              labelText: 'Token name',
                            ),
                            onChanged: (v) => setState(() => label = v.trim()),
                            enabled: !pending,
                          ),
                          DropdownButtonFormField<TokenLifetime>(
                            initialValue: lifetime,
                            decoration: const InputDecoration(
                              labelText: 'Lifetime',
                            ),
                            items: [
                              for (final v in TokenLifetime.values.where(
                                (v) => v != TokenLifetime.specific,
                              ))
                                DropdownMenuItem(
                                  value: v,
                                  child: Text(v.label),
                                ),
                            ],
                            onChanged: pending
                                ? null
                                : (v) => setState(() => lifetime = v!),
                          ),
                          const Text(
                            'The transfer code is available only once. Anyone with the code can use this workspace.',
                          ),
                          FilledButton(
                            onPressed: pending || label.isEmpty ? null : create,
                            child: const Text('Review token'),
                          ),
                        ]),
                    ],
                  ),
          ),
        ],
      ),
    ),
  );
}

extension _AgentPanel on _HomeState {
  Widget agentPanel() {
    final desktop = const {
      TargetPlatform.macOS,
      TargetPlatform.linux,
      TargetPlatform.windows,
    }.contains(defaultTargetPlatform);
    final server = agent, grant = saved;
    if (server == null && !paused) {
      return SharingOptions(
        title,
        desktop && canSave,
        choices: accountSpaces,
        current: project ?? personalId,
        internal: !desktop,
        canManageAlerts: !api.demo,
        page: accessPages[3],
        onEnable: (choice) async {
          if (starting || busy || panelBusy) return;
          if (!desktop) {
            openChat(initialAccess: choice);
            return;
          }
          await startSharing(
            choice.details,
            choice.launches,
            choice.lifetime,
            choice.workspaces,
            stops: choice.stops,
            runtime: choice.runtime,
            grants: choice.grants,
            waived: choice.waived,
          );
          if (mounted && agent != null) updateHome(() => accessPages[3] = 0);
        },
      );
    }
    return SharingStatus(
      key: ObjectKey(server ?? grant),
      page: accessPages[3],
      server: server,
      grant: grant,
      persistent: canSave,
      reason: restoreFailed
          ? 'Keychain could not be read. You can remove the saved access.'
          : !dashboardReady
          ? 'Workspace checks are incomplete.'
          : grant != null &&
                !grant.selection.keys.any(accountSpaces.containsKey)
          ? 'None of the saved workspaces are available.'
          : 'The saved local port could not be reopened.',
      onAction: (action) async {
        if (agent != server || saved != grant || starting || busy) return;
        if (action == SharingAction.stop) {
          await stopSharing();
        } else {
          await load();
        }
      },
    );
  }
}
