part of 'main.dart';

/// The displayed provider name is never used as an API identifier.
String _giverLabel(Json source) {
  final id = source['id'] as String;
  final title = (source['title'] as String? ?? '').trim();
  if (title.isNotEmpty &&
      title != id &&
      !RegExp(r'^[a-f0-9-]{36}$', caseSensitive: false).hasMatch(title)) {
    return title;
  }
  final description = (source['description'] as String? ?? '').trim();
  final faculty = RegExp(
    r'primary affiliation is (.+?) at SDU\b',
    caseSensitive: false,
  ).firstMatch(description);
  if (faculty != null) return 'SDU · ${faculty[1]}';
  if (description.isNotEmpty) {
    if (description.toLowerCase().contains('deic type 1')) {
      return 'DeiC · Type 1';
    }
    return description.split('\n').first;
  }
  return 'Grant provider · ${id.split('-').first}';
}

/// Derive limits only from explicit terms in the current provider form.
class _GrantTerms {
  final int? maxMonths;
  final bool nationalCall;
  const _GrantTerms(this.maxMonths, this.nationalCall);

  factory _GrantTerms.forRequest(_GrantGiver giver, Map<String, num> amounts) {
    final text = [
      giver.description,
      for (final q in giver.fields) q['description'] ?? '',
    ].join(' ').toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final totals = <String, num>{};
    for (final c in giver.categories) {
      final amount = amounts[giver.resourceKey(c)] ?? 0;
      final unit = AccountingScale.from(c).label
          .toLowerCase()
          .replaceAll('core-hours', 'cpu-hours');
      totals[unit] = (totals[unit] ?? 0) + amount;
    }
    final clause = RegExp(
      r'large projects?\s*\(?(?:needing|requiring) more than ([^)]+)',
    ).firstMatch(text);
    if (clause == null) return const _GrantTerms(null, false);
    final limits = RegExp(r'([\d.,]+)\s*(cpu-hours|gpu-hours|gb|tb)\b')
        .allMatches(clause[1]!);
    final large = limits.any((m) {
      final limit = num.tryParse(
        m[1]!.replaceAll(RegExp(r'[.,](?=\d{3}\b)'), ''),
      );
      if (limit == null) return false;
      final unit = m[2]!;
      final amount = unit == 'tb'
          ? (totals['tb'] ?? 0) + (totals['gb'] ?? 0) / 1000
          : totals[unit] ?? 0;
      return amount > limit;
    });
    if (!large) return const _GrantTerms(null, false);
    final max = RegExp(
      r'large projects (?:have a maximum duration of|can be up to) (\d+) months',
    ).firstMatch(text);
    return _GrantTerms(
      max == null ? null : int.tryParse(max[1]!),
      text.contains('national deic call'),
    );
  }

  String get notice => [
    if (maxMonths != null) 'Large project · Maximum $maxMonths months.',
    if (nationalCall) 'Check the grant conditions below. Verify that the same application was submitted to the national DeiC call before submitting here.',
  ].join(' ');
}

DateTime _periodEnd(DateTime start, int months) {
  final last = DateTime.utc(start.year, start.month + months + 1, 0);
  return DateTime.utc(
    last.year,
    last.month,
    math.min(start.day, last.day),
  ).subtract(const Duration(days: 1));
}

DateTime _nextUtcDay(int end) {
  final d = DateTime.fromMillisecondsSinceEpoch(end, isUtc: true);
  final day = DateTime.utc(d.year, d.month, d.day);
  return d == day ? day : day.add(const Duration(days: 1));
}

