part of 'main.dart';

extension _Invitations on _HomeState {
  Future<void> acceptLink(VoidCallback refresh) async {
    final account = api;
    final text = await _input(
      context,
      'Open invitation',
      'Project or folder invitation URL',
      action: 'Preview',
    );
    if (text == null || !mounted || account != api || !api.personalAvailable) {
      return;
    }
    try {
      final link = invitation(text, api.origin);
      if (link == null) {
        throw Problem(
          'Paste the complete UCloud project or folder invitation.',
        );
      }
      final args = {'token': link.code};
      final info = await api.request(
        link.project ? 'projects/v2/retrieveLink' : 'shares/links/retrieve',
        query: args,
      );
      if (!mounted || api != account || api.closed) return;
      if (info['isMember'] == true ||
          info['sharedBy'] == api.user ||
          info['sharePath'] != null) {
        throw Problem('You already have access.');
      }
      if (info['expires'] is int &&
          info['expires'] <= DateTime.now().millisecondsSinceEpoch) {
        throw Problem('This invitation has expired.');
      }
      final label = link.project
          ? (info['project']?['specification']?['title'])
          : info['path'];
      if (label is! String || label.isEmpty) {
        throw Problem('Invitation details unavailable.');
      }
      if (await reviewed(
            link.project ? 'Join project' : 'Accept folder',
            _describe([
              label,
              info['roleAssignment'],
              info['sharedBy'],
              if (info['expires'] != null) _dateLabel(info['expires']),
            ]),
            () async {
              await api.request(
                link.project
                    ? 'projects/v2/acceptInviteLink'
                    : 'shares/links/accept',
                body: args,
              );
            },
            scopeLabel: '${api.user} · Personal workspace',
          ) &&
          mounted) {
        refresh();
        load();
      }
    } catch (e) {
      if (mounted) {
        notice(
          context,
          e is Problem
              ? message(e)
              : 'Unable to open the invitation. Check its address and expiry.',
        );
      }
    }
  }

  void manageLinks(String scope, Future<Json> Function() details) {
    final account = api;
    bool valid() =>
        mounted &&
        api == account &&
        !account.closed &&
        project == scope &&
        canManageMembers;
    Future<List<Json>> groups() async {
      final data = await details();
      if (!valid() ||
          data['id'] != scope ||
          !['ADMIN', 'PI'].contains(data['status']?['myRole'])) {
        throw Problem('Project access changed.');
      }
      return rows(data['status']['groups'])
          .where((v) => v['specification']?['project'] == scope)
          .toList();
    }

    Future<void> change(
      String action,
      String detail,
      String operation,
      Json body,
      VoidCallback reload,
    ) async {
      if (!valid()) return;
      if (await reviewed(action, detail, () async {
            final available = await groups();
            if (body['groups'] is List &&
                (body['groups'] as List).any(
                  (id) => !available.any((g) => g['id'] == id),
                )) {
              throw Problem('Group membership changed. Reload first.');
            }
            await api.request(
              'projects/v2/$operation',
              project: scope,
              body: body,
            );
          }) &&
          valid()) {
        reload();
      }
    }

    Future<void> edit(Json item, VoidCallback reload) async {
      try {
        final list = await groups();
        if (!mounted || !valid()) return;
        final selected = Set<String>.from(item['groupAssignment'] ?? []);
        var admin = item['roleAssignment'] == 'ADMIN';
        int days = 0;
        final save = await showDialog<bool>(
          context: context,
          builder: (c) => StatefulBuilder(
            builder: (c, update) => AlertDialog(
              scrollable: true,
              title: const Text('Invitation access'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SwitchListTile(
                    title: const Text('Project administrator'),
                    value: admin,
                    onChanged: (v) => update(() => admin = v),
                  ),
                  DropdownButton<int>(
                    value: days,
                    isExpanded: true,
                    items: [
                      for (final n in [0, 1, 7, 14])
                        DropdownMenuItem(
                          value: n,
                          child: Text(
                            n == 0
                                ? 'Keep expiry'
                                : n == 1
                                ? '1 day'
                                : '$n days',
                          ),
                        ),
                    ],
                    onChanged: (v) => update(() => days = v ?? 0),
                  ),
                  if (list.isNotEmpty) Text('Groups', style: strong),
                  for (final g in list)
                    CheckboxListTile(
                      title: Text(_specName(g)),
                      value: selected.contains(g['id']),
                      onChanged: (v) => update(() {
                        if (v == true) {
                          selected.add(g['id']);
                        } else {
                          selected.remove(g['id']);
                        }
                      }),
                    ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Review'),
                ),
              ],
            ),
          ),
        );
        if (save != true || !valid()) return;
        final expiry = days == 0
            ? item['expires']
            : DateTime.now().add(Duration(days: days)).millisecondsSinceEpoch;
        final role = admin ? 'ADMIN' : 'USER';
        await change(
          'Update invitation',
          'Anyone with this link can join as ${_roleName(role)} until ${_dateLabel(expiry)}.\nGroups: ${list.where((v) => selected.contains(v["id"])).map(_specName).join(", ")}',
          'updateInviteLink',
          {
            'token': item['token'],
            'role': role,
            'groups': selected.toList(),
            'expires': expiry,
          },
          reload,
        );
      } catch (e) {
        if (mounted) notice(context, message(e));
      }
    }

    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (c) => Scaffold(
          appBar: AppBar(title: const Text('Project invitation links')),
          body: SafeArea(
            child: _Directory(
              'links',
              () => api.list('projects/v2/browseLink', project: scope),
              (v) => _roleName(v['roleAssignment']),
              (item, reload) {
                final live =
                    item['expires'] is int &&
                    item['expires'] > DateTime.now().millisecondsSinceEpoch;
                final token = item['token'];
                if (token is! String || token.isEmpty) {
                  return const Text('Unavailable link');
                }
                return _entry(
                  Icons.link,
                  _roleName(item['roleAssignment']),
                  _describe([
                    live ? 'Expires' : 'Expired',
                    _dateLabel(item['expires']),
                    '${item["groupAssignment"]?.length ?? 0} groups',
                  ]),
                  trailing: _actions(
                    [
                      if (live) ...['Copy invitation', 'Edit access'],
                      'Revoke',
                    ],
                    (action) async {
                      if (!valid()) return;
                      if (action == 'Revoke') {
                        await change(
                          'Revoke invitation',
                          'Anyone who already joined will remain a member.',
                          'deleteInviteLink',
                          {'token': token},
                          reload,
                        );
                      } else if (action == 'Edit access') {
                        await edit(item, reload);
                      } else if (item['expires'] >
                          DateTime.now().millisecondsSinceEpoch) {
                        await Clipboard.setData(
                          ClipboardData(
                            text:
                                '${api.origin}/app/projects/invite/${Uri.encodeComponent(token)}',
                          ),
                        );
                        if (c.mounted) notice(c, 'Invitation copied');
                      }
                    },
                  ),
                );
              },
              actions: (reload) => _action(
                'Create invitation',
                Icons.add_link,
                () => change(
                  'Create invitation',
                  'Anyone with the link can join this project until it expires.',
                  'link',
                  {},
                  reload,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
