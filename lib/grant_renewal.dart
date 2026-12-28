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

Future<Json> _renewalBrief(Cloud api, String id, bool Function() live) async {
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
  final history = await _grantHistory(api, project, live, approvedOnly: true);
  check();
  final approved = rows(history['previousApplications']);
  if (approved.isEmpty) {
    return {
      'error': 'No approved application found for this workspace. Which grant provider should a new application use?',
    };
  }
  final previous = approved.first;
  final ids = (previous['giverIds'] as List).cast<String>();
  final matches = options.where((g) => ids.contains(g.id)).toList();
  if (matches.length != 1 || ids.length != 1) {
    return {
      'error': 'The previous grant does not identify a single eligible provider. Choose a provider in Apply for resources.',
    };
  }
  final giver = matches.single;
  final wallets = await api.list(
    'accounting/v2/browseWallets',
    project: project,
  );
  check();
  final amounts = <String, num>{};
  final starts = <DateTime>{};
  final now = DateTime.now().millisecondsSinceEpoch;
  for (final wallet in wallets) {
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
    final categories = giver.categories.where(
      (c) => giver.resourceKey(c) == key,
    );
    if (categories.length != 1 ||
        AccountingScale.from(categories.single).label != allocation.unit ||
        amounts.containsKey(key)) {
      return {
        'error':
            'Cannot uniquely match the current allocation for $key to ${giver.title}. Which resources should be renewed?',
      };
    }
    final expiries = <DateTime>{};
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
          expiries.add(_nextUtcDay(a['endDate']));
        }
      }
    }
    if (expiries.length != 1) {
      return {
        'error':
            'There is no single active expiry for $key. What date should the renewal start?',
      };
    }
    starts.add(expiries.single);
    amounts[key] = quota == quota.round() ? quota.round() : quota;
  }
  if (amounts.isEmpty || starts.length != 1) {
    return {
      'error': 'The active allocations have no common expiry. Which period and resources should the renewal cover?',
    };
  }
  final terms = _GrantTerms.forRequest(giver, amounts);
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
  final months = math.min(terms.maxMonths ?? duration, duration);
  return {
    'giver': giver.schema,
    'amounts': amounts,
    'start': start.toIso8601String(),
    'months': months,
    'previousApplications': [
      for (final a in approved)
        {
          for (final k in ['text', 'answers'])
            if (a[k] != null) k: a[k],
        },
    ],
    'historyLimited': history['historyLimited'],
  };
}
