import 'dart:convert';
import 'dart:typed_data';

import 'cloud.dart';
import 'allocation.dart';

String _csvCell(dynamic value) {
  var text = '${value ?? ''}';
  if (value is String && RegExp(r'^[\s\x00-\x1f]*[=+@-]').hasMatch(text)) {
    text = "'$text";
  }
  return '"${text.replaceAll('"', '""')}"';
}

String _csvRow(Iterable<Object?> values) =>
    '${values.map(_csvCell).join(',')}\r\n';

Uint8List allocationCsv(
  String workspace,
  Iterable<Allocation> visible,
  DateTime? observed,
) {
  final output = StringBuffer(
    _csvRow([
      'Workspace',
      'Observed UTC',
      'Provider',
      'Resource',
      'Type',
      'Unit',
      'Free',
      'Usage',
      'Quota',
      'Local usage',
      'Total usage',
      'Maximum usable',
      'Allocated to children',
      'Next expiry UTC',
    ]),
  );
  for (final a in visible) {
    output.write(
      _csvRow([
        workspace,
        observed?.toUtc().toIso8601String(),
        a.provider,
        a.name,
        a.type,
        a.unit,
        a.free,
        a.usage,
        a.quota,
        a.localUsage,
        a.totalUsage,
        a.maxUsable,
        a.totalAllocated,
        a.nextExpiry?.toUtc().toIso8601String(),
      ]),
    );
  }
  return utf8.encode(output.toString());
}

const chargeFields = [
  'input',
  'cachedInput',
  'output',
  'image',
  'audio',
  'video',
];

Set<String> pricedModels(Json? ai) => {
  for (final m in rows(ai?['models']))
    if (m['priced'] == true && m['model'] is String) m['model'] as String,
};

