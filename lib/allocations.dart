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

extension _AllocationPage on _HomeState {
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
    final provider = DropdownButtonFormField<String>(
      key: ValueKey(providerFilter),
      initialValue: providerFilter ?? '',
      isExpanded: true,
      style: strong.copyWith(fontSize: 13),
      decoration: const InputDecoration(
        isDense: true,
        border: OutlineInputBorder(),
        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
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
    return [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(workspaceStamp, style: small),
          if (scope == null || admin)
            FilledButton.tonalIcon(
              icon: const Icon(Icons.note_add_outlined, size: 17),
              label: const Text('Apply for resources'),
              onPressed: busy
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => GrantApplication(
                          api,
                          scope,
                          title,
                          () =>
                              mounted &&
                              project == scope &&
                              !api.closed &&
                              (scope == null ||
                                  ['PI', 'ADMIN'].contains(status['myRole'])),
                        ),
                      ),
                    ),
            ),
        ],
      ),
      const SizedBox(height: 8),
      if (scope != null && !admin)
        Text(
          status['myRole'] == null
              ? 'Application eligibility unavailable. Refresh project access.'
              : 'Only the project PI or administrators can apply for resources.',
          style: small,
        ),
      if (failed('Allocations'))
        OutlinedButton(
          onPressed: loading ? null : refreshWorkspace,
          child: const Text('Retry allocations'),
        )
      else if (balances.isEmpty) ...[
        if (!loading) const Text('No allocations in this workspace.'),
      ] else ...[
        LayoutBuilder(
          builder: (_, c) =>
              c.maxWidth < 320 ||
                  MediaQuery.textScalerOf(context).scale(13) > 16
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
                    SizedBox(width: width, child: _BalanceCard(a)),
                  ],
                ],
              );
            },
          ),
        const ExpansionTile(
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
  const _BalanceCard(this.a);
  @override
  Widget build(BuildContext context) {
    final ratio = a.free ? null : a.fraction;
    final left = a.free || a.unknown ? null : a.quota! - a.usage!;
    final color = left == null
        ? muted
        : left <= 0
        ? const Color(0xffaf3237)
        : a.nearLimit
        ? amber
        : sea;
    final status = left == null
        ? ''
        : left < 0
        ? 'Over limit'
        : left == 0
        ? 'At limit'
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
