part of 'main.dart';

Map<String, num>? quotaSplit(
  Map<String, String> input,
  num quota,
  AccountingScale scale,
) {
  final amounts = <String, num>{};
  var total = 0;
  try {
    for (final e in input.entries) {
      final value = e.value.trim().replaceAll(',', '.');
      if (value.isEmpty) continue;
      final n = num.parse(value);
      if (n == 0) continue;
      final raw = scale.toRaw(n.toDouble());
      if ((raw * scale.factor - n).abs() > 1e-8) return null;
      total += raw;
      amounts[e.key] = n;
    }
    if (amounts.length < 2 || total != scale.toRaw(quota.toDouble())) {
      return null;
    }
    return amounts;
  } on FormatException {
    return null;
  }
}

Future<Map<String, num>?> _divideQuota(
  BuildContext context,
  String key,
  List<_GrantGiver> choices,
  num quota,
  AccountingScale unit,
) async {
  final inputs = <String, String>{};
  return showDialog<Map<String, num>>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, update) {
        final result = quotaSplit(inputs, quota, unit);
        return AlertDialog(
          scrollable: true,
          title: Text('Divide $key'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Allocate ${Allocation.format(quota)} ${unit.label} across at least two funders. Leave unused funders blank.',
              ),
              for (final g in choices)
                TextField(
                  decoration: InputDecoration(
                    labelText: g.title,
                    suffixText: unit.label,
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (v) => update(() => inputs[g.id] = v),
                ),
              if (inputs.isNotEmpty && result == null)
                const Text(
                  'Use positive amounts that add up to the quota in supported units.',
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: result == null ? null : () => Navigator.pop(c, result),
              child: const Text('Use split'),
            ),
          ],
        );
      },
    ),
  );
}
