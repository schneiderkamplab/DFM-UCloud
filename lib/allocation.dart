/// Mirrors UCloud Accounting.explainUnitEx. Normalize before displaying or
/// sharing a balance. No assumption that the remainder is spendable.
class Allocation {
  final num? usage, quota;
  final String unit;
  final String name, provider, type;
  final DateTime? nextExpiry;
  final bool free;
  Allocation._(
    this.usage,
    this.quota,
    this.unit,
    this.name,
    this.provider,
    this.type,
    this.free,
    this.nextExpiry,
  );
  bool get nearLimit => !free && (fraction ?? 0) >= .9;
  bool get unknown => !free && (usage == null || quota == null || quota! < 0);
  double get priority =>
      free || unknown ? -1 : fraction ?? (usage! > 0 ? double.infinity : 0);

  factory Allocation.from(Map<String, dynamic> wallet) {
    final category = wallet['paysFor'];
    final scale = AccountingScale.from(category);
    final factor = scale.factor;
    num? convert(dynamic v) =>
        v is num && v.isFinite ? (factor == 1 ? v : v * factor) : null;
    final now = DateTime.now().millisecondsSinceEpoch;
    final expiries = <int>[
      for (final entry in wallet['allocationGroups'] as List? ?? const [])
        for (final a in entry['group']?['allocations'] as List? ?? const [])
          if (a['endDate'] is int &&
              a['endDate'] > now &&
              (a['startDate'] ?? 0) <= now)
            a['endDate'],
    ]..sort();
    return Allocation._(
      convert(wallet['activeUsage'] ?? wallet['totalUsage']),
      convert(wallet['activeQuota'] ?? wallet['quota']),
      scale.label,
      category?['name'] ?? 'Unnamed resource',
      category?['provider'] ?? 'Unknown provider',
      category?['productType'] ?? '',
      category?['freeToUse'] == true,
      expiries.isEmpty
          ? null
          : DateTime.fromMillisecondsSinceEpoch(expiries.first),
    );
  }
  double? get fraction =>
      usage == null || quota == null || quota! <= 0 ? null : usage! / quota!;
  String get description => '${format(usage)} / ${format(quota)} $unit';
  static String format(num? n) {
    if (n == null) return '—';
    if (n != 0 && n.abs() < 0.01) return n.toStringAsPrecision(2);
    final parts = n.toStringAsFixed(2).split('.');
    final whole = parts.first.replaceAllMapped(
      RegExp(r'\d(?=(\d{3})+$)'),
      (m) => '${m[0]} ',
    );
    final decimal = parts.length == 2
        ? parts.last.replaceFirst(RegExp(r'0+$'), '')
        : '';
    return decimal.isEmpty ? whole : '$whole.$decimal';
  }
}

class AccountingScale {
  final String label;
  final double factor;
  const AccountingScale._(this.label, this.factor);
  factory AccountingScale.from(Map<String, dynamic>? category) {
    final meta = category?['accountingUnit'];
    final period = switch (category?['accountingFrequency']) {
      'PERIODIC_MINUTE' => 1,
      'PERIODIC_HOUR' => 60,
      'PERIODIC_DAY' => 1440,
      _ => 0,
    };
    String label = meta?['namePlural'] ?? meta?['name'] ?? 'raw units';
    double factor = meta?['floatingPoint'] == true ? 0.000001 : 1;
    if (period > 0 && meta?['displayFrequencySuffix'] == true) {
      final compute = category?['productType'] == 'COMPUTE';
      factor *= period / (compute ? 60 : 1440);
      label = "${meta['name'] ?? label}-${compute ? 'hours' : 'days'}";
    }

    return AccountingScale._(label, factor);
  }
  int toRaw(double amount) {
    final raw = amount * (1 / factor);
    if (!raw.isFinite || raw <= 0 || raw > 9007199254740991) {
      throw const FormatException();
    }
    final value = const {'credit', 'credits'}.contains(label.toLowerCase())
        ? raw.round()
        : raw.ceil();
    if (value == 0) throw const FormatException();
    return value;
  }
}

/// Only estimate when the catalogue supplies a price and billing period.
String launchImpact(
  Map<String, dynamic> product,
  int nodes,
  int seconds,
  Allocation? wallet,
) {
  final category = product['category'];
  if (category['freeToUse'] == true || wallet?.free == true) {
    return 'Free to use';
  }
  final cost = estimatedCost(product, nodes, seconds);
  final estimate = cost == null
      ? null
      : 'Est. ${Allocation.format(cost)} ${AccountingScale.from(category).label}';
  final balance = wallet == null || wallet.unknown
      ? 'Balance unavailable'
      : '${Allocation.format(wallet.quota! - wallet.usage!)} ${wallet.unit} remaining';
  return '${estimate ?? "Cost unavailable"} · $balance';
}

num? estimatedCost(Map<String, dynamic> product, int nodes, int seconds) {
  final category = product['category'];
  if (category['freeToUse'] == true) return 0;
  final price = product['price'];
  final fraction = product['fraction'];
  final numerator = fraction?['numerator'] ?? 1,
      denominator = fraction?['denominator'] ?? 1;
  final period = switch (category['accountingFrequency']) {
    'PERIODIC_MINUTE' => 60,
    'PERIODIC_HOUR' => 3600,
    'PERIODIC_DAY' => 86400,
    'ONCE' => 0,
    _ => null,
  };

  if (price is num &&
      price >= 0 &&
      period != null &&
      category['accountingUnit'] != null &&
      numerator is num &&
      denominator is num &&
      numerator > 0 &&
      denominator > 0) {
    final scale = AccountingScale.from(category);
    final cost =
        nodes *
        price *
        scale.factor *
        (period == 0 ? 1 : seconds / period) *
        numerator /
        denominator;
    if (cost.isFinite) return cost;
  }
  return null;
}