Future<Json> _renewalBrief(
  Cloud api,
  String id,
  bool Function() live, {
  _ReportedExpiry? reported,
  Future<_RenewalPlan?> Function(List<Json>, List<Json>, List<_GrantGiver>)?
  plan,

  Future<String?> Function(String, Map<String, String>)? choose,
  Future<Map<String, num>?> Function(
    String,
    List<_GrantGiver>,
    num,
    AccountingScale,
  )?
  divide,
}) async {
  final comparison = choose != null;
  final project = projectScope(id);
  final account = api.user;
  void check() {
    if (!live() || api.closed || account != api.user) {
      throw Problem('Access expired.');
    }
  }

  check();
  final options = await _grantOptions(api, project, agent: true);
  check();
  final history = await _grantHistory(
    api,
    project,
    live,
    approvedOnly: true,
    interactive: plan != null,
  );
  check();
  final approved = rows(history['previousApplications']);
  if (approved.isEmpty) {
    return {
      'error': comparison
          ? 'No approved application was found for this workspace. Start a new application to select a grant provider.'
          : 'No approved application found for this workspace. Which grant provider should a new application use?',
    };
  }
  final wallets = await api.list(
    'accounting/v2/browseWallets',
    project: project,
  );
  check();
  if (reported != null) {
    final exact = wallets
        .where(
          (wallet) =>
              wallet['paysFor'] is Json &&
              _usageProduct(wallet['paysFor']) == reported.product,
        )
        .singleOrNull;
    if (exact == null || !reported.matches(exact)) {
      throw Problem(
        'The allocation or expiry changed. Refresh the usage report before preparing a renewal.',
      );
    }
  }
  final identified = approved.where((g) => g['id'] != null).toList();
  _RenewalPlan? selectedPlan;
  if (plan != null && identified.isNotEmpty) {
    selectedPlan = await plan(identified, wallets, options);
    check();
    if (selectedPlan == null) return {'cancelled': true};
  }
  final previous = selectedPlan?.grant ?? approved.first;
  final selectedLines = <String, List<_RenewalLine>>{};
  if (selectedPlan != null) {
    for (final l in selectedPlan.lines) {
      (selectedLines[l.key] ??= []).add(l);
    }
  }
  for (final entry in selectedLines.entries) {
    final unit = AccountingScale.from(entry.value.first.category);
    if (entry.value.any((line) {
      final other = AccountingScale.from(line.category);
      return unit.label != other.label || unit.factor != other.factor;
    })) {
      throw Problem(
        'Selected periods for ${entry.key} use different accounting units. Renew them separately.',
      );
    }
  }
  final inputs = selectedPlan == null
      ? wallets
      : [
          for (final entry in selectedLines.entries)
            {
              'paysFor': entry.value.first.category,
              'activeQuota': entry.value.fold<num>(0, (n, l) => n + l.raw),
            },
        ];
  final ids = (previous['giverIds'] as List).cast<String>();
  final matches = selectedPlan == null
      ? options.where((g) => ids.contains(g.id)).toList()
      : options;
  if (matches.isEmpty ||
      (selectedPlan == null && matches.length != ids.length) ||
      (!comparison && ids.length != 1)) {
    return {
      'error': 'The previous grant does not identify a single eligible provider. Choose a provider in Apply for resources.',
    };
  }
  final byResource = <String, Map<_GrantGiver, num>>{};
  final periods = <String, DateTime>{};
  final comparisonRows = <Json>[];
  final amounts = <String, num>{};
  final starts = <DateTime>{};
  final now = DateTime.now().millisecondsSinceEpoch;
  for (final wallet in inputs) {
    if (reported != null &&
        (wallet['paysFor'] is! Json ||
            _usageProduct(wallet['paysFor']) != reported.product)) {
      continue;
    }
    final allocation = Allocation.from(wallet);
    final quota = allocation.quota;
    if (allocation.free || quota == 0) continue;
    if (quota == null || quota < 0) {
      return {
        'error':
            'Cannot verify the active quota for ${allocation.name}. Check Allocations before drafting.',
      };
    }
    final key = '${allocation.provider}/${allocation.name}';
    final owners = rows(previous['priorRequests'])
        .where((r) => r['key'] == key)
        .map((r) => r['giver'])
        .toSet();
    final unit = AccountingScale.from(wallet['paysFor']);
    final eligible = matches
        .where((g) => _supportsRenewal(g, key, unit))
        .toList();
    final preferred = eligible
        .where((g) => owners.isEmpty || owners.contains(g.id))
        .toList();
    final replacement = selectedPlan != null && preferred.isEmpty;
    final possible = replacement ? eligible : preferred;
    var selected = possible.singleOrNull;
    if ((possible.length > 1 || replacement && possible.isNotEmpty) &&
        choose != null) {
      final choice = await choose(
        replacement ? 'Choose a new funder for $key' : 'Renew $key through',
        {
          for (final g in possible) g.id: g.title,
          if (possible.length > 1 && divide != null)
            '': 'Split quota between funders',
        },
      );
      check();
      if (choice == null) return {'cancelled': true};
      if (choice.isEmpty && divide != null) {
        final split = await divide(key, possible, quota, unit);
        check();
        if (split == null) return {'cancelled': true};
        byResource[key] = {
          for (final g in possible)
            if (split.containsKey(g.id)) g: split[g.id]!,
        };
        selected = byResource[key]!.keys.first;
      } else {
        selected = possible.singleWhere((g) => g.id == choice);
      }
    }
    if (selected == null) {
      return {
        'error':
            'No matching funder for $key. Review the current resource providers.',
      };
    }
    final giver = selected;
    byResource[key] ??= {selected: quota};
    if (amounts.containsKey(key)) {
      return {
        'error':
            'Cannot uniquely match the current allocation for $key to ${giver.title}. Choose resources manually in a new application.',
      };
    }
    final expiries = <DateTime>{if (selectedPlan != null) selectedPlan.start};
    for (final group in rows(wallet['allocationGroups'])) {
      for (final a in rows(group['group']?['allocations'])) {
        if (a['retired'] == true || a['quota'] == 0) continue;
        if ((a['startDate'] ?? 0) > now) {
          return {
            'error':
                '$key already has a future allocation. Check the renewal period before drafting.',
          };
        }
        if (a['endDate'] is int && a['endDate'] > now) {
          if (a['grantedIn'] != null &&
              previous['id'] != null &&
              a['grantedIn'].toString() != previous['id']) {
            return {
              'error': 'Active funding belongs to another application. Choose an application in Prepare renewal.',
            };
          }
          expiries.add(_nextUtcDay(a['endDate']));
        }
      }
    }
    if (expiries.length != 1 && comparison) {
      return {
        'error':
            'The funding periods for $key are missing application identifiers. Choose the amounts and dates manually in a new application.',
      };
    }
    if (expiries.length != 1) {
      return {
        'error':
            'There is no single active expiry for $key. What date should the renewal start?',
      };
    }
    starts.add(expiries.single);
    periods[key] = expiries.single;
    amounts[key] = quota == quota.round() ? quota.round() : quota;
    if (comparison) {
      final line = selectedLines[key]?.first;
      final total = line == null ? quota : line.workspaceQuota;
      final used = line == null ? allocation.usage : line.usage;
      for (final share in byResource[key]!.entries) {
        final old = rows(previous['priorRequests'])
            .where((r) => r['key'] == key && r['giver'] == share.key.id)
            .singleOrNull;
        comparisonRows.add({
          'key': key,
          'unit': unit.label,
          'provider': share.key.title,
          'prior': old == null ? null : old['raw'] * unit.factor,
          'proposed': share.value,
          'quota': total,
          'used': used,
          'remaining': total == null || used == null ? null : total - used,
        });
      }
    }
  }
  if (starts.length > 1 && choose != null) {
    final choice = await choose('Renew resources starting', {
      for (final d in starts.toList()..sort())
        d.toIso8601String():
            '${d.toIso8601String().substring(0, 10)} UTC\n${periods.keys.where((k) => periods[k] == d).join(', ')}',
    });
    check();
    if (choice == null) return {'cancelled': true};
    starts.removeWhere((d) => d.toIso8601String() != choice);
    amounts.removeWhere((k, v) => !starts.contains(periods[k]));
    comparisonRows.removeWhere((r) => !amounts.containsKey(r['key']));
  }
  if (amounts.isEmpty || starts.length != 1) {
    return {
      'error': comparison
          ? 'No eligible resources were found. Choose a period and resources in a new application.'
          : 'The active allocations have no common expiry. Which period and resources should the renewal cover?',
    };
  }
  final groups = {
    for (final g in matches)
      g: {
        for (final k in amounts.keys)
          if (byResource[k]!.containsKey(g)) k: byResource[k]![g]!,
      },
  }..removeWhere((g, v) => v.isEmpty);
  final giver = groups.keys.first;
  final start = starts.single;
  final prior = previous['period'];
  var duration = 6;
  if (prior?['start'] is int && prior?['end'] is int) {
    final from = DateTime.fromMillisecondsSinceEpoch(
      prior['start'],
      isUtc: true,
    );
    final until = _nextUtcDay(prior['end']);
    final months = (until.year - from.year) * 12 + until.month - from.month;
    if (months >= 1 && months <= 24 && from.day == until.day) duration = months;
  }
  var months = duration;
  for (final g in groups.entries) {
    final terms = _GrantTerms.forRequest(g.key, g.value);
    months = math.min(terms.maxMonths ?? months, months);
  }
  return {
    if (comparison) ...{
      'comparison': comparisonRows,
      if (selectedPlan != null) ...{
        'sourceId': previous['id'],
        'periods': [
          for (final l in selectedPlan.lines)
            {
              'key': l.key,
              'end': l.end,
              'requested': l.requested,
              'raw': l.raw,
            },
        ],
      },
      'groups': [
        for (final g in groups.entries)
          {'giver': g.key.schema, 'amounts': g.value},
      ],
    },
    'giver': giver.schema,
    'amounts': amounts,
    'start': start.toIso8601String(),
    'months': months,
    'previousApplications': [
      for (final a in selectedPlan == null ? approved : [previous])
        {
          for (final k in ['text', 'answers'])
            if (a[k] != null) k: a[k],
        },
    ],
    'historyLimited': history['historyLimited'],
  };
}

