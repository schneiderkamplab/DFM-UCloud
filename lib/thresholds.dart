import 'dart:convert';

import 'allocation.dart';
import 'agent.dart';

enum Metric {
  jobMinutes('Job time left', 'min'),
  jobPercent('Job time left', '%'),
  storageGB('Storage quota left', 'GB'),
  storagePercent('Storage quota left', '%'),
  allocationPercent('Allocation left', '%');

  const Metric(this.label, this.unit);
  final String label, unit;
  bool get job => this == jobMinutes || this == jobPercent;
  num? remaining(ObjectMap row, DateTime now) {
    if (job) {
      final s = row['status'];
      if (s is! Map || s['state'] != 'RUNNING' || row['id'] is! String) {
        return null;
      }
      final end = s['expiresAt'], start = s['startedAt'];
      if (end is! int) return null;
      final left = end - now.millisecondsSinceEpoch;
      if (left <= 0) return null;
      if (this == jobMinutes) return left / 60000;
      if (start is! int || start <= 0 || start >= end || left > end - start) {
        return null;
      }
      return 100 * left / (end - start);
    }
    if (this != allocationPercent &&
        row['paysFor']?['productType'] != 'STORAGE') {
      return null;
    }
    final a = Allocation.from(row);
    if (a.free || a.unknown || a.quota! <= 0 || a.usage! < 0) return null;
    final left = a.quota! - a.usage!;
    if (this != storageGB) return 100 * left / a.quota!;
    final scale = const {
      'B': 1,
      'bytes': 1,
      'MB': 1e6,
      'GB': 1e9,
      'TB': 1e12,
      'MiB': 1048576,
      'GiB': 1073741824,
      'TiB': 1099511627776,
    }[a.unit];
    return scale == null ? null : left * scale / 1e9;
  }
}

class AlertRule {
  final String project, id;
  final Metric metric;
  final num below;
  final bool enabled;
  AlertRule(this.project, this.id, this.metric, this.below, this.enabled) {
    if (project.isEmpty ||
        id.isEmpty ||
        !below.isFinite ||
        below <= 0 ||
        below > (metric.unit == '%' ? 100 : 1e9)) {
      throw const FormatException();
    }
  }
  factory AlertRule.parse(String project, ObjectMap data) => AlertRule(
    project,
    data['id'],
    Metric.values.byName(data['metric']),
    data['below'],
    data['enabled'],
  );
  ObjectMap get json => {
    'id': id,
    'metric': metric.name,
    'below': below,
    'enabled': enabled,
  };
  String get label =>
      '${metric.label} < ${Allocation.format(below)} ${metric.unit}';
}

typedef ConfirmRule = Future<bool> Function(
  AlertRule? before,
  AlertRule? after,
);

class AlertRules {
  final Future<void> Function(String) save;
  AlertRules(this.save);
  List<AlertRule> _rules = [];
  Iterable<AlertRule> get all => _rules;
  final _sent = <String, Set<String>>{};
  bool _writing = false;
  void restore(String source) {
    final loaded = [
      for (final entry in jsonDecode(source) as List)
        AlertRule.parse(entry['projectId'], entry),
    ];
    if (loaded.map((r) => r.id).toSet().length != loaded.length) {
      throw const FormatException();
    }
    _rules = loaded;
  }

  Future<void> replace(AlertRule? before, AlertRule? after) async {
    if (_writing ||
        before != null && !_rules.contains(before) ||
        before == null && after == null) {
      throw StateError('Refresh rules first');
    }
    final next = [
      for (final r in all)
        if (r != before) r,
      ?after,
    ];
    if (next.map((r) => r.id).toSet().length != next.length ||
        after != null &&
            next.any(
              (r) =>
                  r != after &&
                  r.project == after.project &&
                  r.metric == after.metric &&
                  r.below == after.below,
            )) {
      throw const FormatException('Duplicate rule');
    }
    _writing = true;
    try {
      await save(
        jsonEncode([
          for (final r in next) {...r.json, 'projectId': r.project},
        ]),
      );
      _rules = next;
      if (before != null) _sent.remove(before.id);
    } finally {
      _writing = false;
    }
  }

  Future<ObjectMap> change(
    String project,
    ObjectMap args,
    ConfirmRule confirm,
    bool Function() active,
  ) async {
    final id = args['id'];
    final old = all
        .where((r) => r.project == project && r.id == id)
        .firstOrNull;
    final remove = args['action'] == 'delete';
    if (!active() ||
        !['save', 'delete'].contains(args['action']) ||
        (remove || args.containsKey('id')) && old == null ||
        args.keys.any(
          (k) => !{
            'action',
            'id',
            if (!remove) ...['metric', 'below', 'enabled'],
          }.contains(k),
        )) {
      throw const FormatException();
    }
    AlertRule? next;
    if (!remove) {
      final value = <String, dynamic>{
        'id': DateTime.now().microsecondsSinceEpoch.toString(),
        'enabled': true,
        ...?old?.json,
        ...args,
      };
      if (value['below'] is! num ||
          value['enabled'] is! bool ||
          !Metric.values.any((m) => m.name == value['metric'])) {
        throw const FormatException();
      }
      next = AlertRule.parse(project, value);
    }
    if (!await confirm(old, next) || !active()) return {'state': 'cancelled'};
    await replace(old, next);
    return {'state': remove ? 'deleted' : 'saved', 'rule': (next ?? old!).json};
  }

  Future<int> check(
    DateTime now,
    Future<List<ObjectMap>> Function(String, bool) read,
    Future<void> Function(int, String) show,
    bool Function() active,
  ) async {
    var failed = 0;
    for (final group
        in all
            .where((r) => r.enabled)
            .map((r) => (r.project, r.metric.job))
            .toSet()) {
      if (!active()) break;
      try {
        final rows = await read(group.$1, group.$2);
        for (final rule
            in all
                .where(
                  (r) =>
                      r.enabled &&
                      r.project == group.$1 &&
                      r.metric.job == group.$2,
                )
                .toList()) {
          final sent = _sent.putIfAbsent(rule.id, () => {});
          final seen = <String>{};
          for (final row in rows) {
            if (!active() || !all.contains(rule)) break;
            final key = group.$2
                ? row['id'].toString()
                : jsonEncode([
                    row['paysFor']?['provider'],
                    row['paysFor']?['name'],
                  ]);
            seen.add(key);
            final value = rule.metric.remaining(row, now);
            if (value == null) continue;
            if (value >= rule.below) {
              sent.remove(key);
              continue;
            }
            if (!sent.contains(key)) {
              await show(
                Object.hash(rule.id, key) & 0x7fffffff,
                '${group.$2 ? 'Job #$key' : Allocation.from(row).name} · ${rule.metric.label}: ${Allocation.format(value)} ${rule.metric.unit} (below ${rule.below})',
              );
              sent.add(key);
            }
          }
          sent.retainAll(seen);
        }
      } catch (_) {
        failed++;
      }
    }
    return failed;
  }
}