/// Export individual metrics in provider units. A missing observation is
/// absent, never a manufactured zero. Avoid spreadsheet formula evaluation.
Uint8List usageCsv(
  String workspace,
  Json group,
  int start,
  int end,
  Json detail,
) {
  final output = StringBuffer();
  void line(List<dynamic> values) => output.write(_csvRow(values));
  line([
    'Workspace',
    'Start ms',
    'End ms',
    'Group',
    'Unit and frequency (raw)',
    'Products covered',
    'Section',
    'Label',
    'Metric',
    'Value',
  ]);
  final scope = [
    workspace,
    start,
    end,
    group['key'] ?? group['title'],
    jsonEncode(group['unitAndFrequency']),
    jsonEncode([
      for (final p in rows(detail['productsCovered']))
        {'provider': p['provider'], 'name': p['name']},
    ]),
  ];
  void metrics(String section, String label, Json? data, List<String> fields) {
    for (final field in fields) {
      final value = data?[field];
      if (value is num || value is bool) {
        line([...scope, section, label, field, value]);
      }
    }
  }

  metrics('Summary', '', detail['kpis'], [
    'quotaAtStart',
    'quotaAtEnd',
    'activeQuotaAtStart',
    'maxUsableAtStart',
    'localUsageAtStart',
    'totalUsageAtStart',
    'totalAllocatedAtStart',
    'periodUsage',
    'periodLocalUsage',
    'periodChildrenUsage',
    'totalUsageAtEnd',
    'activeQuotaAtEnd',
    'activeUsageAtEnd',
    'retiredUsageAtEnd',
    'localUsageAtEnd',
    'activeAllocatedAtEnd',
    'totalAllocatedAtEnd',
    'maxUsableAtEnd',
    'avgUsage',
    'nextMeaningfulExpiration',
    'upstreamCapped',
  ]);
  metrics('Quota drop', '', detail['kpis']?['nextQuotaDrop'], [
    'timestamp',
    'quotaBefore',
    'quotaAfter',
    'wouldExceed',
  ]);
  metrics('Subprojects', '', detail['subProjectHealth'], [
    'subProjectCount',
    'ok',
    'underUtilized',
    'atRisk',
    'idle',
  ]);
  for (final series in ['absolute', 'delta', 'childrenAbsolute']) {
    for (final point in rows(detail['usageOverTime']?[series])) {
      metrics(
        series,
        '${point['timestamp']} · ${point['child'] ?? workspace}',
        point,
        ['usage', 'change', 'utilizationPercent100'],
      );
    }
  }
  for (final d in rows(detail['dailyActivity'])) {
    metrics('Daily activity', '${d['timestamp']}', d, ['usageChange']);
  }
  for (final c in rows(detail['children'])) {
    metrics(
      'Workspace',
      c['isLocal'] == true ? workspace : c['child'] ?? 'Unknown',
      c,
      [
        'periodUsage',
        'activeUsage',
        if (c['activeQuotaKnown'] != false) 'activeQuota',
        'retiredUsage',
        'totalUsage',
        'nextExpiration',
      ],
    );
  }
  for (final p in rows(detail['timeline'])) {
    metrics('Timeline', '${p["timestamp"]}', p, [
      'activeUsage',
      'activeQuota',
      'peakUsage',
      'usageChange',
      'flowShift',
      'retiredUsage',
      'maxUsable',
      'endTimestamp',
    ]);
    for (final section in ['byProduct', 'byChild']) {
      for (final v in rows(p[section])) {
        metrics(section, '${p['timestamp']} · ${v['key']}', v, [
          'change',
          'usage',
        ]);
      }
    }
  }
  for (final e in rows(detail['events'])) {
    metrics('Event', '${e["timestamp"]} ${e["type"]}', e, ['quotaDelta']);
  }
  final jobs = detail['jobBreakdown'];
  if (jobs?['available'] == true) {
    for (final a in rows(jobs['applications'])) {
      metrics('Application', a['application'], a, [
        'estimatedHours',
        'requestedHours',
      ]);
      metrics('Outcome', a['application'], a['outcomes'], [
        'completed',
        'failed',
        'expired',
        'active',
      ]);
    }
    for (final b in rows(jobs['timeline'])) {
      metrics('Queue', '${b['timestamp']}', b, [
        'queueSamples',
        'avgQueueSeconds',
        'p50QueueSeconds',
        'p90QueueSeconds',
      ]);
      for (final v in rows(b['bySlice'])) {
        final label =
            '${b['timestamp']} · ${v['application']} · ${v['productKey']}';
        metrics('Workload', label, v, ['estimatedHours', 'requestedHours']);
        metrics('Workload outcomes', label, v['outcomes'], [
          'completed',
          'failed',
          'expired',
          'active',
        ]);
      }
    }
    for (final p in rows(jobs['products'])) {
      metrics('Hardware', '${p["provider"]} · ${p["product"]}', p, [
        'jobs',
        'requestedHours',
        'estimatedHours',
        'queueSamples',
        'avgQueueSeconds',
        'p50QueueSeconds',
        'p90QueueSeconds',
        'maxQueueSeconds',
      ]);
    }
  }
  final ai = detail['inferenceBreakdown'];
  if (ai?['available'] == true) {
    final priced = pricedModels(ai);
    for (final b in rows(ai['timeline'])) {
      for (final v in rows(b['byModel'])) {
        final label = '${b['timestamp']} · ${v['model']}';
        metrics('Tokens over time', label, v['tokens'], [
          'input',
          'cachedInput',
          'output',
        ]);
        if (priced.contains(v['model'])) {
          metrics('Estimated charges', label, v['estimatedCost'], chargeFields);
        }
      }
    }
    for (final m in rows(ai['models'])) {
      final name = m['model'] ?? m['title'] ?? 'Unknown';
      metrics('Inference', name, m, [
        'imageCount',
        'audioMilliseconds',
        'videoSeconds',
        'imagePixels',
        'priced',
        if (m['priced'] == true) 'estimatedCost',
      ]);
      metrics('Tokens', name, m['tokens'], ['input', 'cachedInput', 'output']);
    }
  }
  return utf8.encode(output.toString());
}
