part of 'main.dart';

bool _edits(Json item) => (item['permissions']?['myself'] as List? ?? []).any(
  (v) => v == 'ADMIN' || v == 'EDIT',
);
List<String> _bindings(Json item) => [
  for (final id
      in item['status']?['boundTo'] ?? item['status']?['members'] ?? [])
    '$id',
];

extension _Resources on _HomeState {
  Future<List<Json>> workspaceApplications(String? scope) async {
    return (await api.list(
      'grants/v2/browse',
      project: scope,
      query: const {
        'includeOutgoingApplications': 'true',
        'filter': 'SHOW_ALL',
        'includeIngoingApplications': 'false',
      },
    )).where((v) => _outgoingGrant(v, scope, api.user)).toList();
  }

  Widget grantList({String? only}) {
    final scope = project;
    return _Directory(
      'Applications',
      () async {
        if (only != null) {
          final v = await api.request(
            'grants/v2/retrieve',
            project: scope,
            query: {'id': only},
          );
          if (v['id'] != only ||
              project != scope ||
              !_outgoingGrant(v, scope, api.user)) {
            throw Problem('Application unavailable.');
          }
          return [v];
        }
        return workspaceApplications(scope);
      },
      (v) => _describe([
        v['id'],
        v['status']?['overallState'],
        v['currentRevision']?['document']?['recipient']?['title'],
      ]),
      (v, reload) {
        final doc = v['currentRevision']['document'];
        final state = v['status']?['overallState'];
        final label = 'Application #${v['id']}';
        return _entry(
          Icons.article_outlined,
          label,
          _describe([state, _dateLabel(v['updatedAt'])]),
          open: () => _details(
            context,
            label,
            _grantSummary(v),
            actions: [
              if (v['id'] is String && _grantInScope(v, scope, api.user))
                _action('Check credited allocations', Icons.date_range, () {
                  if (mounted && project == scope) showPeriods(grant: v['id']);
                }),
              if (v['id'] is String &&
                  state == 'APPROVED' &&
                  _grantInScope(v, scope, api.user) &&
                  (scope == null || canManageMembers))
                _action('Renew this application', Icons.event_repeat, () {
                  Navigator.pop(context);
                  if (mounted && project == scope) {
                    startRenewal(scope, applicationId: v['id']);
                  }
                }),
              _action('Ask Assistant', Icons.chat_outlined, () {
                Navigator.pop(context);
                openChat(
                  draft:
                      'Help me review $label in $title. Status $state.\n${rows(doc["allocationRequests"]).map((r) => _describe([r["provider"], r["category"], r["balanceRequested"]])).join("\n")}',
                );
              }),
              ..._grantHistoryTiles(v),
              if (v['id'] is String &&
                  _outgoingGrant(v, scope, api.user) &&
                  _myComments(v, api.user).isNotEmpty)
                _action('Remove my comment', Icons.delete_outline, () {
                  Navigator.pop(context);
                  removeOwnComment(v, scope, reload);
                }),
              if (_canRevise(v, scope, api.user))
                _action('Edit application', Icons.edit_outlined, () async {
                  Navigator.pop(context);
                  final account = api;
                  await Navigator.push<Object?>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => GrantApplication(
                        account,
                        scope,
                        title,
                        () => mounted && api == account && project == scope,
                        revision: v,
                        newProject: doc['recipient']?['type'] == 'newProject'
                            ? doc['recipient']['title']
                            : null,
                      ),
                    ),
                  );
                  if (mounted && project == scope) reload();
                }),
              if (state == 'IN_PROGRESS' && v['createdBy'] == api.user)
                for (final withdraw in [false, true])
                  _action(
                    withdraw ? 'Withdraw application' : 'Add comment',
                    withdraw ? Icons.cancel_outlined : Icons.comment_outlined,
                    () async {
                      Navigator.pop(context);
                      final comment = withdraw
                          ? null
                          : await _input(context, label, 'Comment', lines: 4);
                      if (!mounted ||
                          project != scope ||
                          !withdraw && comment == null) {
                        return;
                      }
                      if (await reviewed(
                        withdraw ? 'Withdraw application' : 'Post comment',
                        _describe([label, comment]),
                        () async {
                          final fresh = await api.request(
                            'grants/v2/retrieve',
                            project: scope,
                            query: {'id': v['id']},
                          );
                          if (fresh['id'] != v['id'] ||
                              fresh['createdBy'] != api.user ||
                              !_outgoingGrant(fresh, scope, api.user) ||
                              !const DeepCollectionEquality().equals(
                                fresh['currentRevision']?['document'],
                                doc,
                              ) ||
                              fresh['status']?['overallState'] !=
                                  'IN_PROGRESS' ||
                              fresh['currentRevision']?['revisionNumber'] !=
                                  v['currentRevision']?['revisionNumber'] ||
                              scope != project) {
                            throw Problem(
                              'Application changed. Refresh first.',
                            );
                          }
                          await api.request(
                            withdraw
                                ? 'grants/v2/updateState'
                                : 'grants/v2/postComment',
                            project: scope,
                            body: {
                              'applicationId': v['id'],
                              if (withdraw)
                                'newState': 'CLOSED'
                              else
                                'comment': comment,
                            },
                          );
                        },
                      )) {
                        reload();
                      }
                    },
                  ),
            ],
          ),
        );
      },
      actions: (_) => scope == null || canManageMembers
          ? Wrap(
              spacing: 8,
              children: [
                grantButton(scope),
                if (scope == null)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: const Text('Apply for a new project'),
                    onPressed: () async {
                      final name = await _input(
                        context,
                        'Apply for a new project',
                        'Project name',
                      );
                      if (!mounted ||
                          name == null ||
                          project != null ||
                          api.closed) {
                        return;
                      }
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => GrantApplication(
                            api,
                            null,
                            'New project · $name',
                            () => mounted && project == null && !api.closed,
                            newProject: name,
                          ),
                        ),
                      );
                    },
                  ),
              ],
            )
          : const Text('Only project administrators can apply.'),
    );
  }

  Widget resourceList(String name) {
    final scope = project;
    final types = name == 'Networking'
        ? {
            'ingresses': 'Public links',
            'networkips': 'IP addresses',
            'private-networks': 'Private networks',
          }
        : {'licenses': name};
    var type = name == 'Networking' ? viewMemory.network : types.keys.first;
    return StatefulBuilder(
      builder: (context, change) => _Directory(
        types[type]!,
        () => api.list(
          '$type/browse',
          project: scope,
          query: const {
            'includeOthers': 'true',
            'includeSupport': 'true',
            'includeProduct': 'true',
          },
        ),
        (v) =>
            '${_specName(v)} ${_provider(v)} ${v['status']?['ipAddress']} ${v['id']}',
        (item, reload) {
          final id = item['id'].toString(), state = item['status'];
          final address =
              state?['ipAddress'] ??
              item['specification']?['domain'] ??
              state?['subdomain'] ??
              item['specification']?['name'] ??
              item['specification']?['subdomain'];
          final label =
              address ??
              item['specification']?['product']?['id'] ??
              _specName(item);
          final attached = _bindings(item);
          return _entry(
            name == 'Networking' ? Icons.lan_outlined : Icons.badge_outlined,
            label,
            _describe([
              _provider(item),
              state?['state'],
              '#$id',
              if (attached.isNotEmpty) 'Jobs ${attached.join(', ')}',
            ]),
            open: () => _details(
              context,
              label,
              {
                'Provider': _provider(item),
                'Resource ID': id,
                'State': state?['state'] ?? state?['reclaimState'],
                if (type == 'private-networks') ...{
                  'Subnet': state?['cidrBlock'],
                  'Last used': _dateLabel(state?['lastUsedAt']),
                  'Reclaim after': _dateLabel(state?['reclaimAfter']),
                  'Network type': item['specification']?['type'] ?? 'ethernet',
                },
                'Owner': item['owner']?['createdBy'],
                'Created': _dateLabel(item['createdAt']),
                'Permissions': item['permissions']?['myself']?.join(', '),
                'Attached jobs': attached.isEmpty
                    ? 'None'
                    : attached.join(', '),
              },
              actions: [
                if (scope != null && _administers(item))
                  _action('Group access', Icons.groups_outlined, () {
                    Navigator.pop(context);
                    resourceAccess(type, item, reload);
                  }),
                if (type == 'private-networks' &&
                    item['specification']?['type'] != 'infiniband')
                  _action('Reserved addresses', Icons.lan, () {
                    Navigator.pop(context);
                    manageReservations(item);
                  }),
                if (type == 'networkips' &&
                    state?['resolvedSupport']?['support']?['firewall']?['enabled'] ==
                        true) ...[
                  Text('Open ports', style: strong),
                  Text(
                    _portSummary(item).isEmpty ? 'None' : _portSummary(item),
                  ),
                  if (_edits(item))
                    _action('Edit firewall', Icons.security, () {
                      Navigator.pop(context);
                      editFirewall(item, reload);
                    }),
                ],
                if (address != null)
                  _action(
                    'Copy address',
                    Icons.copy,
                    () => Clipboard.setData(ClipboardData(text: address)),
                  ),
                for (final job in [
                  ...jobs,
                  ...queue,
                ].where((j) => attached.contains(j['id'])))
                  _action('Job ${_specName(job)}', Icons.open_in_new, () {
                    Navigator.pop(context);
                    openRun(scope, title, job, connectionsFor(job));
                  }),
                if (_edits(item) && attached.isEmpty)
                  _action('Release', Icons.delete_outline, () async {
                    Navigator.pop(context);
                    if (await reviewed(
                      'Release',
                      '$label · ${_provider(item)} · #$id',
                      () async {
                        final fresh = await api.request(
                          '$type/retrieve',
                          project: scope,
                          query: {'id': id},
                        );
                        if (fresh['id'] != id ||
                            !_edits(fresh) ||
                            fresh['status'] == null ||
                            _bindings(fresh).isNotEmpty) {
                          throw Problem('Resource changed or in use.');
                        }
                        await api.removeResource(type, scope, id);
                      },
                    )) {
                      reload();
                    }
                  }),
              ],
            ),
          );
        },
        key: ValueKey(type),
        actions: (reload) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (types.length > 1)
              Subtabs(
                types.values.toList(),
                types.keys.toList().indexOf(type),
                (i) => change(
                  () => type = viewMemory.network = types.keys.elementAt(i),
                ),
                short: const ['Links', 'IP addresses', 'Networks'],
              ),
            _action(
              'Create resource',
              Icons.add,
              () => createResource(type, reload),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> createResource(String type, VoidCallback reload) async {
    final scope = project;
    try {
      final spec = await _resourceSpec(context, api, scope, title, type);
      if (!mounted || scope != project || spec == null) return;
      if (await reviewed('Create resource', spec.summary, () async {
        await spec.create(
          () => mounted && project == scope && api == spec._api,
        );
      }, options: spec.accessOptions)) {
        reload();
      }
    } catch (e) {
      if (mounted) notice(context, message(e));
    }
  }
}

extension _ResourceShortcuts on _HomeState {
  Widget? balanceAction(Allocation a) {
    final (label, index) = switch (a.type) {
      'INFERENCE' => ('Choose model', 4),
      'NETWORK_IP' => ('Manage IPs', 2),
      'PRIVATE_NETWORK' => ('Private networks', 2),
      'INGRESS' => ('Public links', 2),
      'LICENSE' => ('Manage licenses', 3),
      'STORAGE' => ('Open Drives', -1),
      'COMPUTE' => ('Start job', -2),
      _ => ('', 0),
    };
    if (label.isEmpty) return null;
    return Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
        icon: const Icon(Icons.arrow_forward, size: 16),
        label: Text(label),
        onPressed: busy
            ? null
            : () {
                if (index == -2) {
                  startApp();
                  return;
                }
                if (index == -1) {
                  navigate(5);
                  selectSection(0);
                  return;
                }
                if (index == 4) {
                  viewMemory.threads = false;
                  viewMemory.aiProvider = a.provider;
                }
                if (index == 2) {
                  viewMemory.network = switch (a.type) {
                    'NETWORK_IP' => 'networkips',
                    'PRIVATE_NETWORK' => 'private-networks',
                    _ => 'ingresses',
                  };
                }
                selectSection(index);
              },
      ),
    );
  }

  Widget usageReports(bool modern) {
    final scope = project, memory = viewMemory;
    return StatefulBuilder(
      builder: (c, change) {
        final days = memory.usageDays, legacy = !modern || memory.legacyUsage;
        return _Directory(
          'usage reports',
          () async {
            final range = memory.reportPeriod;
            final end = range == null
                ? DateTime.now()
                : DateTime(range.end.year, range.end.month, range.end.day + 1);
            final start = range?.start ?? end.subtract(Duration(days: days));
            final result = await api.request(
              legacy
                  ? 'accounting/v2/usage/retrieve'
                  : 'accounting/v2/usage/retrieveOverview',
              project: scope,
              query: {
                'start': '${start.millisecondsSinceEpoch}',
                'end': '${end.millisecondsSinceEpoch}',
              },
            );
            return [
              for (final group in rows(
                result[legacy ? 'reports' : 'unitGroups'],
              ))
                {
                  ...group,
                  'start': start.millisecondsSinceEpoch,
                  'end': end.millisecondsSinceEpoch,
                },
            ];
          },
          (v) => _describe([v['title'], v['productType']]),
          (v, reload) {
            final amount = usageFormatter(v);
            if (legacy) {
              final k = v['kpis'];
              return _entry(
                Icons.history,
                v['title'],
                'Total usage ${amount(k?['totalUsageAtStart'])} → ${amount(k?['totalUsageAtEnd'])}',
                open: () => legacyReport(v, scope),
              );
            }
            return _entry(
              Icons.timeline,
              v['title'],
              _describe([
                '${amount(v["periodUsage"])} used in period · ${amount(v["activeQuota"])} active quota',
                _dropSummary(v['nextQuotaDrop'], amount),
              ]),
              open: () => usageDetail(v, scope, v['start'], v['end']),
            );
          },
          key: ValueKey((days, memory.reportPeriod, legacy)),
          actions: (_) => Wrap(
            spacing: 6,
            children: [
              if (modern)
                FilterChip(
                  label: const Text('Legacy reports'),
                  selected: legacy,
                  onSelected: (v) => change(() => memory.legacyUsage = v),
                ),
              for (final n in [7, 30, 90])
                ChoiceChip(
                  label: Text('$n days'),
                  selected: memory.reportPeriod == null && n == days,
                  onSelected: (_) => change(() {
                    memory.reportPeriod = null;
                    memory.usageDays = n;
                  }),
                ),
              ActionChip(
                avatar: const Icon(Icons.calendar_month),
                label: Text(
                  memory.reportPeriod == null
                      ? 'Custom dates'
                      : '${memory.reportPeriod!.start.toString().split(" ").first} – ${memory.reportPeriod!.end.toString().split(" ").first}',
                ),
                onPressed: () async {
                  final dates = await showDateRangePicker(
                    context: c,
                    firstDate: DateTime(2018),
                    lastDate: DateTime.now(),
                    initialDateRange: memory.reportPeriod,
                  );
                  if (c.mounted && dates != null) {
                    change(() => memory.reportPeriod = dates);
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

List<Json> _ports(Json item) =>
    rows(item['specification']?['firewall']?['openPorts']);
String _portSummary(Json item) => _portsLabel(_ports(item));

extension _Firewall on _HomeState {
  Future<void> editFirewall(Json item, VoidCallback reload) async {
    final scope = project, source = api, user = api.user;
    bool valid() =>
        mounted &&
        project == scope &&
        source == api &&
        api.user == user &&
        !api.closed;
    final old = _portSummary(item);
    final jobs = _bindings(item)..sort();
    final address = item['status']?['ipAddress'];
    final exposure = jobs.isEmpty
        ? 'No attached jobs'
        : 'Applies to jobs ${jobs.join(", ")}';
    final ports = await _choosePorts(context, existing: _ports(item));
    if (ports == null || !valid()) return;
    final input = _portsLabel(ports);
    if (input == old) return;
    final id = item['id'];
    if (await reviewed(
      'Replace open ports',
      '${address ?? id}\n$exposure\nBefore\n${old.isEmpty ? "None" : old}\nAfter\n${input.isEmpty ? 'Close all ports' : input}',
      () async {
        if (!valid()) throw ExpiredSession();
        final fresh = await api.request(
          'networkips/retrieve',
          project: scope,
          query: {'id': id, 'includeSupport': 'true'},
        );
        if (!valid() ||
            fresh['id'] != id ||
            !_edits(fresh) ||
            fresh['status']?['resolvedSupport']?['support']?['firewall']?['enabled'] !=
                true ||
            fresh['status']?['ipAddress'] != address ||
            !const DeepCollectionEquality().equals(
              _bindings(fresh)..sort(),
              jobs,
            ) ||
            _portSummary(fresh) != old) {
          throw Problem(
            'Address, attached jobs, firewall or permissions changed. Refresh first.',
          );
        }
        await api.bulk('networkips/firewall', scope, {
          'id': id,
          'firewall': {'openPorts': ports},
        });
      },
    )) {
      reload();
    }
  }
}

Future<ResourceQuote?> _resourceSpec(
  BuildContext context,
  Cloud api,
  String? scope,
  String title,
  String type, {
  String? provider,
}) async {
  final account = api.user;
  final result = await api.request('$type/retrieveProducts', project: scope);
  if (!context.mounted || api.closed) return null;
  final options = [
    for (final entry in (result['productsByProvider'] as Map? ?? {}).values)
      for (final pair in rows(entry))
        if (pair['product'] != null &&
            (provider == null ||
                pair['product']['category']['provider'] == provider) &&
            (type != 'containerRepositories' ||
                pair['support']?['containerRepositories']?['enabled'] ==
                    true) &&
            (!{'containerRepositories', 'files/collections'}.contains(type) ||
                pair['support']?['collection']?['usersCanCreate'] == true))
          pair,
  ];
  if (options.isEmpty) {
    throw Problem('No available products in this workspace.');
  }
  final selected = await showDialog<Json>(
    context: context,
    builder: (c) => SimpleDialog(
      title: Text('Choose product · $title'),
      children: [
        for (final pair in options)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, pair),
            child: Text(
              _describe([
                pair['product']['name'],
                pair['product']['category']['provider'],
                pair['product']['description'],
                productRate(pair['product']),
              ]),
            ),
          ),
      ],
    ),
  );
  if (selected == null || !context.mounted || api.closed) return null;
  final p = selected['product'],
      cat = p['category'],
      support = selected['support'];
  final spec = <String, dynamic>{
    'product': {
      'id': p['name'],
      'category': cat['name'],
      'provider': cat['provider'],
    },
  };
  for (final field in switch (type) {
    'files/collections' => ['title'],
    'containerRepositories' => ['name'],
    'ingresses' => ['domain'],
    'private-networks' => ['name'],
    _ => <String>[],
  }) {
    if (!context.mounted || api.closed) return null;
    final value = await _input(
      context,
      'Create ${p['name']}',
      field == 'domain' ? 'Domain label' : field,
    );
    if (value == null) return null;
    if (field == 'domain' &&
        !RegExp(r'^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$')
            .hasMatch(value)) {
      throw Problem(
        'Use a domain label of up to 63 letters, digits or internal hyphens.',
      );
    }
    spec[field] = field == 'domain'
        ? '${support?['domainPrefix'] ?? ''}$value${support?['domainSuffix'] ?? ''}'
        : value;
  }
  if (!context.mounted || api.closed) return null;

  if (type == 'private-networks') {
    spec['type'] = support?['networkType'] ?? 'ethernet';
    if (spec['type'] != 'infiniband') {
      final cidr = await _chooseCidr(context, support ?? <String, dynamic>{});
      if (cidr == null) return null;
      if (cidr.isNotEmpty) spec['cidr'] = cidr;
    }
  }
  if (type == 'networkips' && support?['firewall']?['enabled'] == true) {
    if (!context.mounted || api.closed || account != api.user) return null;
    final ports = await _choosePorts(context);
    if (ports == null) return null;
    spec['firewall'] = {'openPorts': ports};
  }
  if (!context.mounted || api.closed || account != api.user) return null;
  return ResourceQuote(api, scope, type, spec, selected);
}
