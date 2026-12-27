part of 'main.dart';

enum _MemberFilter {
  all('All', null),
  admins('Admins', 'ADMIN'),
  members('Members', 'USER');

  final String label;
  final String? role;
  const _MemberFilter(this.label, this.role);
  bool matches(Json person) => role == null || person['role'] == role;
}

String _roleName(Object? role) => switch (role) {
  'PI' => 'Principal investigator',
  'ADMIN' => 'Admin',
  'USER' => 'Member',
  _ => 'Role unavailable',
};

enum _MemberChange {
  invite('invites', 'Send invitation'),
  promote('changeRole', 'Confirm role change', 'ADMIN'),
  demote('changeRole', 'Confirm role change', 'USER'),
  remove('deleteMember', 'Confirm removal');

  final String path, confirm;
  final String? role;
  const _MemberChange(this.path, this.confirm, [this.role]);
}

extension _Members on _HomeState {
  bool get canManageMembers =>
      project != null && ['PI', 'ADMIN'].contains(status['myRole']);
  bool _editable(String name, String role) =>
      canManageMembers && name != api.user && ['ADMIN', 'USER'].contains(role);

  List<Widget> membersPage(String q) {
    if (failed('Members')) {
      return [
        OutlinedButton(
          onPressed: loading ? null : refreshWorkspace,
          child: const Text('Retry members'),
        ),
      ];
    }
    if (status['members'] == null) {
      return [Text(loading ? 'Loading members…' : 'Member list unavailable')];
    }
    final people = rows(status['members'])
        .where(
          (p) => "${p['username']} ${p['role']} ${_roleName(p['role'])}"
              .toLowerCase()
              .contains(q),
        )
        .toList();
    int order(Json p) => switch (p['role']) {
      'PI' => 0,
      'ADMIN' => 1,
      _ => 2,
    };
    final shown = people.where(memberFilter.matches).toList()
      ..sort((a, b) {
        final diff = order(a).compareTo(order(b));
        return diff != 0
            ? diff
            : a['username'].toString().toLowerCase().compareTo(
                b['username'].toString().toLowerCase(),
              );
      });
    return [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xffe6eefb),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: strong.copyWith(fontSize: 16)),
            const SizedBox(height: 4),
            Text("Your role · ${_roleName(status['myRole'])}", style: small),
            Text(
              canManageMembers
                  ? 'You can invite people and manage access.'
                  : 'You can view the member list.',
              style: small,
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      const ExpansionTile(
        title: Text('Project roles'),
        children: [
          Text(
            'The principal investigator leads the project. Administrators can manage members and apply for resources. Members use shared resources.',
          ),
        ],
      ),
      if (status['invitesUnavailable'] == true)
        const Text('Pending invitations unavailable', style: small),
      if (status['pendingInvitations'] is List &&
          (status['pendingInvitations'] as List).isNotEmpty)
        ExpansionTile(
          title: const Text('Pending invitations'),
          children: [
            for (final v in status['pendingInvitations'])
              ListTile(
                title: Text(
                  v is Map
                      ? v['recipient'] ?? 'Invitation pending'
                      : v.toString(),
                ),
              ),
          ],
        ),
      searchBox(localSearch, localFocus, 'Find username or role'),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final filter in _MemberFilter.values)
            _filterChip(
              filter.label,
              people.where(filter.matches).length,
              memberFilter == filter,
              () => updateHome(() => memberFilter = filter),
            ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          children: [
            Text('People · ${shown.length}', style: strong),
            Text(workspaceStamp, style: small),
          ],
        ),
      ),
      if (shown.isEmpty)
        Text(
          q.isEmpty && memberFilter == _MemberFilter.all
              ? 'No members to display'
              : 'No matching members',
        ),
      if (shown.isEmpty && (q.isNotEmpty || memberFilter != _MemberFilter.all))
        TextButton(
          onPressed: () => updateHome(() {
            localSearch.clear();
            memberFilter = _MemberFilter.all;
          }),
          child: const Text('Clear all filters'),
        ),
      for (final person in shown)
        _memberCard(person['username'], person['role'] ?? ''),
    ];
  }

  Widget _memberCard(String name, String role) {
    final self = name == api.user;
    final initials = name
        .split(RegExp(r'[.\s_-]+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s.characters.first)
        .join()
        .toUpperCase();
    final identity = Wrap(
      spacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(name, style: strong),
        if (self)
          Text(
            'You',
            style: small.copyWith(color: sea, fontWeight: FontWeight.bold),
          ),
      ],
    );
    final badge = Text(
      _roleName(role),
      style: small.copyWith(
        fontWeight: FontWeight.w600,
        color: switch (role) {
          'PI' => sea,
          'ADMIN' => blue,
          _ => muted,
        },
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: panel(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: const Color(0xffeef3fb),
                child: Text(initials, style: small),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: LayoutBuilder(
                  builder: (_, c) => c.maxWidth >= 460
                      ? Row(
                          children: [
                            Expanded(child: identity),
                            Expanded(child: badge),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [identity, badge],
                        ),
                ),
              ),
              if (_editable(name, role)) ...[
                const SizedBox(width: 6),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: busy || loading ? null : () => _manage(name, role),
                  child: const Text('Manage ›'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> invite() async {
    final scope = project;
    if (scope == null || !canManageMembers || busy) return;
    var name = '';
    final result = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (_, change) {
          final duplicate =
              name.isNotEmpty &&
              (name == api.user ||
                  rows(status['members']).any((p) => p['username'] == name));
          return AlertDialog(
            scrollable: true,
            title: const Text('Invite member'),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: strong),
                const SizedBox(height: 12),
                TextField(
                  autofocus: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'UCloud username',
                    errorText: duplicate ? 'Already a member' : null,
                  ),
                  onChanged: (v) => change(() => name = v.trim()),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: name.isEmpty || duplicate
                    ? null
                    : () => Navigator.pop(c, name),
                child: const Text('Review invitation'),
              ),
            ],
          );
        },
      ),
    );
    if (mounted && result != null) {
      await _reviewMember(scope, result, null, _MemberChange.invite);
    }
  }

  Future<void> _manage(String name, String role) async {
    final scope = project;
    if (scope == null || !_editable(name, role) || busy) return;
    final action = role == 'USER'
        ? _MemberChange.promote
        : _MemberChange.demote;
    final choice = await showDialog<_MemberChange>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text('Manage $name'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('$title · ${_roleName(role)}'),
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: () => Navigator.pop(c, action),
              child: Text('Change role to ${_roleName(action.role)}'),
            ),
            const Divider(height: 28),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(c).colorScheme.error,
              ),
              onPressed: () => Navigator.pop(c, _MemberChange.remove),
              child: const Text('Remove from project'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (mounted && choice != null) {
      await _reviewMember(scope, name, role, choice);
    }
  }

  Future<void> _reviewMember(
    String scope,
    String name,
    String? role,
    _MemberChange action,
  ) async {
    final inviting = action == _MemberChange.invite,
        removing = action == _MemberChange.remove;
    bool valid() {
      if (!mounted ||
          busy ||
          api.closed ||
          tab != 2 ||
          scope != project ||
          !canManageMembers ||
          name == api.user) {
        return false;
      }
      final matches = rows(status['members'])
          .where((p) => p['username'] == name);
      return inviting
          ? matches.isEmpty
          : role != null &&
                _editable(name, role) &&
                matches.length == 1 &&
                matches.first['role'] == role;
    }

    if (!valid()) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text(
          inviting
              ? 'Review invitation'
              : removing
              ? 'Remove member?'
              : 'Review role change',
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: strong),
            Text(scope, style: small),
            const SizedBox(height: 12),
            Text(name, style: strong),
            Text(
              inviting
                  ? 'Invite as a member'
                  : removing
                  ? 'This removes their membership in this project.'
                  : '${_roleName(role)} to ${_roleName(action.role)}',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: removing
                ? FilledButton.styleFrom(
                    backgroundColor: Theme.of(c).colorScheme.error,
                  )
                : null,
            onPressed: () => Navigator.pop(c, true),
            child: Text(action.confirm),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    if (!valid()) {
      notice(context, 'Project access changed. Review the member list again.');
      return;
    }
    updateHome(() => busy = true);
    try {
      await api.bulk(
        'projects/v2/${action.path}',
        scope,
        inviting
            ? {'recipient': name}
            : {'username': name, 'role': ?action.role},
      );
      if (mounted && project == scope) {
        notice(
          context,
          inviting ? 'Invitation submitted' : 'Membership updated',
        );
        await load(quiet: true);
      }
    } catch (e) {
      if (mounted) notice(context, message(e));
    } finally {
      if (mounted) updateHome(() => busy = false);
    }
  }
}
