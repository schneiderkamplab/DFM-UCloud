part of 'main.dart';

num? forecastUsage(Json group, int days, int periodMs) {
  final amount = group['periodUsage'];
  if (group['accountingModel'] != 'CONSUMPTION' ||
      amount is! num ||
      !amount.isFinite ||
      amount < 0 ||
      days <= 0 ||
      periodMs <= 0) {
    return null;
  }
  final value = amount * (Duration(days: days).inMilliseconds / periodMs);
  return value.isFinite ? value : null;
}

bool sameUsageScope(Json detail, Json report) {
  if (detail['accountingModel'] == null ||
      detail['accountingModel'] != report['accountingModel'] ||
      detail['unitAndFrequency'] == null ||
      !const DeepCollectionEquality().equals(
        detail['unitAndFrequency'],
        report['unitAndFrequency'],
      )) {
    return false;
  }
  Set<(String, String)> products(Json d) => {
    for (final p in rows(d['productsCovered']))
      if (p['provider'] is String && p['name'] is String)
        (p['provider'] as String, p['name'] as String),
  };
  final a = products(detail), b = products(report);
  return a.isNotEmpty &&
      a.length == rows(detail['productsCovered']).length &&
      b.length == rows(report['productsCovered']).length &&
      a.length == b.length &&
      a.containsAll(b);
}

extension _UsageCompare on _HomeState {
  Future<void> compareUsage(
    String? scope,
    Json group,
    Json detail,
    int start,
    int end, {
    Set<_UsageProduct> selected = const {},
  }) async {
    final source = api, user = api.user;
    bool active() =>
        mounted &&
        source == api &&
        !source.closed &&
        project == scope &&
        user == source.user;
    if (!active() || end <= start) return;
    final amount = usageFormatter(group), previous = start - (end - start);
    Future<Json?> read(String route, int from, int until) async {
      try {
        if (!active()) return null;
        return await source.request(
          route,
          project: scope,
          query: {'start': '$from', 'end': '$until'},
        );
      } catch (_) {
        return null;
      }
    }

    Future<Json?> previousReport() async {
      if (selected.isEmpty) {
        return read('accounting/v2/usage/retrieveOverview', previous, start);
      }
      try {
        if (!active()) return null;
        final result = await source.request(
          'accounting/v2/usage/detail',
          project: scope,
          body: {
            'start': previous,
            'end': start,
            'unitGroupKey': group['key'],
            'products': _productFilter(selected),
            'pinnedChildren': [],
          },
        );
        if (result['unitGroupKey'] != group['key'] ||
            !_coversProducts(result, selected) ||
            !sameUsageScope(detail, result)) {
          return null;
        }
        return result;
      } catch (_) {
        return null;
      }
    }

    final results = await Future.wait([
      previousReport(),
      read('accounting/v2/usage/retrieve', start, end),
    ]);
    if (!mounted || !active()) return;
    final earlier = rows(results.first?['unitGroups'])
        .where(
          (v) =>
              v['key'] == group['key'] &&
              sameUsageScope(detail, {
                ...v,
                'productsCovered': [
                  for (final p in rows(v['products'])) p['category'],
                ],
              }),
        )
        .singleOrNull;
    final old = rows(results.last?['reports'])
        .where((r) => sameUsageScope(detail, r))
        .singleOrNull;
    final now = detail['kpis']?['periodUsage'],
        prior = selected.isEmpty
            ? (earlier?['periodUsage'])
            : results.first?['kpis']?['periodUsage'];
    final model = detail['accountingModel'];
    final forecast = forecastUsage(
      {...group, 'accountingModel': model, 'periodUsage': now},
      30,
      end - start,
    );
    final current = detail['kpis']?['totalUsageAtEnd'],
        legacy = old?['kpis']?['totalUsageAtEnd'];
    await _details(context, 'Compare usage', {
      'Workspace': title,
      'Unit group': group['title'],
      if (selected.isNotEmpty) 'Products': selected.map(_usageLabel).join(', '),
      'Selected period': amount(now),
      'Previous equal interval · ${_dateLabel(previous)} to ${_dateLabel(start)}':
          amount(prior),
      if (prior is num && now is num) 'Change': amount(now - prior),
      if (forecast != null) 'Next 30 days at this rate': amount(forecast),
      if (forecast != null) 'Assumption': 'Steady consumption. Changes in quota, prices and activity are excluded.',
      'Closing total': amount(current),
      'Legacy closing total': amount(legacy),
      if (current is num && legacy is num)
        'Difference between reports': amount(current - legacy),
      if (old == null || earlier == null) 'Coverage': 'Only reports with the same product categories, units and accounting model can be compared.',
      if (old != null)
        for (final e in (old['subProjectHealth'] as Json? ?? {}).entries)
          'Subprojects · ${e.key}': e.value,
    });
  }
}
