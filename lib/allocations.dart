part of 'main.dart';

enum _BalanceFilter {
  all('All'),
  limits('Near limit'),
  unknown('Unknown');

  const _BalanceFilter(this.label);
  final String label;
  bool matches(Allocation a) => switch (this) {
    all => true,
    limits => a.nearLimit,
    unknown => a.unknown,
  };
}

/// Match only allocations paid into the current wallet. Child delegations,
/// aggregate usage and grant decisions do not constitute a credit.
List<Json> fundingPeriods(
  List<Json> wallets,
  DateTime now, {
  String? grant,
  Allocation? resource,
}) {
  final entries = <Json>[];
  final timestamp = now.millisecondsSinceEpoch;
  for (final wallet in wallets) {
    final category = wallet['paysFor'];
    if (category is! Json ||
        category['name'] is! String ||
        category['provider'] is! String) {
      continue;
    }
    if (resource != null &&
        (category['name'] != resource.name ||
            category['provider'] != resource.provider ||
            category['productType'] != resource.type)) {
      continue;
    }
    final scale = AccountingScale.from(category);
    for (final source in rows(wallet['allocationGroups'])) {
      for (final a in rows(source['group']?['allocations'])) {
        final id = a['grantedIn']?.toString();
        if (grant != null && (grant.isEmpty || grant != id)) continue;
        final from = a['startDate'], to = a['endDate'], amount = a['quota'];
        final state = a['retired'] == true
            ? 'Retired'
            : from is! int || to is! int || from >= to
            ? 'Period unavailable'
            : timestamp >= to
            ? 'Expired'
            : timestamp < from
            ? 'Upcoming'
            : a['activated'] == false
            ? 'Pending activation'
            : 'Current period';
        entries.add({
          'resource': "${category['provider']} · ${category['name']}",
          'source': source['parent']?['projectTitle'],
          'start': from,
          'end': to,
          'state': state,
          'grant': id,
          'quota': amount is num && amount.isFinite
              ? '${Allocation.format(amount * scale.factor)} ${scale.label}'
              : 'Quota unavailable',
        });
      }
    }
  }
  entries.sort(
    (a, b) => (b['start'] is int ? b['start'] as int : 0).compareTo(
      a['start'] is int ? a['start'] as int : 0,
    ),
  );
  return entries;
}

