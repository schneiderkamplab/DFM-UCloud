part of 'main.dart';

extension _LegacyReport on _HomeState {
  Future<void> legacyReport(Json report, String? scope) async {
    final account = api, user = api.user;
    final k = report['kpis'], health = report['subProjectHealth'];
    final amount = usageFormatter(report);
    final series = report['usageOverTime'];
    final start = report['start'], end = report['end'];
    if (!mounted || scope != project || account.closed) return;
    await _details(
      context,
      report['title'],
      {
        'Workspace': title,
        'Report': 'Legacy · ${_dateLabel(start)} – ${_dateLabel(end)}',
        'Products': rows(report['productsCovered'])
            .map(_usageProduct)
            .whereType<_UsageProduct>()
            .map(_usageLabel)
            .join(', '),
        'Accounting': report['accountingModel'],
        for (final entry in const {
          'activeQuota': 'Active quota',
          'quota': 'Quota',
          'maxUsable': 'Maximum usable',
          'localUsage': 'Local usage',
          'totalUsage': 'Total usage',
          'totalAllocated': 'Allocated to children',
        }.entries)
          '${entry.value} · start → end':
              '${amount(k?['${entry.key}AtStart'])} → ${amount(k?['${entry.key}AtEnd'])}',
        if (k?['nextMeaningfulExpiration'] != null)
          'Next expiration': _dateLabel(k['nextMeaningfulExpiration']),
        if (health != null)
          'Subprojects': _describe([
            for (final e in const {
              'subProjectCount': 'total',
              'ok': 'healthy',
              'underUtilized': 'underused',
              'atRisk': 'at risk',
              'idle': 'idle',
            }.entries)
              if (health[e.key] != null) '${health[e.key]} ${e.value}',
          ]),
      },
      actions: [
        _action('Export CSV', Icons.file_download_outlined, () async {
          if (!mounted ||
              api != account ||
              account.closed ||
              user != account.user ||
              scope != project) {
            return;
          }
          try {
            await _exportBytes(
              context,
              usageCsv(title, report, start, end, report),
              'usage-legacy-$start-$end.csv',
            );
          } catch (e) {
            if (mounted) notice(context, message(e));
          }
        }),
        for (final e in const {
          'absolute': 'Usage and utilization',
          'delta': 'Changes by workspace',
          'childrenAbsolute': 'Subproject usage',
        }.entries)
          if (rows(series?[e.key]).isNotEmpty)
            ExpansionTile(
              title: Text(e.value),
              children: [
                for (final point in rows(series[e.key]).reversed)
                  ListTile(
                    title: Text(
                      _describe([
                        _dateLabel(point['timestamp']),
                        point['child'],
                      ]),
                    ),
                    subtitle: Text(
                      _describe([
                        amount(point[e.key == 'delta' ? 'change' : 'usage']),
                        if (point['utilizationPercent100'] is num)
                          '${Allocation.format(point['utilizationPercent100'])}% utilized',
                      ]),
                    ),
                  ),
              ],
            ),
      ],
    );
  }
}
