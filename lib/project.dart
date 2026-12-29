part of 'main.dart';

extension _ProjectTools on _HomeState {
  Future<void> afterDeparture(String scope) async {
    final account = api;
    generation++;
    revoke();
    if (account is PlatformCloud) {
      account.remove(scope);
      if (account.connected.isEmpty) {
        widget.logout();
        return;
      }
    }
    final next = account.initialProject;
    final label = next == null
        ? 'My workspace'
        : account.tokenProjects!.first['specification']['title'] as String;
    board.spaces.remove(scope);
    board.expanded.removeWhere((key) => key.$1 == scope);
    if (board.selection?.id == scope) board.scope = null;
    board.checked = null;
    if (fileClipboard.project == scope) fileClipboard.paths.clear();
    projects = projects.where((p) => p['id'] != scope).toList();
    goSpace(next, label, 0);
    _views.remove(scope);
    if (account is PlatformCloud && account.remembered) {
      try {
        await account.saveTokens();
      } catch (_) {
        if (mounted) {
          notice(
            context,
            'Project left. Could not update saved access. Review your saved tokens.',
          );
        }
      }
    }
  }

  Widget projectContent(String name) {
    final scope = project!;
    Future<Json> projectDetails() async {
      final data = await api.request(
        'projects/v2/retrieve',
        project: scope,
        query: {
          'id': scope,
          'includeMembers': 'true',
          'includeGroups': 'true',
          'includeSettings': 'true',
        },
      );
      if (data['id'] != null && data['id'] != scope) {
        throw Problem('Unexpected project response.');
      }
      return data;
    }

    Future<void> change(
      String action,
      String detail,
      String path,
      Json item,
      VoidCallback reload,
    ) async {
      if (!canManageMembers || scope != project) return;
      if (await reviewed(action, detail, () async {
        final current = await projectDetails();
        if (!['ADMIN', 'PI'].contains(current['status']?['myRole']) ||
            scope != project) {
          throw Problem('Project access changed.');
        }
        await api.bulk('projects/v2/$path', scope, item);
      })) {
        reload();
      }
    }

    if (name == 'Subprojects') {
      return _Directory(
        'subprojects',
        () async => projects
            .where((p) => p['specification']?['parent'] == scope)
            .toList(),
        _specName,
        (v, _) => _entry(
          Icons.account_tree_outlined,
          _specName(v),
          v['id'],
          open: () => goSpace(v['id'], _specName(v), 0),
        ),
        empty: 'No accessible subprojects for $title.',
      );
    }
    if (name == 'Invitations') {
      return !canManageMembers
          ? const Center(
              child: Text('Project administrators manage invitations.'),
            )
          : _Directory(
              'invitations',
              () async => (await api.list(
                'projects/v2/browseInvites',
                project: scope,
                query: const {'filterType': 'OUTGOING'},
              )).where((v) => v['invitedTo'] == scope).toList(),
              (v) => v['recipient'] ?? '',
              (v, reload) => _entry(
                Icons.mail_outline,
                v['recipient'],
                _describe([v['invitedBy'], _dateLabel(v['createdAt'])]),
                trailing: IconButton(
                  tooltip: 'Withdraw invitation',
                  icon: const Icon(Icons.person_remove_outlined),
                  onPressed: () => change(
                    'Withdraw invitation',
                    v['recipient'],
                    'deleteInvite',
                    {'project': scope, 'username': v['recipient']},
                    reload,
                  ),
                ),
              ),
              actions: (_) => _action(
                'Invitation links',
                Icons.link,
                () => manageLinks(scope, projectDetails),
              ),
            );
    }
    if (name == 'Groups') {
      return _Directory(
        'groups',
        () async =>
            rows((await projectDetails())['status']?['groups'])
                .where((v) => v['specification']?['project'] == scope)
                .toList(),
        _specName,
        (g, reload) {
          final group = _specName(g), id = g['id'];
          final members = List<String>.from(g['status']?['members'] ?? []);
          Future<void> edit(String op) async {
            if (op == 'Rename') {
              final next = await _input(
                context,
                'Rename group',
                'Group name',
                initial: group,
              );
              if (next != null && next != group && mounted) {
                await change(op, '$group → $next', 'renameGroup', {
                  'group': id,
                  'newTitle': next,
                }, reload);
              }
            } else if (op == 'Delete group') {
              await change(
                op,
                '$group · ${members.length} members. Group-based permissions may be lost.',
                'deleteGroup',
                {'id': id},
                reload,
              );
            } else {
              final add = op == 'Add member';
              final names = add
                  ? rows(status['members'])
                        .map((m) => m['username'] as String)
                        .where((v) => !members.contains(v))
                        .toList()
                  : members;
              if (names.isEmpty) {
                notice(context, 'No eligible members.');
                return;
              }
              final who = await showDialog<String>(
                context: context,
                builder: (c) => SimpleDialog(
                  title: Text('$op · $group'),
                  children: [
                    for (final v in names)
                      SimpleDialogOption(
                        onPressed: () => Navigator.pop(c, v),
                        child: Text(v),
                      ),
                  ],
                ),
              );
              if (who != null && mounted) {
                await change(
                  op,
                  '$who · $group',
                  add ? 'groupMembers' : 'deleteGroupMember',
                  {'group': id, 'username': who},
                  reload,
                );
              }
            }
          }

          return _entry(
            Icons.groups_outlined,
            group,
            '${members.length} members',
            open: () => _details(context, group, {
              'Members': members.isEmpty ? 'No members' : members.join('\n'),
            }),
            trailing: canManageMembers
                ? _actions([
                    'Add member',
                    if (members.isNotEmpty) 'Remove member',
                    'Rename',
                    'Delete group',
                  ], edit)
                : null,
          );
        },
        actions: !canManageMembers
            ? null
            : (reload) =>
                  _action('New group', Icons.group_add_outlined, () async {
                    final group = await _input(
                      context,
                      'New group',
                      'Group name',
                    );
                    if (group != null && mounted) {
                      await change('Create group', group, 'groups', {
                        'project': scope,
                        'title': group,
                      }, reload);
                    }
                  }),
      );
    }
    return _Directory(
      'project settings',
      () async => [await projectDetails()],
      _specName,
      (p, reload) {
        final state = p['status'],
            limit = state?['settings']?['initScriptImageCacheLimitBytes'];
        return SettingsSection(title, [
          SettingDetail('Your role', _roleName(state?['myRole'])),
          SettingDetail(
            'State',
            state?['archived'] == true ? 'Archived' : 'Active',
          ),
          SettingDetail('Project ID', scope),
          if (state?['myRole'] == 'PI')
            const Text('Transfer project leadership before leaving.')
          else if (['ADMIN', 'USER'].contains(state?['myRole']) &&
              api.user.isNotEmpty)
            OutlinedButton.icon(
              icon: const Icon(Icons.logout),
              label: const Text('Leave project'),
              onPressed: () async {
                if (project != scope) return;
                final member = api.user;
                final done = await reviewed(
                  'Leave project',
                  '$member will lose access to this project’s files and compute resources. Files stay in the project and administrators can recover them. ${api is PlatformCloud ? "The project token will be removed from this device. Leaving your last connected workspace signs you out." : "You’ll return to My workspace."}',
                  () async {
                    final live = await projectDetails();
                    if (!mounted ||
                        api.closed ||
                        project != scope ||
                        api.user != member ||
                        live['id'] != scope ||
                        live['status']?['myRole'] != state['myRole'] ||
                        live['specification']?['title'] !=
                            p['specification']?['title']) {
                      throw Problem(
                        'Membership or project changed. Refresh first.',
                      );
                    }
                    await api.bulk('projects/v2/deleteMember', scope, {
                      'username': member,
                    });
                  },
                  showSuccess: false,
                );
                if (mounted && done) await afterDeparture(scope);
              },
            ),
          if (p['specification']?['parent'] != null)
            SettingDetail('Parent', p['specification']['parent']),
          if (limit is int)
            SettingDetail('Start script image cache', '$limit bytes'),
          if (canManageMembers && limit is int)
            OutlinedButton(
              onPressed: () async {
                final next = await _input(
                  context,
                  'Image cache limit',
                  'Bytes',
                  initial: '$limit',
                );
                if (next == null || !mounted) return;
                final value = int.tryParse(next);
                if (value == null || value < 0) {
                  notice(context, 'Enter a non-negative whole number.');
                  return;
                }
                if (await reviewed(
                  'Update image cache limit',
                  '$limit → $value bytes',
                  () async {
                    await api.request(
                      'projects/v2/updateSettings',
                      project: scope,
                      body: {'initScriptImageCacheLimitBytes': value},
                    );
                  },
                )) {
                  reload();
                }
              },
              child: const Text('Edit cache limit'),
            ),
        ]);
      },
    );
  }
}
