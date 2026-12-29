import 'allocation.dart';
import 'cloud.dart';
import 'telemetry_series.dart';

/// Bounded, per-login observations. Retain numeric metrics only, never terminal output.
class Observations {
  static final _cache = Expando<Observations>();
  static Observations of(Cloud api) => _cache[api] ??= Observations();
  final _ranks = <(String?, String, int), List<Series>>{};
  final _balances =
      <(String?, String, String, String), List<(DateTime, num, num)>>{};
  void capture(String? project, String job, int rank, List<Series> samples) {
    if (samples.isEmpty) return;
    final key = (project, job, rank);
    final history = _ranks.remove(key) ?? [];
    final last = history.lastOrNull?.first ?? -1;
    history.addAll(samples.where((v) => v.first > last));
    history.removeWhere((s) => s.first < history.last.first - 3600000);
    if (history.length > 4000) history.removeRange(0, history.length - 4000);
    _ranks[key] = history;
    if (_ranks.length > 16) _ranks.remove(_ranks.keys.first);
  }

  List<Series> history(String? project, String job, int rank) =>
      List.unmodifiable(_ranks[(project, job, rank)] ?? const <Series>[]);
  // Keep the sample series local. The model only receives summary statistics.
  TelemetrySeries? chart(String? project, String job, Json rank) {
    final history = _ranks[(project, job, rank['rank'])];
    if (history == null) return null;
    final data = history
        .where((s) => s.first >= rank['firstMs'] && s.first <= rank['lastMs'])
        .toList();
    if (data.isEmpty) return null;
    final stride = ((data.length - 1) / 95).ceil();
    return TelemetrySeries([
      for (int i = 0; i < data.length - 1; i += stride) data[i],
      data.last,
    ]);
  }

  Json gpu(String? project, String job, DateTime now, {num hours = 1}) {
    if (!hours.isFinite || hours <= 0 || hours > 1) {
      throw const FormatException();
    }
    final lookback = (hours * Duration.millisecondsPerHour).ceil();
    final period = hours == 1 ? 'last hour' : 'last $hours hours';
    final reports = <Json>[];
    for (final e in _ranks.entries) {
      if (e.key.$1 != project || e.key.$2 != job) continue;
      final rows = e.value
          .where(
            (v) =>
                v.first >= now.millisecondsSinceEpoch - lookback &&
                v.first <= now.millisecondsSinceEpoch,
          )
          .toList();
      if (rows.isEmpty) continue;
      final series = TelemetrySeries(rows);
      Json stats(Series values) {
        final valid = values.where((v) => v.isFinite).toList();
        return {
          'readings': valid.length,
          if (valid.isNotEmpty) ...{
            'min': valid.reduce((a, b) => a < b ? a : b),
            'max': valid.reduce((a, b) => a > b ? a : b),
            'mean': valid.reduce((a, b) => a + b) / valid.length,
            'last': valid.last,
          },
        };
      }

      reports.add({
        'rank': e.key.$3,
        'firstMs': rows.first.first,
        'lastMs': rows.last.first,
        'samples': rows.length,
        'devices': [
          for (int i = 0; i < series.count; i++)
            {
              'gpu': i + 1,
              'computePercent': stats(series.compute[i]),
              'memoryGiB': stats(series.vram[i]),
            },
        ],
      });
    }
    return {
      'jobId': job,
      'ranks': reports,
      if (reports.isEmpty)
        'missingEvidence':
            'No GPU samples for this job in the $period. Utilization is unknown. Open Telemetry in job details to collect samples.',
      'coverage':
          'Only sampled ranks in Job details during the $period this login. Missing is unknown.',
    };
  }

  void record(String? project, Iterable<Allocation> values, DateTime now) {
    for (final a in values) {
      if (a.free || a.unknown) continue;
      final key = (project, a.provider, a.name, a.unit);
      final list = _balances.remove(key) ?? [];
      if (list.isEmpty || now.difference(list.last.$1).inMinutes >= 5) {
        list.add((now, a.usage!, a.quota!));
        if (list.length > 288) list.removeAt(0);
      }
      _balances[key] = list;
      if (_balances.length > 256) _balances.remove(_balances.keys.first);
    }
  }

  Json trend(String? project, Allocation a) {
    final list = _balances[(project, a.provider, a.name, a.unit)] ?? [];
    final rates = <double>[];
    for (var i = list.length - 1; i > 0; i--) {
      final next = list[i], prev = list[i - 1];
      if (next.$3 != a.quota || next.$3 != prev.$3 || next.$2 < prev.$2) break;
      rates.add(
        (next.$2 - prev.$2) *
            3600000 /
            next.$1.difference(prev.$1).inMilliseconds,
      );
    }
    rates.sort();
    return {
      'samples': rates.length + (list.isEmpty ? 0 : 1),
      if (list.isNotEmpty) ...{
        'first': list[list.length - 1 - rates.length].$1
            .toUtc()
            .toIso8601String(),
        'last': list.last.$1.toUtc().toIso8601String(),
      },
      if (rates.length >= 2)
        'observedUsePerHour': {'low': rates.first, 'high': rates.last},
    };
  }
}
