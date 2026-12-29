part of 'main.dart';

extension _ProjectTools on _HomeState {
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
