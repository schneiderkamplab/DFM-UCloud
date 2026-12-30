part of 'main.dart';

typedef _RenewalLine = ({
  String key,
  Json category,
  num raw,
  int? end,
  bool requested,
  bool upcoming,
  num? workspaceQuota,
  num? usage,
});
typedef _RenewalPlan = ({Json grant, List<_RenewalLine> lines, DateTime start});

bool _supportsRenewal(_GrantGiver g, String key, AccountingScale unit) {
  final category = g.categories
      .where((c) => g.resourceKey(c) == key)
      .singleOrNull;
  if (category == null) return false;
  final other = AccountingScale.from(category);
  return other.label == unit.label && other.factor == unit.factor;
}

String _dayLabel(DateTime day) => day.toIso8601String().substring(0, 10);

/// One row per credited period. Never assign a workspace aggregate to an
/// individual grant. Historical requests are opt-in when credits are absent.
List<_RenewalLine> _creditsFor(
  Json grant,
  List<Json> wallets,
  List<_GrantGiver> options,
  _ReportedExpiry? reported,
) {
  final entries = <_RenewalLine>[];
  final now = DateTime.now().millisecondsSinceEpoch;
  final id = grant['id'];
  final linked = <String>{};
  for (final wallet in wallets) {
    final category = wallet['paysFor'];
    if (category is! Json || category['freeToUse'] == true) continue;
    if (reported != null && _usageProduct(category) != reported.product) {
      continue;
    }
    final key = '${category["provider"]}/${category["name"]}';
    for (final source in rows(wallet['allocationGroups'])) {
      for (final a in rows(source['group']?['allocations'])) {
        if (id == null || a['grantedIn']?.toString() != id) continue;
        final raw = a['quota'], end = a['endDate'], start = a['startDate'];
        if (raw is! num ||
            !raw.isFinite ||
            raw <= 0 ||
            a['retired'] == true ||
            a['activated'] == false ||
            end is int && end <= now) {
          continue;
        }
        if (reported != null && end != reported.when) continue;
        linked.add(key);
        final allocation = Allocation.from(wallet);
        entries.add((
          key: key,
          category: category,
          raw: raw,
          end: end is int ? end : null,
          requested: false,
          upcoming: start is int && start > now,
          workspaceQuota: allocation.quota,
          usage: allocation.usage,
        ));
      }
    }
  }
  if (reported == null) {
    for (final request in rows(grant['priorRequests'])) {
      final key = request['key'], raw = request['raw'];
      if (linked.contains(key) || raw is! num || !raw.isFinite || raw <= 0) {
        continue;
      }
      final giver = options.where((g) => g.id == request['giver']).singleOrNull;
      if (giver == null) continue;
      final category = giver.categories
          .where((c) => giver.resourceKey(c) == key)
          .singleOrNull;
      if (category == null) continue;
      final end = request['end'] ?? grant['period']?['end'];
      entries.add((
        key: key,
        category: category,
        raw: raw,
        end: end is int ? end : null,
        requested: true,
        upcoming: false,
        workspaceQuota: null,
        usage: null,
      ));
    }
  }
  return entries;
}

class _RenewalWizard extends StatefulWidget {
  const _RenewalWizard(
    this.workspace,
    this.sources,
    this.options,
    this.initial,
  );
  final String workspace;
  final Map<Json, List<_RenewalLine>> sources;
  final List<_GrantGiver> options;
  final String? initial;
  @override
  State<_RenewalWizard> createState() => _RenewalWizardState();
}

class _RenewalWizardState extends State<_RenewalWizard> {
  Json? grant;
  int step = 0;
  String search = "";
  final selected = <int>{};
  List<_RenewalLine> get lines => widget.sources[grant] ?? [];
  List<_RenewalLine> get included => [for (final i in selected) lines[i]];
  DateTime? start;
  final today = DateTime.now().toUtc();
  DateTime get earliest => DateTime.utc(today.year, today.month, today.day);
  List<DateTime> get dates =>
      (<DateTime>{
          for (final l in included)
            if (l.end != null) _nextUtcDay(l.end!),
        }..removeWhere((d) => d.isBefore(earliest) || d.year > 9997)).toList()
        ..sort();
  @override
  void initState() {
    super.initState();
    if (widget.initial != null) {
      final g = widget.sources.keys
          .where((v) => v['id'] == widget.initial)
          .singleOrNull;
      if (g != null) selectGrant(g);
    }
  }

  bool supported(_RenewalLine l) {
    final scale = AccountingScale.from(l.category);
    return widget.options.any((g) => _supportsRenewal(g, l.key, scale));
  }

  List<Json> get applications {
    final matches = widget.sources.keys.where((g) {
      final text = [
        g['id'],
        _grantPeriod(g['period']),
        ...widget.sources[g]!.map((l) => l.key),
      ].join(' ').toLowerCase();
      return text.contains(search.trim().toLowerCase().replaceFirst('#', ''));
    });
    bool active(Json g) =>
        widget.sources[g]!.any((l) => !l.upcoming && !l.requested);
    return [...matches.where(active), ...matches.where((g) => !active(g))];
  }

  void selectGrant(Json g) {
    grant = g;
    step = 1;
    start = null;
    selected.clear();
    for (final (i, l) in lines.indexed) {
      if (!l.requested && !l.upcoming && supported(l)) selected.add(i);
    }
  }

  String amount(_RenewalLine l) {
    final scale = AccountingScale.from(l.category);
    return '${Allocation.format(l.raw * scale.factor)} ${scale.label}';
  }

