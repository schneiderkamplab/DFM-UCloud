import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'telemetry_series.dart';

const gpuColors = [
  Color(0xff006cba),
  Color(0xffca6414),
  Color(0xff009377),
  Color(0xff794fc2),
  Color(0xffba376a),
  Color(0xff54792b),
  Color(0xffce3832),
  Color(0xff198aa9),
];

class TelemetryPlot extends CustomPainter {
  final Series times;
  final List<Series> lines;
  final double ceiling;
  final Color color;
  final int? highlight;
  final bool devices, band;
  TelemetryPlot(
    this.times,
    this.lines,
    this.color, {
    required this.ceiling,
    this.devices = false,
    this.band = false,
    this.highlight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()..color = const Color(0xffe6edf5);
    for (var i = 0; i <= 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final span = times.last - times.first;
    Offset point(Series line, int t) => Offset(
      span > 0 ? (times[t] - times.first) / span * size.width : size.width - 2,
      size.height * (1 - line[t] / ceiling),
    );
    // Fill each valid interval separately so missing data is never bridged.
    if (!devices) {
      final fill = Paint()..color = color.withValues(alpha: band ? 0.18 : .09);
      for (int i = 1; i < times.length; i++) {
        if (lines.any((l) => !l[i].isFinite || !l[i - 1].isFinite)) continue;
        final a = point(lines.first, i - 1), b = point(lines.first, i);
        canvas.drawPath(
          Path()..addPolygon([
            a,
            b,
            band ? point(lines.last, i) : Offset(b.dx, size.height),
            band ? point(lines.last, i - 1) : Offset(a.dx, size.height),
          ], true),
          fill,
        );
      }
    }
    for (final j in [
      for (int i = 0; i < lines.length; i++)
        if (i != highlight) i,
      ?highlight,
    ]) {
      final line = lines[j];
      final tint = devices ? gpuColors[j % gpuColors.length] : color;
      final dim = highlight != null && j != highlight;
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..strokeWidth = dim
            ? 1
            : devices && highlight == null
            ? 1.5
            : 2.2
        ..color = dim ? tint.withValues(alpha: .15) : tint;
      final path = Path();
      for (int i = 0; i < line.length; i++) {
        if (!line[i].isFinite) continue;
        final p = point(line, i);
        if (i == 0 || !line[i - 1].isFinite) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
        if (i == line.length - 1 || !line[i + 1].isFinite) {
          canvas.drawCircle(
            p,
            math.max(1, stroke.strokeWidth),
            Paint()..color = stroke.color,
          );
        }
      }
      canvas.drawPath(path, stroke);
    }
  }

  @override
  bool shouldRepaint(TelemetryPlot oldDelegate) => true;
}
