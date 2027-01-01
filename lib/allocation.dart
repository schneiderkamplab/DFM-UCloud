/// Mirrors UCloud Accounting.explainUnitEx. Normalize before displaying or
/// sharing a balance. No assumption that the remainder is spendable.
class Allocation {
  final num? usage, quota;
  final num? localUsage, totalUsage, maxUsable, totalAllocated;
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
    this.localUsage,
    this.totalUsage,
    this.maxUsable,
    this.totalAllocated,
  );
  num? get bytesPerUnit => const {
    'B': 1,
    'bytes': 1,
    'MB': 1e6,
    'GB': 1e9,
    'TB': 1e12,
    'MiB': 1048576,
    'GiB': 1073741824,
    'TiB': 1099511627776,
  }[unit];
  // The provider may restrict spend below the apparent quota remainder.
  // Never interpret GB-days, credits or compute units as bytes.
  int? get availableBytes {
    final scale = bytesPerUnit;
    if (type != 'STORAGE' || free || scale == null) return null;
    final limits = [
      if (!unknown && usage! >= 0) quota! - usage!,
      if (maxUsable != null && maxUsable! >= 0) maxUsable!,
    ];
    if (limits.isEmpty) return null;
    final remaining = limits.reduce((a, b) => a < b ? a : b) * scale;
    return !remaining.isFinite
        ? null
        : remaining <= 0
        ? 0
        : remaining.floor();
  }

  // Storage wallet usage passed up to a parent may stop at quota.
  // Keep the original charged value for accounting and availability checks.
  num? get reportedUsage =>
      type == 'STORAGE' ? totalUsage ?? localUsage : usage;
  num? get displayedUsage => reportedUsage ?? usage;
  double? get displayedFraction =>
      displayedUsage == null || quota == null || quota! <= 0
      ? null
      : displayedUsage! / quota!;

  bool get nearLimit => !free && (displayedFraction ?? 0) >= .9;
  bool get unknown => !free && (usage == null || quota == null || quota! < 0);
  double get priority => free || unknown
      ? -1
      : displayedFraction ?? (usage! > 0 ? double.infinity : 0);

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
          if (a['retired'] != true &&
              a['quota'] != 0 &&
              a['endDate'] is int &&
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
      convert(wallet['localUsage']),
      convert(wallet['totalUsage']),
      convert(wallet['maxUsable']),
      convert(wallet['totalAllocated']),
    );
  }
  double? get fraction =>
      usage == null || quota == null || quota! <= 0 ? null : usage! / quota!;
  String get description => '${format(usage)} / ${format(quota)} $unit';
  static String decimal = '.';
  static String format(num? n) => _format(n).replaceFirst('.', decimal);
  static String _format(num? n) {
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
      'PERIODIC_SECOND' => 1 / 60,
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

bool sameLaunchTerms(Map<String, dynamic> before, Map<String, dynamic> after) {
  for (final field in [
    'price',
    'cpu',
    'gpu',
    'memoryInGigs',
    'cpuModel',
    'gpuModel',
    'memoryModel',
  ]) {
    if (before[field] != after[field]) return false;
  }
  for (final field in ['numerator', 'denominator']) {
    if (before['fraction']?[field] != after['fraction']?[field]) return false;
  }
  final a = before['category'], b = after['category'];
  for (final field in ['freeToUse', 'accountingFrequency', 'accountingModel']) {
    if (a[field] != b[field]) return false;
  }
  for (final field in [
    'name',
    'namePlural',
    'floatingPoint',
    'displayFrequencySuffix',
  ]) {
    if (a['accountingUnit']?[field] != b['accountingUnit']?[field]) {
      return false;
    }
  }
  return true;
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
  final expiry = wallet?.nextExpiry;
  final warn =
      expiry != null &&
          !expiry.isAfter(DateTime.now().add(Duration(seconds: seconds)))
      ? ' · An allocation expires by ${expiry.toLocal().toString().substring(0, 16)} during the requested runtime if started now.'
      : '';
  return '${estimate ?? "Cost unavailable"} · $balance$warn';
}

num? estimatedCost(Map<String, dynamic> product, int nodes, int seconds) {
  final category = product['category'];
  if (category['freeToUse'] == true) return 0;
  final price = product['price'];
  final fraction = product['fraction'];
  final numerator = fraction?['numerator'] ?? 1,
      denominator = fraction?['denominator'] ?? 1;
  final period = switch (category['accountingFrequency']) {
    'PERIODIC_SECOND' => 1,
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