extension _AllocationPage on _HomeState {
  Future<void> showPeriods({String? grant, Allocation? resource}) async {
    final scope = project, account = api;
    bool valid() =>
        mounted && scope == project && api == account && !account.closed;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (page) => Scaffold(
          appBar: AppBar(
            title: Text(
              grant == null ? 'Funding periods' : 'Funding for #$grant',
            ),
          ),
          body: SafeArea(
            child: _Directory(
              'periods',
              () async {
                if (!valid()) throw Problem('Workspace changed.');
                final wallets = await account.list(
                  'accounting/v2/browseWallets',
                  project: scope,
                );
                if (!valid()) throw Problem('Workspace changed.');
                return fundingPeriods(
                  wallets,
                  DateTime.now(),
                  resource: resource,
                  grant: grant,
                );
              },
              (v) => _describe(v.values.toList()),
              (v, _) {
                final id = v['grant'];
                return _entry(
                  Icons.date_range,
                  _describe([v['state'], v['quota']]),
                  _describe([
                    v['resource'],
                    v['source'],
                    _dateLabel(v['start']),
                    _dateLabel(v['end']),
                    if (id != null) 'Application #$id',
                  ]),
                  open: grant != null || id == null
                      ? null
                      : () {
                          if (!valid()) return;
                          Navigator.push<void>(
                            page,
                            MaterialPageRoute(
                              builder: (_) => Scaffold(
                                appBar: AppBar(
                                  title: Text('$title · Application #$id'),
                                ),
                                body: SafeArea(child: grantList(only: id)),
                              ),
                            ),
                          );
                        },
                );
              },
              empty: grant == null ? 'No individual funding periods reported.' : 'No linked allocation visible in this workspace. An approval alone does not establish a credit.',
              actions: (_) => Text(
                '$title · Amounts show allocated quota. Check the balance for remaining usage.',
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget grantButton(String? scope) => Wrap(
    spacing: 8,
    runSpacing: 6,
    children: [
      if (!workspaceDetail.basic)
        FilledButton.tonalIcon(
          icon: const Icon(Icons.note_add_outlined, size: 17),
          label: const Text('Apply for resources'),
          onPressed: busy ? null : () => applyForResources(scope),
        ),
      OutlinedButton.icon(
        icon: const Icon(Icons.auto_awesome_outlined, size: 17),
        label: const Text('Guided application'),
        onPressed: busy ? null : guidedGrant,
      ),
    ],
  );
  void applyForResources(
    String? scope, {
    bool guided = false,
    String? newProject,
  }) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => GrantApplication(
        api,
        scope,
        newProject == null ? title : 'New project · $newProject',
        guided: guided,
        newProject: newProject,
        () =>
            mounted &&
            project == scope &&
            !api.closed &&
            (scope == null || ['PI', 'ADMIN'].contains(status['myRole'])),
      ),
    ),
  );
  List<Widget> allocationPage(String query, bool admin) {
    final scope = project;
    final providers = balances.map((a) => a.provider).toSet().toList()..sort();
    final scoped = balances
        .where(
          (a) =>
              (providerFilter == null || a.provider == providerFilter) &&
              '${a.name} ${a.provider}'.toLowerCase().contains(query),
        )
        .toList();
    final shown = scoped.where(balanceFilter.matches).toList();
    final group = viewMemory.group;
    String by(Allocation a) => group == 'Provider' ? a.provider : a.name;
    if (group != 'Usage') shown.sort((a, b) => by(a).compareTo(by(b)));
    final search = searchBox(localSearch, localFocus, 'Find resource');
    final smallView =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(13) > 16;
    final provider = DropdownButtonFormField<String>(
      key: ValueKey(providerFilter),
      initialValue: providerFilter ?? '',
      isExpanded: true,
      style: strong.copyWith(fontSize: 13),
      decoration: const InputDecoration(
        isDense: true,
        border: OutlineInputBorder(),
        constraints: BoxConstraints(minHeight: 48),
        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 13),
      ),
      items: [
        for (final name in ['', ...providers])
          DropdownMenuItem(
            value: name,
            child: Text(
              name.isEmpty ? 'All providers' : name,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (v) => updateHome(() => providerFilter = v == '' ? null : v),
    );
    final filters = <Widget>[
      LayoutBuilder(
        builder: (_, c) =>
            c.maxWidth < 320 || MediaQuery.textScalerOf(context).scale(13) > 16
            ? Column(children: [search, const SizedBox(height: 8), provider])
            : Row(
                children: [
                  Expanded(child: search),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: c.maxWidth > 540 ? 220 : 144,
                    child: provider,
                  ),
                ],
              ),
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final filter in _BalanceFilter.values)
            _filterChip(
              filter.label,
              scoped.where(filter.matches).length,
              balanceFilter == filter,
              () => updateHome(() => balanceFilter = filter),
            ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(switch (balanceFilter) {
          _BalanceFilter.all => 'Highest percentage used first',
          _BalanceFilter.limits => 'At least 90% used',
          _BalanceFilter.unknown => 'Balance unavailable',
        }, style: strong),
      ),
      Wrap(
        children: [
          for (final g in ['Usage', 'Provider', 'Resource'])
            ChoiceChip(
              label: Text(g),
              selected: group == g,
              onSelected: (_) => updateHome(() => viewMemory.group = g),
            ),
        ],
      ),
    ];
    return [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(workspaceStamp, style: small),
          if (smallView && scope != null && !admin)
            IconButton(
              tooltip: 'Application eligibility',
              icon: const Icon(Icons.info_outline),
              onPressed: () => _details(context, 'Apply for resources', {
                'Eligibility': status['myRole'] == null
                    ? 'Refresh project access.'
                    : 'Only the project PI or administrators can apply.',
              }),
            ),
          if (!workspaceDetail.basic &&
              shown.isNotEmpty &&
              !failed(WorkspaceSource.allocations))
            OutlinedButton.icon(
              onPressed: loading || busy
                  ? null
                  : () async {
                      if (!mounted || project != scope || api.closed) return;
                      try {
                        await _exportBytes(
                          context,
                          allocationCsv(title, shown, workspaceUpdated),
                          'allocations.csv',
                        );
                      } catch (e) {
                        if (mounted) notice(context, message(e));
                      }
                    },
              icon: const Icon(Icons.file_download_outlined),
              label: Text('Export CSV (${shown.length})'),
            ),
          if (scope == null || admin) ...[
            grantButton(scope),
            OutlinedButton.icon(
              onPressed: busy ? null : () => startRenewal(scope),
              icon: const Icon(Icons.event_repeat),
              label: const Text('Prepare renewal'),
            ),
          ],
        ],
      ),
      const SizedBox(height: 8),
      if (widget.automaticGuides &&
          !api.demo &&
          balances.isEmpty &&
          !loading &&
          errors.isEmpty &&
          (scope == null || admin))
        tip(Guide.apply),
      if (!smallView && scope != null && !admin)
        Text(
          status['myRole'] == null
              ? 'Application eligibility unavailable. Refresh project access.'
              : 'Only the project PI or administrators can apply for resources.',
          style: small,
        ),
      if (failed(WorkspaceSource.allocations))
        OutlinedButton(
          onPressed: loading ? null : refreshWorkspace,
          child: const Text('Retry allocations'),
        )
      else if (balances.isEmpty) ...[
        if (!loading) const Text('No allocations in this workspace.'),
      ] else ...[
        if (smallView)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            leading: const Icon(Icons.tune),
            title: Text(
              'Filter and group',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            subtitle: Text(
              _describe([
                providerFilter ?? 'All providers',
                balanceFilter.label,
                group,
                if (query.isNotEmpty) query,
              ]),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            children: filters,
          )
        else
          ...filters,
        if (shown.isEmpty)
          panel(
            Column(
              children: [
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('No matching allocations'),
                ),
                TextButton(
                  onPressed: () => updateHome(() {
                    providerFilter = null;
                    balanceFilter = _BalanceFilter.all;
                    localSearch.clear();
                  }),
                  child: const Text('Clear filters'),
                ),
              ],
            ),
          )
        else
          LayoutBuilder(
            builder: (_, c) {
              final width = c.maxWidth >= 760
                  ? (c.maxWidth - 12) / 2
                  : c.maxWidth;
              return Wrap(
                spacing: 12,
                children: [
                  for (final (i, a) in shown.indexed) ...[
                    if (group != 'Usage' &&
                        (i == 0 || by(a) != by(shown[i - 1])))
                      SizedBox(width: c.maxWidth, child: heading(by(a))),
                    SizedBox(
                      width: width,
                      child: _BalanceCard(
                        a,
                        this,
                        action: Wrap(
                          spacing: 6,
                          children: [
                            ?balanceAction(a),
                            OutlinedButton.icon(
                              onPressed: () => showPeriods(resource: a),
                              icon: const Icon(Icons.date_range),
                              label: const Text('Funding periods'),
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.sell_outlined, size: 16),
                              label: const Text('Prices'),
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => Scaffold(
                                    appBar: AppBar(
                                      title: Text('${a.name} · ${a.provider}'),
                                    ),
                                    body: SafeArea(child: productsCatalog(a)),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ExpansionTile(
          key: PageStorageKey('balance-help'),
          tilePadding: EdgeInsets.zero,
          title: Text('How balances are calculated', style: strong),
          children: [
            Text(
              'Remaining balance is recorded quota minus usage. It does not guarantee machine availability. Near limit includes usage at or above 90%. Unknown means quota or usage is unavailable. Each balance uses its own accounting unit.',
              style: small,
            ),
          ],
        ),
      ],
    ];
  }
}

class _BalanceCard extends StatelessWidget {
  final Allocation a;
  final Widget? action;
  final _HomeState home;
  const _BalanceCard(this.a, this.home, {this.action});
  @override
  Widget build(BuildContext context) {
    final storage = a.type == 'STORAGE' && !a.free;
    final used = a.displayedUsage;
    final ratio = a.free ? null : a.displayedFraction;
    final remainder = a.free || used == null || a.quota == null || a.quota! < 0
        ? null
        : a.quota! - used;
    final left =
        storage &&
            remainder != null &&
            a.maxUsable != null &&
            a.maxUsable! >= 0 &&
            a.maxUsable! < remainder
        ? a.maxUsable
        : remainder;
    final color = left == null
        ? muted
        : left <= 0
        ? danger
        : a.nearLimit
        ? amber
        : sea;
    final status = left == null
        ? ''
        : left < 0
        ? 'Over limit'
        : left == 0
        ? remainder == 0
              ? 'At limit'
              : 'Unavailable'
        : a.nearLimit
        ? 'Near limit'
        : '';
    final balance = left != null
        ? '${Allocation.format(left.abs())} ${a.unit} ${left < 0 ? 'over' : 'left'}'
        : a.free
        ? 'Free to use'
        : a.quota == null || a.quota! < 0
        ? 'Quota unknown'
        : 'Usage unknown';
    Widget pair(Widget first, Widget second) => Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 6,
      children: [first, second],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: panel(
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              pair(
                Text(a.name, style: strong),
                Text(balance, style: strong.copyWith(color: color)),
              ),
              const SizedBox(height: 3),
              pair(Text(a.provider, style: small), ifStatus(status, color)),
              Text(
                a.nextExpiry == null
                    ? 'No expiry reported'
                    : 'Next expiry · ${MaterialLocalizations.of(context).formatMediumDate(a.nextExpiry!)}',
                style: small,
              ),
              if (ratio != null)
                Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: LinearProgressIndicator(
                    value: ratio.clamp(0, 1),
                    minHeight: 6,
                    color: color,
                    backgroundColor: line,
                    borderRadius: BorderRadius.circular(7),
                  ),
                ),
              const SizedBox(height: 7),
              if (storage)
                _StorageMetrics(
                  a,
                  home.storageMeasurements,
                  home.reviewDriveScan,
                )
              else
                pair(
                  Text(
                    a.usage == null
                        ? a.quota != null && a.quota! >= 0
                              ? '${Allocation.format(a.quota)} ${a.unit} quota'
                              : 'Usage unavailable'
                        : '${Allocation.format(a.usage)}${left == null ? '' : ' of ${Allocation.format(a.quota)}'} ${a.unit} used',
                    style: small,
                  ),
                  ifStatus(
                    ratio == null
                        ? ''
                        : '${Allocation.format(ratio * 100)}% used',
                    muted,
                  ),
                ),
              if (action != null &&
                  [
                    a.localUsage,
                    if (!storage) a.totalUsage,
                    if (!storage) a.maxUsable,
                    a.totalAllocated,
                  ].any((n) => n != null))
                ExpansionTile(
                  key: PageStorageKey((
                    'usage-breakdown',
                    a.provider,
                    a.name,
                    a.type,
                  )),
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Usage breakdown'),
                  children: [
                    for (final e in {
                      'This workspace': a.localUsage,
                      if (!storage) 'Total reported usage': a.totalUsage,
                      if (!storage) 'Maximum usable': a.maxUsable,
                      'Allocated to children': a.totalAllocated,
                    }.entries)
                      if (e.value != null)
                        SettingDetail(
                          e.key,
                          '${Allocation.format(e.value)} ${a.unit}',
                        ),
                  ],
                ),
              ?action,
            ],
          ),
        ),
      ),
    );
  }

  Widget ifStatus(String label, Color color) => label.isEmpty
      ? const SizedBox.shrink()
      : Text(
          label,
          style: small.copyWith(color: color, fontWeight: FontWeight.w600),
        );
}
