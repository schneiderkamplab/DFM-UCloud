/// Mirrors UCloud Accounting.explainUnitEx. Normalize before displaying or
/// sharing a balance. No assumption that the remainder is spendable.
class Allocation {
  final num? usage, quota;
  final String unit;
  Allocation._(this.usage, this.quota, this.unit);
  factory Allocation.from(Map<String, dynamic> wallet) {
    final category = wallet['paysFor'];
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
      final compute = category['productType'] == 'COMPUTE';
      factor *= period / (compute ? 60 : 1440);
      label = "${meta['name'] ?? label}-${compute ? 'hours' : 'days'}";
    }
    num? convert(dynamic v) =>
        v is num && v.isFinite ? (factor == 1 ? v : v * factor) : null;
    return Allocation._(
      convert(wallet['activeUsage'] ?? wallet['totalUsage']),
      convert(wallet['activeQuota'] ?? wallet['quota']),
      label,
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