extension _DirectRenewal on _HomeState {
  Future<void> startRenewal(
    String? scope, {
    _ReportedExpiry? reported,
    String? applicationId,
  }) async {
    final source = api, workspace = title;
    bool valid() =>
        mounted && source == api && !source.closed && project == scope;
    if (busy || !valid()) return;
    updateHome(() => busy = true);
    try {
      final brief = await _renewalBrief(
        source,
        scope ?? personalId,
        valid,
        reported: reported,
        plan: (grants, wallets, options) async {
          if (!mounted || !valid()) return null;
          final sources = {
            for (final grant in grants)
              grant: _creditsFor(grant, wallets, options, reported),
          };
          if (reported != null) {
            sources.removeWhere((_, lines) => lines.isEmpty);
          }
          if (sources.isEmpty ||
              applicationId != null &&
                  !sources.keys.any((g) => g['id'] == applicationId)) {
            throw Problem(
              'No approved application matches the selected funding period. Check the workspace and funding periods.',
            );
          }
          return showDialog<_RenewalPlan>(
            context: context,
            barrierDismissible: false,
            builder: (_) =>
                _RenewalWizard(workspace, sources, options, applicationId),
          );
        },
        divide: (key, eligible, quota, scale) =>
            _divideQuota(context, key, eligible, quota, scale),
        choose: (label, options) async {
          if (!mounted || !valid()) return null;
          return showDialog<String>(
            context: context,
            builder: (c) => SimpleDialog(
              title: Text(label),
              children: [
                for (final e in options.entries)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(c, e.key),
                    child: Text(e.value),
                  ),
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          );
        },
      );
      if (!mounted || !valid()) return;
      if (brief['cancelled'] == true) return;
      if (brief['error'] != null) throw Problem(brief['error']);
      updateHome(() => busy = false);
      await Navigator.push<Object?>(
        context,
        MaterialPageRoute(
          builder: (_) =>
              GrantApplication(source, scope, workspace, valid, renewal: brief),
        ),
      );
    } catch (e) {
      if (!mounted || !valid()) return;
      final create = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: const Text('Could not prepare renewal'),
          content: Text(message(e)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Apply for resources'),
            ),
          ],
        ),
      );
      if (mounted && valid() && create == true) {
        updateHome(() => busy = false);
        applyForResources(scope);
      }
    } finally {
      if (mounted && busy) updateHome(() => busy = false);
    }
  }
}

