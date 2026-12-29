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
  Widget grantList() {
    final scope = project;
    return _Directory(
      'Applications',
      () async => (await api.list(
        'grants/v2/browse',
        project: scope,
        query: const {
          'includeOutgoingApplications': 'true',
          'filter': 'SHOW_ALL',
          'includeIngoingApplications': 'false',
        },
      )).where((v) => _grantInScope(v, scope, api.user)).toList(),
      (v) => '${v['id']} ${v['status']?['overallState']}',
      (v, reload) {
        final doc = v['currentRevision']['document'];
        final state = v['status']?['overallState'];
        final label = 'Application #${v['id']}';
        return _entry(
          Icons.article_outlined,
          label,
          _describe([state, _dateLabel(v['updatedAt'])]),
          open: () => _details(context, label, {
            'Status': state,
            'Application': doc['form']?['text'],
            for (final form in rows(doc['form']?['answerForms']))
              for (final field in rows(form['answerFields']))
                (field['field']?['title'] ?? 'Answer'): field['answer'],
            'Requested': rows(doc['allocationRequests'])
                .map(
                  (v) => _describe([
                    v['provider'],
                    v['category'],
                    v['balanceRequested'],
                  ]),
                )
                .join('\n'),
            'Comments': rows(v['status']?['comments'])
                .map((v) => v['comment'])
                .join('\n'),
          }),
        );
      },
      actions: (_) => scope == null || canManageMembers
          ? grantButton(scope)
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
                'State': state?['state'],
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
      final result = await api.request(
        '$type/retrieveProducts',
        project: scope,
      );
      if (!mounted || scope != project) return;
      final options = [
        for (final entry in (result['productsByProvider'] as Map? ?? {}).values)
          for (final pair in rows(entry))
            if (pair['product'] != null &&
                (type != 'containerRepositories' ||
                    pair['support']?['containerRepositories']?['enabled'] ==
                        true) &&
                (!{
                      'containerRepositories',
                      'files/collections',
                    }.contains(type) ||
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
                  ]),
                ),
              ),
          ],
        ),
      );
      if (selected == null || !mounted || scope != project) return;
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
        'private-networks' => ['name', 'subdomain'],
        _ => <String>[],
      }) {
        if (!mounted || scope != project) return;
        final value = await _input(
          context,
          'Create ${p['name']}',
          field == 'domain' ? 'Domain label' : field,
        );
        if (value == null) return;
        spec[field] = field == 'domain'
            ? '${support?['domainPrefix'] ?? ''}$value${support?['domainSuffix'] ?? ''}'
            : value;
      }
      if (!mounted || scope != project) return;
      if (await reviewed(
        'Create resource',
        _describe([
          p['name'],
          cat['provider'],
          ...spec.values.skip(1),
          p['description'],
          'May consume your allocation.',
        ]),
        () async {
          await api.bulk(type, scope, spec);
        },
      )) {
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

  Widget usageReports() {
    final scope = project, memory = viewMemory;
    return StatefulBuilder(
      builder: (c, change) {
        final days = memory.usageDays;
        return _Directory(
          'usage reports',
          () async {
            final end = DateTime.now(),
                start = end.subtract(Duration(days: days));
            final result = await api.request(
              'accounting/v2/usage/retrieve',
              project: scope,
              query: {
                'start': start.millisecondsSinceEpoch.toString(),
                'end': end.millisecondsSinceEpoch.toString(),
              },
            );
            return rows(result['reports']);
          },
          _specName,
          (v, reload) {
            final k = v['kpis'], u = v['unitAndFrequency'];
            final products = rows(v['productsCovered']);
            final match = balances
                .where(
                  (a) => products.any(
                    (p) => p['provider'] == a.provider && p['name'] == a.name,
                  ),
                )
                .firstOrNull;
            final scale = AccountingScale.from({
              'accountingUnit': u?['unit'],
              'accountingFrequency': u?['frequency'],
              'productType': match?.type,
            });
            String amount(dynamic n) => n is num
                ? '${Allocation.format(n * scale.factor)} ${scale.label}'
                : 'Unavailable';
            final timeline = rows(v['usageOverTime']?['absolute']);
            final health = v['subProjectHealth'];
            return _entry(
              Icons.timeline,
              _specName(v),
              '${amount(k?['totalUsageAtStart'])} → ${amount(k?['totalUsageAtEnd'])}',
              open: () => _details(
                context,
                _specName(v),
                {
                  'Period': _describe([
                    _dateLabel(v['validFrom']),
                    _dateLabel(v['validUntil']),
                  ]),
                  'Categories': products
                      .map((p) => _describe([p['provider'], p['name']]))
                      .join('\n'),
                  'Local usage': amount(k?['localUsageAtEnd']),
                  'Total usage': amount(k?['totalUsageAtEnd']),
                  'Active quota': amount(k?['activeQuotaAtEnd']),
                  if (health?['subProjectCount'] != null)
                    'Subprojects':
                        '${health['subProjectCount']} total · ${health['atRisk']} at risk · ${health['idle']} idle',
                },
                actions: [
                  if (timeline.isNotEmpty)
                    Text('Recent samples', style: strong),
                  for (final point in timeline.reversed.take(12))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(_dateLabel(point['timestamp']), style: small),
                      subtitle: Text(amount(point['usage'])),
                      trailing: Text(
                        '${Allocation.format(point['utilizationPercent100'])}%',
                      ),
                    ),
                ],
              ),
            );
          },
          key: ValueKey(days),
          actions: (_) => Wrap(
            spacing: 6,
            children: [
              for (final n in [7, 30, 90])
                ChoiceChip(
                  label: Text('$n days'),
                  selected: n == days,
                  onSelected: (_) => change(() => memory.usageDays = n),
                ),
            ],
          ),
        );
      },
    );
  }
}