  String expiry(_RenewalLine l) => l.end == null
      ? 'No expiry reported'
      : 'Ends ${_dayLabel(DateTime.fromMillisecondsSinceEpoch(l.end!, isUtc: true))} UTC';
  Future<void> calendar() async {
    final choice = await showDatePicker(
      context: context,
      helpText: 'Renewal start (UTC)',
      firstDate: earliest,
      lastDate: DateTime(9997, 12, 31),
      initialDate: start ?? dates.firstOrNull ?? earliest,
    );
    if (mounted && choice != null) {
      setState(
        () => start = DateTime.utc(choice.year, choice.month, choice.day),
      );
    }
  }

  Widget application(Json g) {
    final credits = widget.sources[g]!;
    final names = widget.options
        .where((v) => (g['giverIds'] as List).contains(v.id))
        .map((v) => v.title);
    final count = credits.where((l) => !l.requested && !l.upcoming).length;
    return Card(
      child: ListTile(
        title: Text('Application #${g["id"]}'),
        subtitle: Text(
          [
            if (names.isNotEmpty) names.join(' · '),
            _grantPeriod(g['period']),
            if (count > 0)
              '$count active funding ${count == 1 ? "period" : "periods"}'
            else
              'No active credit linked',
            ...credits.map(
              (l) =>
                  '${l.key} · ${amount(l)}${l.requested ? " requested" : ""}',
            ),
          ].where((v) => v.isNotEmpty).join('\n'),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => setState(() => selectGrant(g)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final choices = dates;
    final filtered = applications;
    final labels = [
      'Choose an application',
      'Review resources',
      'Choose a start date',
    ];
    return AlertDialog(
      key: ValueKey(step),
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      scrollable: true,
      title: Text(labels[step]),
      content: SizedBox(
        width: 530,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${widget.workspace} · Step ${step + 1} of 3${grant != null && step > 0 ? " · Application #${grant!['id']}" : ""}',
              style: strong,
            ),
            const SizedBox(height: 10),
            LinearProgressIndicator(value: (step + 1) / 3),
            const SizedBox(height: 14),
            if (step == 0) ...[
              const Text(
                'Choose the approved application to renew. Each application has its own amounts and funding periods.',
              ),
              if (widget.sources.length > 4)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: TextFormField(
                    initialValue: search,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      labelText: 'Application number, date or resource',
                    ),
                    onChanged: (v) => setState(() => search = v),
                  ),
                ),
              if (filtered.isEmpty)
                const SettingNotice(
                  'No matching applications. Try another number or resource.',
                ),
              for (final g in filtered) application(g),
            ] else if (step == 1) ...[
              const Text(
                'Select the funding periods to renew. You can edit the amounts and answers in the draft.',
              ),
              if (lines.isEmpty)
                const SettingNotice(
                  'No usable amounts found for this application. Choose another application or start a new one.',
                ),
              for (final (i, l) in lines.indexed)
                Card(
                  child: CheckboxListTile(
                    value: selected.contains(i),
                    onChanged: !supported(l)
                        ? null
                        : (v) => setState(() {
                            start = null;
                            if (v == true) {
                              selected.add(i);
                            } else {
                              selected.remove(i);
                            }
                          }),
                    title: Text(l.key),
                    subtitle: Text(
                      [
                        '${amount(l)} · ${expiry(l)}',
                        if (l.requested)
                          'Previous request only · No active credit linked'
                        else if (l.upcoming)
                          'Upcoming funding'
                        else
                          'Credited to this application',
                        if (!supported(l)) 'Unavailable in current grant forms',
                      ].join('\n'),
                    ),
                  ),
                ),
            ] else ...[
              const Text(
                'One start date applies to all selected resources. Suggested dates follow the funding periods in UTC.',
              ),
              for (final l in included)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.key),
                  subtitle: Text('${amount(l)} · ${expiry(l)}'),
                ),
              if (choices.isEmpty)
                const SettingNotice(
                  'No upcoming expiry to use. Choose a custom start date.',
                ),
              for (final d in choices)
                OutlinedButton.icon(
                  onPressed: () => setState(() => start = d),
                  icon: Icon(
                    start == d
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                  ),
                  label: Text('${_dayLabel(d)} UTC'),
                ),
              OutlinedButton.icon(
                onPressed: calendar,
                icon: const Icon(Icons.calendar_month),
                label: const Text('Custom start date'),
              ),
              if (start != null) ...[
                Text('Start · ${_dayLabel(start!)} UTC', style: strong),
                if (choices.any((d) => d.isAfter(start!)))
                  const SettingNotice(
                    'This date overlaps a selected funding period.',
                    warning: true,
                  ),
                if (choices.any((d) => d.isBefore(start!)))
                  const SettingNotice(
                    'There is a gap after a selected funding period.',
                    warning: true,
                  ),
              ],
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        if (step > 0)
          OutlinedButton(
            onPressed: () => setState(() => step--),
            child: const Text('Back'),
          ),
        if (step == 1)
          FilledButton(
            onPressed: selected.isEmpty
                ? null
                : () => setState(() {
                    step++;
                    if (start == null &&
                        choices.length == 1 &&
                        included.every((l) => l.end != null)) {
                      start = choices.single;
                    }
                  }),
            child: const Text('Choose date'),
          ),
        if (step == 2)
          FilledButton(
            onPressed: start == null
                ? null
                : () => Navigator.pop(context, (
                    grant: grant!,
                    lines: included,
                    start: start!,
                  )),
            child: const Text('Open draft'),
          ),
      ],
    );
  }
}
