part of 'main.dart';

enum _Metric {
  cpu('CPU'),
  memory('Memory'),
  gpu('GPU usage'),
  vram('GPU memory');

  const _Metric(this.label);
  final String label;
}

class TelemetryCharts extends StatefulWidget {
  final List<Series> samples;
  final JobChoices? preferences;
  final bool simple;
  const TelemetryCharts(
    this.samples, {
    this.simple = false,
    this.preferences,
    super.key,
  });
  @override
  State<TelemetryCharts> createState() => _TelemetryChartsState();
}

class _TelemetryChartsState extends State<TelemetryCharts> {
  final selected = <_Metric>{};
  bool expanded = false, changed = false;
  int? focus;
  bool more = false;
  int minutes = 15;
  double? inspect;
  @override
  void initState() {
    super.initState();
    if (widget.preferences != null) restore();
  }

  Future<void> restore() async {
    try {
      final value = widget.preferences!.load(
        await SharedPreferences.getInstance(),
      );
      if (mounted && !changed && value != null) {
        final fields = value.split(',');
        setState(() {
          expanded = fields.contains('expanded');
          selected.addAll(_Metric.values.where((m) => fields.contains(m.name)));
          minutes = [
            1,
            5,
            15,
          ].firstWhere((m) => fields.contains('$m'), orElse: () => 15);
        });
      }
    } catch (_) {}
  }

  Future<void> toggle() async {
    setState(() {
      expanded = !expanded;
      focus = null;
      changed = true;
    });
    await remember();
  }

