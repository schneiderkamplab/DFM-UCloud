part of 'main.dart';

bool _administers(Json resource) =>
    resource['permissions']?['myself']?.contains('ADMIN') == true;

extension _ResourceAccess on _HomeState {
  Future<void> resourceAccess(
    String type,
    Json item,
    VoidCallback reload,
  ) async {
    final scope = project, id = item['id'];
    if (scope == null || !_administers(item) || id is! String) return;
    try {
      final p = await api.request(
        'projects/v2/retrieve',
        project: scope,
        query: {'id': scope, 'includeGroups': 'true'},
      );
      if (!mounted || scope != project || p['id'] != scope) return;
      final groups = rows(p['status']?['groups'])
          .where((v) => v['specification']?['project'] == scope);
      final access = rows(item['permissions']?['others']);
      final selected = await showDialog<(Json, String)>(
        context: context,
        builder: (c) => SimpleDialog(
          title: Text('Group access · ${_specName(item)}'),
          children: [
            if (groups.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Create groups in Project first.'),
              ),
            for (final group in groups)
              Builder(
                builder: (context) {
                  final permissions =
                      access
                              .where(
                                (a) =>
                                    a['entity']?['group'] == group['id'] &&
                                    a['entity']?['projectId'] == scope,
                              )
                              .firstOrNull?['permissions']
                          as List? ??
                      [];
                  return ListTile(
                    title: Text(_specName(group)),
                    subtitle: Text(
                      permissions.isEmpty
                          ? 'No direct access'
                          : permissions.join(', '),
                    ),
                    trailing: _actions([
                      'Read only',
                      'Read and write',
                      if (permissions.isNotEmpty) 'Remove access',
                    ], (op) => Navigator.pop(c, (group, op))),
                  );
                },
              ),
          ],
        ),
      );
      if (selected == null || !mounted || scope != project) return;
      final (group, action) = selected;
      final entity = {
        'type': 'project_group',
        'projectId': scope,
        'group': group['id'],
      };
      if (await reviewed(
        action,
        '${_specName(group)} · ${_specName(item)} · ${_provider(item)}',
        () async {
          final fresh = await api.request(
            '$type/retrieve',
            project: scope,
            query: {'id': id, 'includeOthers': 'true'},
          );
          if (!_administers(fresh) ||
              fresh['owner']?['project'] != scope ||
              fresh['id'] != id ||
              jsonEncode(fresh['permissions']?['others'] ?? []) !=
                  jsonEncode(access)) {
            throw Problem(
              'Access changed. Refresh before editing permissions.',
            );
          }
          await api.bulk('$type/updateAcl', scope, {
            'id': id,
            'deleted': [
              if (access.any((e) => e['entity']?['group'] == group['id']))
                entity,
            ],
            'added': [
              if (action != 'Remove access')
                {
                  'entity': entity,
                  'permissions': [
                    'READ',
                    if (action == 'Read and write') 'EDIT',
                  ],
                },
            ],
          });
        },
      )) {
        reload();
      }
    } catch (e) {
      if (mounted) notice(context, message(e));
    }
  }
}
