part of 'main.dart';

class _GpuSnapshot extends StatelessWidget {
  final ChatResult result;
  const _GpuSnapshot(this.result);

  Widget metric(
    BuildContext context,
    String label,
    String unit,
    Json? stats,
    Series? times,
    Series? readings,
    Color color,
  ) {
    final last = stats?['last'];
    final valid = readings?.where((n) => n.isFinite).toList() ?? [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Text(
          '$label · ${last == null ? "No readings" : "${Allocation.format(last)} $unit"}',
          style: strong,
        ),
        if (times != null && readings != null && valid.length > 1)
          SizedBox(
            height: 54,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: CustomPaint(
                painter: TelemetryPlot(
                  times,
                  [readings],
                  color,
                  ceiling: unit == '%'
                      ? 100
                      : math.max(.01, valid.reduce(math.max)),
                  dark: Theme.of(context).brightness == Brightness.dark,
                ),
              ),
            ),
          ),
        if (last != null)
          Text(
            'Range ${Allocation.format(stats?["min"])}–${Allocation.format(stats?["max"])} $unit · mean ${Allocation.format(stats?["mean"])} $unit',
            style: small,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ranks = rows(result.data['ranks']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Job #${result.data["jobId"]} · sampled during the last hour',
          style: strong,
        ),
        if (!ranks.any((r) => rows(r['devices']).isNotEmpty))
          const Text(
            'No GPU samples. Open job telemetry to collect readings, then ask again.',
          ),
        for (final rank in ranks)
          for (final gpu in rows(rank['devices']))
            Builder(
              builder: (context) {
                final series = result.charts[rank['rank']];
                final index = (gpu['gpu'] as int) - 1;
                final available =
                    series != null && index >= 0 && index < series.count;
                final panels = [
                  metric(
                    context,
                    'Compute',
                    '%',
                    gpu['computePercent'],
                    series?.times,
                    available ? series.compute[index] : null,
                    blue,
                  ),
                  metric(
                    context,
                    'Memory',
                    'GiB',
                    gpu['memoryGiB'],
                    series?.times,
                    available ? series.vram[index] : null,
                    Colors.teal,
                  ),
                ];
                return Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: panel(
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Rank ${rank["rank"]} · GPU ${gpu["gpu"]} · ${rank["samples"]} samples',
                            style: small,
                          ),
                          LayoutBuilder(
                            builder: (_, c) => c.maxWidth < 440
                                ? Column(children: panels)
                                : Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(child: panels.first),
                                      const SizedBox(width: 16),
                                      Expanded(child: panels.last),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
      ],
    );
  }
}
