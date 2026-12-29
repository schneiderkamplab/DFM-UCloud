part of 'main.dart';

bool _isVm(Json job) =>
    job['status']?['resolvedApplication']?['invocation']?['tool']?['tool']?['description']?['backend'] ==
    'VIRTUAL_MACHINE';
bool _powerEnabled(Json job) =>
    _edits(job) &&
    _isVm(job) &&
    job['status']?['resolvedSupport']?['support']?['virtualMachine']?['suspension'] ==
        true;

extension _VirtualMachines on _HomeState {
  Widget virtualMachines() {
    final scope = project;
    return _Directory(
      'Virtual machines',
      () async {
        final results = <Json>[];
        for (final state in ['RUNNING', 'SUSPENDED', 'IN_QUEUE']) {
          final items = await api.list(
            'jobs/browse',
            project: scope,
            query: {
              'filterState': state,
              'includeSupport': 'true',
              'includeApplication': 'true',
              'includeUpdates': 'true',
              'includeProduct': 'true',
              'includeParameters': 'true',
            },
          );
          results.addAll(
            items.where(
              (j) =>
                  _isVm(j) &&
                  j['status']['state'] == state &&
                  j['owner']?['project'] == scope,
            ),
          );
        }
        return results;
      },
      (job) => _describe([
        jobName(job),
        job['id'],
        _provider(job),
        job['status']['state'],
      ]),
      (job, reload) {
        final state = job['status']['state'],
            spec = job['specification'],
            id = job['id'];
        final running = state == 'RUNNING';
        return _entry(
          Icons.computer,
          jobName(job),
          _describe([state, machineLabel(job), _provider(job)]),
          open: () => _details(
            context,
            jobName(job),
            {
              'Machine': machineLabel(job),
              'Provider': _provider(job),
              'State': state,
              'Job': id,
              'Application': _describe([
                spec['application']?['name'],
                spec['application']?['version'],
              ]),
              'Hostname': spec['hostname'],
              'SSH': spec['sshEnabled'] == true ? 'Enabled' : 'Disabled',
              for (final key in ['os', 'kernel', 'image'])
                key: spec['parameters']?[key]?['value'],
              for (final pair in rows(spec['resources']).indexed)
                '${pair.$1 + 1} · ${pair.$2["type"]}':
                    pair.$2['path'] ?? pair.$2['id'] ?? pair.$2['hostname'],
            },
            actions: [
              if (state != 'SUSPENDED')
                _action('Job details', Icons.open_in_new, () {
                  Navigator.pop(context);
                  openRun(scope, title, job, connectionsFor(job));
                }),
              if (_edits(job))
                for (final action in [
                  if (_powerEnabled(job)) ...[
                    if (running) ...['Power off', 'Restart'],
                    if (state == 'SUSPENDED') 'Power on',
                  ],
                  'Stop and delete VM',
                ])
                  _action(
                    action,
                    action == 'Stop and delete VM'
                        ? Icons.delete_forever
                        : Icons.power_settings_new,
                    () async {
                      Navigator.pop(context);
                      final deleting = action == 'Stop and delete VM';
                      if (deleting && !await typedResourceCheck('VM', id)) {
                        return;
                      }
                      if (!mounted || scope != project) return;
                      await reviewed(
                        action,
                        deleting
                            ? '${jobName(job)} · #$id\nThis permanently removes the VM and its local data. Back up anything you need first.'
                            : '${jobName(job)} · #$id\n${running ? "This suspends the VM and interrupts connections. Save your work first. Attached storage may still incur charges." : "Resuming can consume the workspace allocation."}',
                        () async {
                          final fresh = await api.request(
                            'jobs/retrieve',
                            project: scope,
                            query: {
                              'id': id,
                              'includeSupport': 'true',
                              'includeApplication': 'true',
                            },
                          );
                          if (scope != project ||
                              fresh['id'] != id ||
                              fresh['owner'] is! Json ||
                              fresh['owner']['project'] != scope ||
                              !_isVm(fresh) ||
                              !_edits(fresh) ||
                              (!deleting && !_powerEnabled(fresh)) ||
                              fresh['status']['state'] != state) {
                            throw Problem(
                              'Machine state or permissions changed. Refresh first.',
                            );
                          }
                          if (deleting) {
                            await api.bulk('jobs/terminate', scope, {'id': id});
                            return;
                          }
                          if (running) {
                            await api.bulk('jobs/suspend', scope, {'id': id});
                          }
                          if (action == 'Restart') {
                            await waitForSuspension(
                              api,
                              scope,
                              id,
                              () => mounted && scope == project,
                            );
                          }
                          if (!running || action == 'Restart') {
                            try {
                              if (scope != project || api.closed || !mounted) {
                                throw Problem('Workspace changed.');
                              }
                              await api.bulk('jobs/unsuspend', scope, {
                                'id': id,
                              });
                            } catch (_) {
                              throw Problem(
                                'Power on not confirmed. Refresh to check whether the VM remains suspended.',
                              );
                            }
                          }
                        },
                      );
                      reload();
                    },
                  ),
            ],
          ),
        );
      },
      actions: (refresh) => Wrap(
        spacing: 8,
        children: [
          _action('New VM', Icons.add, () => infrastructure(true)),
          _action('Refresh machines', Icons.refresh, refresh),
        ],
      ),
    );
  }
}
