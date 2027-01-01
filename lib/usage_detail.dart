part of 'main.dart';

extension _ReportDetails on _HomeState {
  Widget productsCatalog([Allocation? filter]) {
    final scope = project;
    return _Directory(
      'products',
      () async {
        final items = await api.list('products/v2/browse', project: scope);
        return filter == null
            ? items
            : items
                  .where(
                    (p) =>
                        p['category']?['name'] == filter.name &&
                        p['category']?['provider'] == filter.provider,
                  )
                  .toList();
      },
      (p) => _describe([
        p['name'],
        p['category']?['name'],
        p['category']?['provider'],
        p['category']?['productType'],
        p['description'],
      ]),
      (p, _) {
        final cat = p['category'],
            scale = AccountingScale.from(cat),
            rate = productRate(p);
        final balance = balances
            .where(
              (a) => a.provider == cat['provider'] && a.name == cat['name'],
            )
            .singleOrNull;
        final hour = cat['productType'] == 'COMPUTE'
            ? estimatedCost(p, 1, 3600)
            : null;
        return _entry(
          Icons.sell_outlined,
          p['name'],
          _describe([cat['provider'], cat['name'], rate]),
          open: () => _details(
            context,
            p['name'],
            {
              'Provider': cat['provider'],
              'Type': cat['productType'],
              'Category': cat['name'],
              'Description': p['description'],
              'Rate': rate,
              if (hour != null)
                'Estimated for one node-hour':
                    '${Allocation.format(hour)} ${scale.label}',
              'CPU': p['cpu'],
              'GPU': p['gpu'],
              'Memory (GB)': p['memoryInGigs'],
              'Model': p['gpuModel'] ?? p['cpuModel'],
            },
            actions: [if (balance != null) _BalanceCard(balance, this)],
          ),
        );
      },
    );
  }