Widget renewalSummary(Json basis) {
  final previous = rows(basis['previousApplications']).first;
  return ExpansionTile(
    title: const Text('Compare renewal with current usage'),
    subtitle: Text(
      basis['sourceId'] == null
          ? 'Prefilled using active quotas. Review the new dates and write updated answers.'
          : 'Application #${basis["sourceId"]} · Selected periods only. Usage and remaining balances cover the whole workspace.',
    ),
    children: [
      for (final r in rows(basis['comparison']))
        ListTile(
          title: Text('${r["key"]} · ${r["unit"]} · ${r["provider"]}'),
          subtitle: Text(
            [
              for (final e in const {
                'prior': 'Previously requested',
                'proposed': 'Proposed for funder',
                'quota': 'Active quota (workspace)',
                'used': 'Used',
                'remaining': 'Remaining',
              }.entries)
                '${e.value} · ${r[e.key] == null ? "Unavailable" : Allocation.format(r[e.key])}',
            ].join('\n'),
          ),
        ),
      if (previous['text'] != null || rows(previous['answers']).isNotEmpty)
        ExpansionTile(
          title: const Text('Selected application · excerpts'),
          children: [
            if (previous['text'] != null) SelectableText(previous['text']),
            for (final a in rows(previous['answers']))
              ListTile(
                title: Text(a['question'] ?? 'Answer'),
                subtitle: SelectableText(a['answer']),
              ),
          ],
        ),
    ],
  );
}
