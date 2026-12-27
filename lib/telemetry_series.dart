import 'dart:math' as math;

typedef Series = List<double>;

/// Each sample belongs to one rank. Missing readings keep their position on
/// the time axis and invalidate just the corresponding aggregate.
class TelemetrySeries {
  static const gib = 1073741824.0;
  final List<Series> samples;
  late final Series times = [for (final row in samples) row.first];
  late final Series cpu = column(1), memory = column(2, scale: gib);
  late final int count = math.max(
    0,
    (samples.fold<int>(0, (n, row) => math.max(n, row.length)) - 7 + 1) ~/ 2,
  );
  late final compute = [
    for (var i = 0; i < count; i++) column(7 + i * 2, percent: true),
  ];
  late final vram = [
    for (var i = 0; i < count; i++) column(8 + i * 2, scale: gib),
  ];
  late final minimum = _aggregate(compute, math.min),
      maximum = _aggregate(compute, math.max),
      total = _aggregate(vram, (a, b) => a + b);

  TelemetrySeries(this.samples);
  Series column(int i, {double scale = 1, bool percent = false}) => [
    for (final row in samples)
      if (i < row.length &&
          row[i].isFinite &&
          row[i] >= 0 &&
          (!percent || row[i] <= 100))
        row[i] / scale
      else
        double.nan,
  ];
  Series _aggregate(
    List<Series> devices,
    double Function(double, double) combine,
  ) => [
    for (int t = 0; t < samples.length; t++)
      if (devices.isNotEmpty && devices.every((d) => d[t].isFinite))
        devices.map((d) => d[t]).reduce(combine)
      else
        double.nan,
  ];
  int get reporting => [
    for (int i = 0; i < count; i++)
      if (compute[i].last.isFinite && vram[i].last.isFinite) i,
  ].length;
  List<int> get idle => maximum.last >= 80
      ? [
          for (int i = 0; i < count; i++)
            if (compute[i].last == 0) i + 1,
        ]
      : [];
}