  Future<void> remember() async {
    changed = true;
    try {
      await widget.preferences?.save(
        await SharedPreferences.getInstance(),
        [
          expanded ? 'expanded' : 'summary',
          minutes,
          ...selected.map((m) => m.name),
        ].join(','),
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (widget.samples.isEmpty) return const SizedBox.shrink();
    final span = widget.samples.last.first - widget.samples.first.first;
    final data = TelemetrySeries(
      widget.samples
          .where((v) => widget.samples.last.first - v.first <= minutes * 60000)
          .toList(),
    );
    final at = inspect == null ? null : data.times.indexOf(inspect!);
    bool valid(Series s) => s.any((v) => v.isFinite);
    final available = <_Metric>{
      if (valid(data.cpu)) _Metric.cpu,
      if (valid(data.memory)) _Metric.memory,
      if (data.compute.any(valid)) _Metric.gpu,
      if (data.vram.any(valid)) _Metric.vram,
    };
    final active = selected.intersection(available);
    bool show(_Metric m) =>
        available.contains(m) && (active.isEmpty || active.contains(m));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.simple && active.isEmpty && !expanded)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => more = !more),
              icon: Icon(more ? Icons.expand_less : Icons.expand_more),
              label: Text(more ? 'Show less' : 'Show more · Chart controls'),
            ),
          ),
        if (!widget.simple || more || active.isNotEmpty || expanded) ...[
          if (span >= 60000)
            Wrap(
              spacing: 6,
              children: [
                for (final n in [1, 5, 15])
                  if (n == 1 || span > (n == 5 ? 60000 : 300000))
                    ChoiceChip(
                      label: Text('$n min'),
                      selected:
                          n ==
                          math.min(
                            minutes,
                            span <= 60000
                                ? 1
                                : span <= 300000
                                ? 5
                                : 15,
                          ),
                      onSelected: (_) {
                        setState(() {
                          minutes = n;
                          inspect = null;
                        });
                        remember();
                      },
                    ),
              ],
            ),
          if (at != null && at >= 0)
            TextButton.icon(
              onPressed: () => setState(() => inspect = null),
              icon: const Icon(Icons.close),
              label: Text(
                'Sample · ${DateTime.fromMillisecondsSinceEpoch(inspect!.round()).toLocal()}',
              ),
            ),
          Wrap(
            spacing: 6,
            children: [
              FilterChip(
                showCheckmark: true,
                labelStyle: small,
                padding: EdgeInsets.zero,
                labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                label: const Text('All'),
                selected: active.isEmpty,
                onSelected: (_) {
                  setState(selected.clear);
                  remember();
                },
              ),
              for (final type in available)
                FilterChip(
                  showCheckmark: true,
                  labelStyle: small,
                  padding: EdgeInsets.zero,
                  labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                  label: Text(type.label),
                  selected: active.contains(type),
                  onSelected: (v) {
                    setState(() {
                      selected.retainAll(available);
                      if (v) {
                        selected.add(type);
                      } else {
                        selected.remove(type);
                      }
                      if (selected.length == available.length) selected.clear();
                    });
                    remember();
                  },
                ),
            ],
          ),
        ],
        if (show(_Metric.gpu) || show(_Metric.vram))
          gpuPanel(data, show(_Metric.gpu), show(_Metric.vram)),
        const SizedBox(height: 10),
        pair([
          if (show(_Metric.cpu))
            panel(chart(data, 1, 'CPU', [data.cpu], chartPurple)),
          if (show(_Metric.memory))
            panel(chart(data, 2, 'System memory', [data.memory], blue)),
        ]),
      ],
    );
  }

  Widget pair(List<Widget> children) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (int i = 0; i < children.length; i++) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(child: children[i]),
      ],
    ],
  );
  Widget gpuPanel(TelemetrySeries d, bool compute, bool memory) {
    final multi = d.count > 1;
    final individual = multi && expanded;
    final chosen = individual && focus != null && focus! < d.count
        ? focus
        : null;
    final elapsed = Duration(
      milliseconds: (d.times.last - d.times.first).round(),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: panel(
        Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.memory, color: sea, size: 21),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      multi ? '${d.count} GPUs' : '1 GPU',
                      style: strong,
                    ),
                  ),
                  Text(
                    '${d.reporting}/${d.count} reporting',
                    style: small.copyWith(
                      color: d.reporting == d.count ? sea : amber,
                    ),
                  ),
                ],
              ),
              if (d.reporting < d.count)
                Text(
                  'Incomplete sample · Missing values shown as gaps',
                  style: TextStyle(color: amber, fontSize: 12),
                )
              else if (d.idle.isNotEmpty)
                Text(
                  '0% compute now · GPU ${d.idle.join(', ')}',
                  style: TextStyle(color: amber, fontSize: 12),
                ),
              if (multi)
                TextButton.icon(
                  onPressed: toggle,
                  icon: Icon(
                    individual ? Icons.expand_less : Icons.expand_more,
                  ),
                  label: Text(
                    individual ? 'Collapse to summary' : 'Expand per GPU',
                  ),
                ),
              if (individual)
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 4,
                  children: [
                    for (int i = 0; i < d.count; i++)
                      ChoiceChip(
                        avatar: CircleAvatar(
                          radius: 5,
                          backgroundColor: gpuColors[i % gpuColors.length],
                        ),
                        label: Text('GPU ${i + 1}', style: small),
                        showCheckmark: true,
                        selected: chosen == i,
                        onSelected: (v) => setState(() => focus = v ? i : null),
                        padding: EdgeInsets.zero,
                        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                      ),
                  ],
                ),
              if (individual)
                Text(
                  chosen == null
                      ? 'Select a GPU to highlight both charts'
                      : 'GPU ${chosen + 1} selected · Tap again to show all',
                  textAlign: TextAlign.center,
                  style: small,
                ),
              pair([
                if (compute)
                  chart(
                    d,
                    7,
                    chosen != null || !multi ? 'Compute' : 'Compute · min–max',
                    individual
                        ? d.compute
                        : multi
                        ? [d.minimum, d.maximum]
                        : [d.maximum],
                    sea,
                    devices: individual,
                    band: multi && !individual,
                    highlight: chosen,
                  ),
                if (memory)
                  chart(
                    d,
                    8,
                    chosen == null && multi
                        ? 'Total GPU memory used'
                        : 'GPU memory used',
                    individual ? d.vram : [d.total],
                    blue,
                    devices: individual,
                    highlight: chosen,
                  ),
              ]),
              if (elapsed.inSeconds > 0)
                Text(
                  'Last ${elapsed.inSeconds >= 60 ? formatMinutes(elapsed) : "${elapsed.inSeconds} s"} of samples',
                  textAlign: TextAlign.center,
                  style: small,
                ),
            ],
          ),
        ),
      ),
    );
  }

  String formatMinutes(Duration d) =>
      '${d.inMinutes} min ${d.inSeconds % 60} s';
  Widget chart(
    TelemetrySeries d,
    int index,
    String label,
    List<Series> series,
    Color color, {
    bool devices = false,
    bool band = false,
    int? highlight,
  }) {
    final percent = index == 1 || index == 7;
    final maximum = series
        .expand((s) => s)
        .where((v) => v.isFinite)
        .fold<double>(0, math.max);
    final ceiling = percent && maximum <= 100
        ? 100.0
        : math.max(1.0, (maximum * 1.08).ceilToDouble());
    final pos = inspect == null ? -1 : d.times.indexOf(inspect!);
    final t = pos < 0 ? d.times.length - 1 : pos;
    void point(double x, double width) {
      if (width <= 0) return;
      final timestamp =
          d.times.first +
          (d.times.last - d.times.first) * (x / width).clamp(0, 1);
      final nearest = d.times.reduce(
        (a, b) => (a - timestamp).abs() < (b - timestamp).abs() ? a : b,
      );
      if (nearest != inspect) setState(() => inspect = nearest);
    }

    final double value = highlight != null
        ? series[highlight][t]
        : switch (index) {
            7 => d.minimum[t],
            8 => d.total[t],
            _ => series.first[t],
          };
    String fmt(double v) =>
        v.toStringAsFixed(percent && v == v.roundToDouble() ? 0 : 2);
    final range = index == 7 && highlight == null && value != d.maximum[t];
    final reading = !value.isFinite
        ? '—'
        : '${fmt(value)}${range ? "–${fmt(d.maximum[t])}" : ""}${percent ? "%" : " GiB"}';
    return Padding(
      key: ValueKey('chart-$index'),
      padding: EdgeInsets.symmetric(
        vertical: 10,
        horizontal: index < 7 ? 12 : 4,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: MediaQuery.textScalerOf(context).scale(12) * 2.9,
            child: Text(
              label,
              style: small,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          FittedBox(
            alignment: Alignment.centerLeft,
            fit: BoxFit.scaleDown,
            child: Text(
              reading,
              style: strong.copyWith(
                fontSize: 19,
                color: highlight == null
                    ? color
                    : gpuColors[highlight % gpuColors.length],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${ceiling.toInt()} ${percent ? "%" : "GiB"}${devices ? " per GPU" : ""}',
            style: small,
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: index < 7 ? 55 : 100,
            child: Semantics(
              label: '$label · ${reading == "—" ? "no sample" : reading}',
              value: 'Sample ${t + 1} of ${d.times.length}',
              increasedValue: t + 1 < d.times.length
                  ? 'Sample ${t + 2} of ${d.times.length}'
                  : null,
              decreasedValue: t > 0 ? 'Sample $t of ${d.times.length}' : null,
              onIncrease: t + 1 < d.times.length
                  ? () => setState(() => inspect = d.times[t + 1])
                  : null,
              onDecrease: t > 0
                  ? () => setState(() => inspect = d.times[t - 1])
                  : null,
              child: LayoutBuilder(
                builder: (_, c) => MouseRegion(
                  cursor: SystemMouseCursors.precise,
                  onHover: (e) => point(e.localPosition.dx, c.maxWidth),
                  onExit: (_) => setState(() => inspect = null),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (e) => point(e.localPosition.dx, c.maxWidth),
                    onHorizontalDragUpdate: (e) =>
                        point(e.localPosition.dx, c.maxWidth),
                    child: CustomPaint(
                      painter: TelemetryPlot(
                        d.times,
                        series,
                        color,
                        cursor: pos < 0 ? null : t,
                        dark: Theme.of(context).brightness == Brightness.dark,
                        ceiling: ceiling,
                        devices: devices,
                        band: band,
                        highlight: highlight,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
