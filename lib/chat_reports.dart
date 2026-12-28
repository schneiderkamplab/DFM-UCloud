part of 'chat_engine.dart';

extension _ChatReports on ChatEngine {
  String _ruleText(Json row) {
    final metric = Metric.values
        .where((v) => v.name == row['metric'])
        .firstOrNull;
    return '${metric?.label ?? row["metric"]} below ${row["below"]} ${metric?.unit ?? ""} · ${row["enabled"] == true ? "on" : "paused"} · #${row["id"]}';
  }

  String _readReport(String name, Json data) {
    if (data.containsKey('error')) return 'Failed · $name';
    if (name == AgentProjects.draft) {
      return '${data["state"]} · $name · ${data["workspace"]}';
    }
    final status = data['complete'] == false ? 'Partial' : 'Completed';
    String row(String title, Json counts) {
      if (counts.containsKey('error')) return '$title: unavailable';
      return '$title: ${counts['running']} running (${counts['runningMine'] ?? 'unknown'} mine), '
          '${counts['queued']} queued (${counts['queuedMine'] ?? 'unknown'} mine)';
    }

    final scope = data['workspace'];
    String label(Json d) {
      final title = d['workspace'];
      return router!.allowed.values.where((v) => v == title).length > 1
          ? '$title (${d["projectId"]})'
          : title;
    }

    final stamp = data['updatedAt'] ?? data['checkedAt'];
    final extra = switch (name) {
      AgentProjects.allJobs => [
        '${data["workspacesChecked"]} workspaces checked',
        for (final w in rows(data['workspaces']))
          '${label(w)} · ${w.containsKey("error") ? "unavailable" : "${rows(w['jobs']).length} jobs"}',
      ],
      AgentProjects.alerts => [
        'System alerts: ${data["systemAlerts"] == true ? "on" : "off"}',
        if (rows(data['rules']).isEmpty) 'No threshold rules',
        for (final r in rows(data['rules'])) _ruleText(r),
      ],
      AgentProjects.storage => [
        data['verified'] == true
            ? 'Verified mount · manual setup required'
            : 'Mount not verified',
      ],
      AgentProjects.inspect => [
        if (data['section'] != null) data['section'].toString(),
        if (data['partial'] == true) 'Recent page only',
        if (data['coverage'] != null) data['coverage'].toString(),
        if (data['unavailable'] != null) 'Unavailable',
        for (final key in [
          'jobs',
          'events',
          'ranks',
          'products',
          'allocations',
          'duplicatePaths',
        ])
          if (data[key] is List) '${(data[key] as List).length} $key',
      ],
      _ => <String>[],
    };

    return [
      '$status · $name',
      if (scope is String)
        if (data['counts'] case final Json counts)
          row(label(data), counts)
        else
          label(data),
      if (stamp is String) stamp,
      ...extra,
      if (name == AgentProjects.counts) ...[
        for (final item in rows(data['workspaces']))
          [
            row(label(item), item),
            if (item['endingWithinHour'] != null)
              '${item["endingWithinHour"]} ending within 1h · ${item["unknownExpiry"]} unknown expiry',
            item["updatedAt"] ?? item["attemptedAt"],
          ].whereType<String>().join(' · '),
        if (data['totals'] case final Json totals) row('Total', totals),
      ],
    ].join('\n');
  }
}
