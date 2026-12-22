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
  final List<List<double>> samples;
  const TelemetryCharts(this.samples, {super.key});

  @override
  State<TelemetryCharts> createState() => _TelemetryChartsState();
}

class _TelemetryChartsState extends State<TelemetryCharts> {
  final selected = <_Metric>{};

  @override
  Widget build(BuildContext context) {
    final samples = widget.samples;
    if (samples.isEmpty) return const SizedBox.shrink();
    final columns = samples.fold<int>(0, (n, row) => math.max(n, row.length));
    final series =
        <({String name, int index, _Metric type})>[
          (name: 'CPU', index: 1, type: _Metric.cpu),
          (name: 'Memory', index: 2, type: _Metric.memory),
          for (int i = 7; i < columns; i += 2) ...[
            (name: 'GPU ${(i - 7) ~/ 2 + 1}', index: i, type: _Metric.gpu),
            (
              name: 'GPU ${(i - 7) ~/ 2 + 1} memory',
              index: i + 1,
              type: _Metric.vram,
            ),
          ],
        ]..removeWhere(
          (s) => !samples.any(
            (row) => row.length > s.index && row[s.index].isFinite,
          ),
        );
    final available = series.map((s) => s.type).toSet();
    final active = selected.intersection(available);
    final visible = series
        .where((s) => active.isEmpty || active.contains(s.type))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            FilterChip(
              label: const Text('All'),
              selected: active.isEmpty,
              onSelected: (_) => setState(selected.clear),
            ),
            for (final type in available)
              FilterChip(
                label: Text(type.label),
                selected: active.contains(type),
                onSelected: (value) => setState(() {
                  selected.retainAll(available);
                  if (value) {
                    selected.add(type);
                  } else {
                    selected.remove(type);
                  }
                  if (selected.length == available.length) selected.clear();
                }),
              ),
          ],
        ),
        LayoutBuilder(
          builder: (_, c) {
            final width = c.maxWidth >= 550 && visible.length > 1
                ? (c.maxWidth - 12) / 2
                : c.maxWidth;
            return Wrap(
              spacing: 12,
              children: [
                for (final s in visible)
                  SizedBox(
                    key: ValueKey('chart-${s.index}'),
                    width: width,
                    child: switch (s.type) {
                      _Metric.memory ||
                      _Metric.vram => chart(s.name, s.index, 1073741824, 'GiB'),
                      _ => chart(s.name, s.index, 1, '%'),
                    },
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget chart(String name, int index, double scale, String unit) {
    final values = widget.samples
        .where((v) => v.length > index && v[index].isFinite)
        .map((v) => v[index] / scale)
        .toList();
    if (values.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: panel(
        Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  Text(name),
                  Text(
                    '${values.last.toStringAsFixed(2)} $unit',
                    style: const TextStyle(
                      color: sea,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 100,
                width: double.infinity,
                child: CustomPaint(painter: Trace(values)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class Trace extends CustomPainter {
  final List<double> data;
  Trace(this.data);
  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = mist
      ..strokeWidth = 1;
    for (int i = 0; i <= 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final max = data.fold<double>(1, math.max) * 1.1;
    final points = [
      for (int i = 0; i < data.length; i++)
        Offset(
          i * size.width / math.max(1, data.length - 1),
          size.height * (1 - data[i] / max),
        ),
    ];
    final path = Path()..addPolygon(points, false);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = sea,
    );
    canvas.drawCircle(points.last, 3, Paint()..color = sea);
  }

  @override
  bool shouldRepaint(Trace oldDelegate) => true;
}