  Future<void> usageDetail(
    Json group,
    String? scope,
    int start,
    int end, {
    Set<_UsageProduct> selected = const {},
  }) async {
    final account = api, user = api.user;
    bool valid() =>
        mounted &&
        project == scope &&
        account == api &&
        !account.closed &&
        account.user == user;
    if (!valid()) return;
    try {
      final detail = await account.request(
        'accounting/v2/usage/detail',
        project: scope,
        body: {
          'start': start,
          'end': end,
          'unitGroupKey': group['key'],
          'products': _productFilter(selected),
          'pinnedChildren': [],
        },
      );
      if (!mounted || !valid()) return;
      if (detail['unitGroupKey'] != group['key'] ||
          selected.isNotEmpty && !_coversProducts(detail, selected) ||
          detail['unitAndFrequency'] != null &&
              !const DeepCollectionEquality().equals(
                detail['unitAndFrequency'],
                group['unitAndFrequency'],
              )) {
        throw Problem('Unexpected report. Refresh and retry.');
      }
      final k = detail['kpis'],
          jobs = detail['jobBreakdown'],
          ai = detail['inferenceBreakdown'];
      final amount = usageFormatter(group);
      final priced = pricedModels(ai);
      final products = rows(detail['productsCovered'])
          .map(_usageProduct)
          .whereType<_UsageProduct>()
          .toSet();
      final expiry = _ReportedExpiry.from(detail);
      final drop = _dropSummary(k?['nextQuotaDrop'], amount);
      final outlook = usageOutlook(
        detail,
        start,
        math.min(end, DateTime.now().millisecondsSinceEpoch),
        amount,
      );
      await _details(
        context,
        group['title'],
        {
          if (products.isNotEmpty)
            'Products': products.map(_usageLabel).join(', '),
          'Quota change': ?drop,
          'Period': _describe([_dateLabel(start), _dateLabel(end)]),
          'Period usage': amount(k?['periodUsage']),
          'Local': amount(k?['periodLocalUsage']),
          'Subprojects': amount(k?['periodChildrenUsage']),
          'Total at end': amount(k?['totalUsageAtEnd']),
          'Active quota': amount(k?['activeQuotaAtEnd']),
          if (k?['activeUsageAtEnd'] != null)
            'Active usage': amount(k['activeUsageAtEnd']),
          if (k?['retiredUsageAtEnd'] != null)
            'Retired usage': amount(k['retiredUsageAtEnd']),
          if (k?['maxUsableAtEnd'] != null)
            'Maximum usable': amount(k['maxUsableAtEnd']),
          if (k?['avgUsage'] != null) 'Average usage': amount(k['avgUsage']),
          if (k?['activeAllocatedAtEnd'] != null)
            'Active allocations to children': amount(k['activeAllocatedAtEnd']),
          'Next expiration': _dateLabel(k?['nextMeaningfulExpiration']),
          if (k?['upstreamCapped'] == true)
            'Limit': 'Capped by parent allocation',
        },
        actions: [
          if (expiry != null && (scope == null || canManageMembers))
            _action(
              'Renew ${_usageLabel(expiry.product)}',
              Icons.event_repeat,
              () {
                if (!valid()) return;
                Navigator.pop(context);
                startRenewal(scope, reported: expiry);
              },
            ),
          if (outlook.isNotEmpty)
            ExpansionTile(
              title: const Text('Balance and outlook'),
              subtitle: Text(
                _describe([
                  outlook['Utilization at period end'],
                  outlook['Estimated unused at expiry'] == null
                      ? null
                      : '${outlook["Estimated unused at expiry"]} could expire unused',
                ]),
              ),
              children: [
                for (final e in outlook.entries)
                  ListTile(title: Text(e.key), subtitle: Text(e.value)),
              ],
            ),
          if (products.length > 1 && selected.isEmpty)
            _action('Filter products', Icons.filter_alt_outlined, () async {
              final subset = await _chooseUsageProducts(context, products);
              if (subset != null && valid()) {
                await usageDetail(group, scope, start, end, selected: subset);
              }
            }),
          _action('Compare periods and forecast', Icons.compare_arrows, () {
            if (valid()) {
              compareUsage(
                scope,
                group,
                detail,
                start,
                end,
                selected: selected,
              );
            }
          }),
          if (rows(detail['children']).isNotEmpty)
            ExpansionTile(
              title: const Text('Workspace and subprojects'),
              children: [
                for (final child in rows(detail['children']))
                  ListTile(
                    title: Text(
                      child['isLocal'] == true
                          ? title
                          : child['child'] ?? 'Unknown project',
                    ),
                    subtitle: Text(
                      _describe([
                        'Period ${amount(child["periodUsage"])}',
                        'Active ${amount(child["activeUsage"])} / ${amount(child["activeQuotaKnown"] == false ? null : child["activeQuota"])}',
                        if (child['nextExpiration'] != null)
                          'Expires ${_dateLabel(child["nextExpiration"])}',
                      ]),
                    ),
                  ),
              ],
            ),
          _action('Export CSV', Icons.file_download_outlined, () async {
            if (!mounted || !valid()) return;
            try {
              await _exportBytes(
                context,
                usageCsv(title, group, start, end, detail),
                'usage-$start-$end.csv',
              );
            } catch (e) {
              if (mounted) notice(context, message(e));
            }
          }),
          _action('Ask Assistant', Icons.chat_outlined, () {
            if (!valid()) return;
            Navigator.pop(context);
            openChat(
              draft:
                  'Explain usage for $title · ${group["title"]} from ${_dateLabel(start)} to ${_dateLabel(end)}. Period usage ${amount(k?["periodUsage"])}, active quota ${amount(k?["activeQuotaAtEnd"])}. ${_describe([products.map(_usageLabel).join(', '), drop])}',
            );
          }),
          if (jobs?['available'] == true) ...[
            Text('Jobs by application', style: strong),
            for (final app in rows(jobs['applications']))
              ListTile(
                title: Text(app['application']),
                subtitle: Text(
                  _describe([
                    '${Allocation.format(app["estimatedHours"])} estimated hours',
                    for (final key in [
                      'completed',
                      'failed',
                      'expired',
                      'active',
                    ])
                      if (app["outcomes"]?[key] != null)
                        '${app["outcomes"][key]} $key',
                  ]),
                ),
              ),
            if (rows(jobs['timeline']).isNotEmpty)
              ExpansionTile(
                title: const Text('Applications and machines over time'),
                children: [
                  for (final bucket in rows(jobs['timeline']).reversed)
                    for (final slice in rows(bucket['bySlice']))
                      ListTile(
                        title: Text(
                          _describe([
                            slice['application'],
                            slice['productKey'],
                          ]),
                        ),
                        subtitle: Text(
                          _describe([
                            _dateLabel(bucket['timestamp']),
                            if (slice['requestedHours'] is num)
                              '${Allocation.format(slice['requestedHours'])} h requested',
                            if (slice['estimatedHours'] is num)
                              '${Allocation.format(slice['estimatedHours'])} h estimated',
                            for (final k in [
                              'completed',
                              'failed',
                              'expired',
                              'active',
                            ])
                              if (slice['outcomes']?[k] != null)
                                '${slice['outcomes'][k]} $k',
                          ]),
                        ),
                      ),
                ],
              ),
            Text('Jobs by machine', style: strong),
            for (final p in rows(jobs['products']))
              ExpansionTile(
                title: Text(_describe([p['provider'], p['product']])),
                subtitle: Text(
                  '${p["jobs"]} jobs · ${Allocation.format(p["requestedHours"])} h requested · ${Allocation.format(p["estimatedHours"])} h estimated',
                ),
                children: [
                  Text(
                    (p['queueSamples'] ?? 0) == 0
                        ? 'No queue samples'
                        : '${p["queueSamples"]} waits (seconds) · average ${Allocation.format(p["avgQueueSeconds"])} · median ${Allocation.format(p["p50QueueSeconds"])} · p90 ${Allocation.format(p["p90QueueSeconds"])} · maximum ${Allocation.format(p["maxQueueSeconds"])}',
                  ),
                ],
              ),
          ],
          if (ai?['available'] == true) ...[
            Text('Inference by model', style: strong),
            if (ai['coFundedWorkspaceCount'] != null)
              Text('Co-funded workspaces · ${ai["coFundedWorkspaceCount"]}'),
            if (ai['hasVideoEstimate'] == true)
              const Text('Video charges include estimates.'),
            if (rows(ai['timeline']).isNotEmpty)
              ExpansionTile(
                title: const Text('Estimated charges over time'),
                children: [
                  for (final bucket in rows(ai['timeline']).reversed)
                    for (final item in rows(bucket['byModel']))
                      ListTile(
                        title: Text(
                          _describe([
                            _dateLabel(bucket['timestamp']),
                            item['model'],
                          ]),
                        ),
                        subtitle: Text(
                          _describe([
                            if (!priced.contains(item['model']))
                              'No price available'
                            else
                              for (final part in chargeFields)
                                if (item['estimatedCost']?[part] != null)
                                  '${part == "cachedInput" ? "cached input" : part} · ${amount(item["estimatedCost"][part])}',
                          ]),
                        ),
                      ),
                ],
              ),
            if (ai['hasUnpricedModels'] == true)
              const SettingNotice(
                'Some models have no price. Cost estimates are incomplete.',
              ),
            for (final m in rows(ai['models']))
              ExpansionTile(
                title: Text(m['title'] ?? m['model']),
                subtitle: Text(
                  m['priced'] == true
                      ? 'Estimated ${amount(m["estimatedCost"])}'
                      : 'No price available',
                ),
                children: [
                  Text(
                    _describe([
                      for (final key in ['input', 'cachedInput', 'output'])
                        if (m['tokens']?[key] != null)
                          '${m["tokens"][key]} ${key == "cachedInput" ? "cached input" : key} tokens',
                      if (m['imagePixels'] != null)
                        '${m["imagePixels"]} pixels',
                      if (m['imageCount'] != null) '${m["imageCount"]} images',
                      if (m['audioMilliseconds'] != null)
                        '${m["audioMilliseconds"]} ms audio',
                      if (m['videoSeconds'] != null)
                        '${m["videoSeconds"]} s video',
                    ]),
                  ),
                ],
              ),
          ],
          for (final e in rows(detail['events']))
            ListTile(
              title: Text(_describe([_dateLabel(e['timestamp']), e['type']])),
              subtitle: Text(amount(e['quotaDelta'])),
            ),
          if (rows(detail['dailyActivity']).isNotEmpty)
            ExpansionTile(
              title: const Text('Daily activity'),
              children: [
                for (final day in rows(detail['dailyActivity']).reversed)
                  ListTile(
                    title: Text(_dateLabel(day['timestamp'])),
                    subtitle: Text('Change · ${amount(day['usageChange'])}'),
                  ),
              ],
            ),
          if (rows(detail['timeline']).isNotEmpty)
            ExpansionTile(
              title: const Text('Usage over time'),
              children: [
                for (final p in rows(detail['timeline']).reversed)
                  ListTile(
                    title: Text(_dateLabel(p['timestamp'])),
                    subtitle: Text(
                      '${amount(p["activeUsage"])} / ${amount(p["activeQuota"])} · peak ${amount(p["peakUsage"])}',
                    ),
                  ),
              ],
            ),
        ],
      );
    } catch (e) {
      if (mounted && valid()) notice(context, message(e));
    }
  }
}

String Function(dynamic) usageFormatter(Json group) {
  final unit = group['unitAndFrequency'];
  final scale = AccountingScale.from({
    'accountingUnit': unit?['unit'],
    'accountingFrequency': unit?['frequency'],
    'productType': group['productType'],
  });
  return (v) => v is num
      ? '${Allocation.format(v * scale.factor)} ${scale.label}'
      : 'Unavailable';
}
