part of 'main.dart';

typedef _UsageProduct = ({String name, String provider});

_UsageProduct? _usageProduct(Json item) {
  final name = item['name'], provider = item['provider'];
  if (name is! String ||
      provider is! String ||
      name.isEmpty ||
      provider.isEmpty) {
    return null;
  }
  return (name: name, provider: provider);
}

String _usageLabel(_UsageProduct product) =>
    '${product.provider}/${product.name}';

List<Json> _productFilter(Iterable<_UsageProduct> selected) => [
  for (final p in selected) {'provider': p.provider, 'name': p.name},
];

bool _coversProducts(Json report, Set<_UsageProduct> selected) {
  final products = rows(report['productsCovered']);
  return products.length == selected.length &&
      products.map(_usageProduct).toSet().containsAll(selected);
}

Future<Set<_UsageProduct>?> _chooseUsageProducts(
  BuildContext context,
  Set<_UsageProduct> products,
) {
  final selected = products.toSet();
  return showDialog<Set<_UsageProduct>>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, update) => AlertDialog(
        title: const Text('Products in this report'),
        scrollable: true,
        content: SizedBox(
          width: 430,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CheckboxListTile(
                tristate: true,
                title: const Text('All products'),
                value: selected.isEmpty
                    ? false
                    : selected.length == products.length
                    ? true
                    : null,
                onChanged: (_) => update(() {
                  if (selected.length == products.length) {
                    selected.clear();
                  } else {
                    selected.addAll(products);
                  }
                }),
              ),
              for (final p in products)
                CheckboxListTile(
                  value: selected.contains(p),
                  title: Text(p.name),
                  subtitle: Text(p.provider),
                  onChanged: (v) => update(() {
                    if (v == true) {
                      selected.add(p);
                    } else {
                      selected.remove(p);
                    }
                  }),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: selected.isEmpty || selected.length == products.length
                ? null
                : () => Navigator.pop(c, selected),
            child: Text('Show selected (${selected.length})'),
          ),
        ],
      ),
    ),
  );
}

/// Only offer a scoped renewal when the report unambiguously identifies a
/// single expiring wallet. The grant editor will read the live wallet again.
class _ReportedExpiry {
  final _UsageProduct product;
  final int when;
  final num before;
  final Json category;
  const _ReportedExpiry(this.product, this.when, this.before, this.category);

  static _ReportedExpiry? from(Json detail) {
    final category = rows(detail['productsCovered']).singleOrNull;
    final drop = detail['kpis']?['nextQuotaDrop'];
    if (category == null || drop is! Json) return null;
    final product = _usageProduct(category),
        when = drop['timestamp'],
        before = drop['quotaBefore'];
    if (product == null ||
        when is! int ||
        when <= DateTime.now().millisecondsSinceEpoch ||
        before is! num ||
        !before.isFinite ||
        before <= 0 ||
        drop['quotaAfter'] != 0) {
      return null;
    }
    return _ReportedExpiry(product, when, before, category);
  }

  bool matches(Json wallet) {
    final cat = wallet['paysFor'];
    if (cat is! Json ||
        _usageProduct(cat) != product ||
        wallet['activeQuota'] != before ||
        Allocation.from(wallet).nextExpiry?.millisecondsSinceEpoch != when) {
      return false;
    }
    return ['accountingFrequency', 'accountingUnit', 'productType'].every(
      (k) =>
          category[k] != null &&
          const DeepCollectionEquality().equals(category[k], cat[k]),
    );
  }
}

String? _dropSummary(dynamic drop, String Function(dynamic) amount) {
  if (drop is! Json) return null;
  final before = drop['quotaBefore'], after = drop['quotaAfter'];
  if (before is! num || after is! num || before <= after || after < 0) {
    return null;
  }
  return _describe([
    'Quota falls by ${amount(before - after)}',
    _dateLabel(drop['timestamp']),
    '${amount(before)} → ${amount(after)}',
    if (after == 0) 'No quota left at that point',
    if (drop['wouldExceed'] == true) 'Usage above the new quota',
  ]);
}

/// Estimates are in the report's accounting units. A capacity peak is not
/// consumption and projecting it as a daily spend would be misleading.
Map<String, String> usageOutlook(
  Json detail,
  int start,
  int end,
  String Function(dynamic) amount,
) {
  final k = detail['kpis'];
  if (k is! Json || start >= end) return {};
  num? read(String key) {
    final value = k[key];
    return value is num && value.isFinite && value >= 0 ? value : null;
  }

  final quota = read('activeQuotaAtEnd'), used = read('activeUsageAtEnd');
  if (quota == null || used == null) return {};
  final result = <String, String>{
    if (quota > 0)
      'Utilization at period end': '${Allocation.format(100 * used / quota)}%',
    if (used > quota) 'Above active quota': amount(used - quota),
  };
  if (detail['accountingModel'] != 'CONSUMPTION') return result;
  final total = read('quotaAtEnd'), retired = read('retiredUsageAtEnd');
  if (total != null && retired != null && total >= quota) {
    result['Expired unused quota'] = amount(
      math.max(0, total - quota - retired),
    );
  }
  final usable = read('maxUsableAtEnd'), usage = read('periodUsage');
  if (usable == null || usage == null) return result;
  final balance = math.max(0, math.min(quota - used, usable));
  final rate = usage / math.max(1, (end - start) / Duration.millisecondsPerDay);
  result['Usable balance'] = amount(balance);
  result['Average daily spend'] = amount(rate);
  if (rate > 0 && (balance / rate).isFinite) {
    result['Time to use balance'] =
        '${(balance / rate).floor()} full days at this rate, ignoring quota changes';
  }
  final expires = k['nextMeaningfulExpiration'];
  if (expires is int && expires > end) {
    final days = (expires - end) / Duration.millisecondsPerDay;
    final remaining = math.max(0, balance - rate * days);
    final drop = k['nextQuotaDrop'];
    if (drop is Json &&
        drop['timestamp'] == expires &&
        drop['quotaBefore'] == quota &&
        drop['quotaAfter'] == 0) {
      result['Estimated unused at expiry'] = amount(remaining);
    } else {
      result['Estimated balance just before expiry'] = amount(remaining);
    }
  }
  result['Projection basis'] = 'Steady spending from the end of the selected period. New credits, price changes and future activity can change this estimate.';
  return result;
}
