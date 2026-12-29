part of 'main.dart';

bool _canRecoverStack(Json stack) =>
    stack['status']?['disasterRecoveryDeclared'] == true &&
    stack['permissions']?['myself']?.contains('EDIT') == true &&
    rows(stack['status']?['jobs']).every(
      (job) =>
          (int.tryParse(
                '${job['specification']?['labels']?['ucloud.dk/ucxport']}',
              ) ??
              0) <=
          0,
    );

String _stackDependencies(Json stack) => jsonEncode({
  for (final key in [
    'jobs',
    'publicIps',
    'licenses',
    'networks',
    'publicLinks',
  ])
    key: [
      for (final v in rows(stack['status']?[key]))
        '${v["id"]}:${v["status"]?["state"]}',
    ]..sort(),
});

extension _StackActions on _HomeState {
  Future<bool> typedResourceCheck(String type, String id) async {
    final result = await _input(
      context,
      'Permanently delete $type?',
      'Enter ID $id to continue',
      action: 'Review deletion',
    );
    if (!mounted || result == null) return false;
    if (result == id) return true;
    notice(context, 'ID did not match. Nothing was deleted.');
    return false;
  }

  List<Widget> stackActions(Json stack, String? scope, VoidCallback reload) {
    final id = stack['id'] as String;
    if (stack['status']?['jobs'] is! List) return [];
    Future<void> change(bool recover) async {
      Navigator.pop(context);
      if (!mounted || scope != project) return;
      bool drive = false;
      if (!recover) {
        final choice = await showDialog<bool>(
          context: context,
          builder: (c) => SimpleDialog(
            title: Text('State drive for $id'),
            children: [
              for (final remove in [false, true])
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, remove),
                  child: Text(
                    remove
                        ? 'Delete drive and all its files'
                        : 'Keep the application drive',
                  ),
                ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c),
                child: const Text('Cancel'),
              ),
            ],
          ),
        );
        if (choice == null ||
            !mounted ||
            scope != project ||
            !await typedResourceCheck('stack', id)) {
          return;
        }
        drive = choice;
      }
      if (!mounted || scope != project) return;
      await reviewed(
        recover ? 'Start disaster recovery' : 'Permanently delete stack',
        'Stack $id · ${rows(stack['status']['jobs']).length} jobs\n${recover ? "Starts a recovery job on the state drive and replaces all current control-plane machines. This consumes allocated resources." : "This permanently removes the stack and its machines. ${drive ? "The dedicated drive and all files will be deleted." : "The dedicated drive will be retained."}"}',
        () async {
          final fresh = await api.request(
            'jobs/stacks/retrieve',
            project: scope,
            query: {'id': id},
          );
          if (!mounted ||
              scope != project ||
              api.closed ||
              fresh['id'] != id ||
              fresh['status']?['jobs'] is! List ||
              _stackDependencies(stack) != _stackDependencies(fresh) ||
              !(recover ? _canRecoverStack(fresh) : _administers(fresh))) {
            throw Problem('Stack or permissions changed. Review it again.');
          }
          if (recover) {
            await api.request(
              'jobs/stacks/spawnDeclaredJob',
              project: scope,
              body: {'id': id},
            );
          } else {
            await api.deleteStack(scope, id, deleteStateDrive: drive);
          }
        },
      );
      if (mounted && project == scope) reload();
    }

    return [
      if (_canRecoverStack(stack))
        _action('Start disaster recovery', Icons.restore, () => change(true)),
      if (_administers(stack))
        _action('Delete stack', Icons.delete_forever, () => change(false)),
    ];
  }
}

String? stackController(Json? stack, String? scope) {
  final status = stack?['status'], id = status?['ucxConnectJobId'];
  if (status?['ucxUiMode'] != 'Replacement' || id is! String || id.isEmpty) {
    return null;
  }
  final jobs = rows(status['jobs']);
  if (jobs.any((v) => v['owner'] is! Json || v['owner']['project'] != scope)) {
    return null;
  }
  final job = jobs.where((v) => v['id'] == id).singleOrNull;
  return job?['status']?['state'] == 'RUNNING' ? id : null;
}

Json stackInfo(Json stack) {
  final status = stack['status'];
  return {
    'id': stack['id'],
    'type': stack['type'] ?? '',
    'provider':
        rows(status['jobs'])
            .firstOrNull?['specification']?['product']?['provider'] ??
        '',
    'createdAt': stack['createdAt'] ?? 0,
    'resourceCount': [
      'jobs',
      'licenses',
      'publicIps',
      'publicLinks',
      'networks',
    ].fold<int>(0, (n, k) => n + rows(status[k]).length),
  };
}
