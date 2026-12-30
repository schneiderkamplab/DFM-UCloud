part of 'main.dart';

/// A tool snapshot is conversation-local. It never becomes a chat message.
class ChatResult {
  final String tool;
  final Json data;
  final Map<int, TelemetrySeries> charts;
  const ChatResult(this.tool, this.data, {this.charts = const {}});

  String get title => switch (data['section'] ?? tool) {
    AgentProjects.counts => 'Job counts',
    AgentProjects.list => 'Shared workspaces',
    AgentProjects.capacity => 'Machine availability',
    'ucloud_jobs' => 'Active jobs',
    AgentJobs.detail => 'Job details',
    'past' => 'Recent jobs',
    'balances' || 'ucloud_allocations' => 'Allocations',
    'gpu' => 'GPU activity',
    'prices' => 'Cost estimate',
    AgentProjects.alerts => 'Alert rules',
    AgentProjects.editAlert => 'Alert change',
    AgentProjects.draft => 'Resource application',
    'notices' => 'Service notices',
    _ => AgentJobs.actions[tool] ?? tool,
  };
}

class ChatToolTile extends StatelessWidget {
  final String receipt;
  final ChatResult? result;
  final bool waiting, showReceipt;
  final void Function(String, int)? openWorkspace;
  final ValueChanged<String>? openJob;
  final ValueChanged<Json>? editRule;
  const ChatToolTile(
    this.receipt, {
    this.result,
    this.waiting = false,
    this.showReceipt = true,
    this.openWorkspace,
    this.openJob,
    this.editRule,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final r = result;
    final first = receipt.split('\n').first;
    final status = first.split(' · ').first;
    final scope = r?.data['workspace'];
    final failure = ['Failed', 'Unconfirmed', 'Partial'].contains(status);
    final summary = r == null
        ? first
        : [
            ?scope,
            if (r.tool == 'ucloud_jobs' &&
                scope != null &&
                rows(r.data['jobs']).isNotEmpty)
              [
                for (final job in rows(r.data['jobs']).take(4))
                  if (job['id'] != null) '#${job["id"]}',
                if (rows(r.data['jobs']).length > 4)
                  '+${rows(r.data["jobs"]).length - 4} more',
              ].join(', '),
            if (r.tool == AgentProjects.counts)
              rows(r.data['workspaces']).length == 1
                  ? '1 workspace'
                  : '${rows(r.data['workspaces']).length} workspaces',
            if (r.data['state'] != null &&
                (r.tool == AgentProjects.draft ||
                    r.tool == AgentProjects.editAlert))
              r.data['state']
            else
              status,
          ].join(' · ');
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ExpansionTile(
        dense: true,
        shape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        leading: waiting
            ? const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(
                failure ? Icons.info_outline : Icons.build_outlined,
                size: 18,
              ),
        title: Text(
          r?.title ?? summary,
          style: strong,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: r == null
            ? null
            : Text(
                summary,
                style: small,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (r != null) ...[
            _ResultBody(r, openJob, openWorkspace, editRule),
            if (showReceipt || failure)
              ExpansionTile(
                key: const PageStorageKey("receipt"),
                tilePadding: EdgeInsets.zero,
                dense: true,
                title: Text("Tool receipt", style: small),
                children: [SelectionArea(child: Text(receipt, style: small))],
              ),
          ] else
            SelectionArea(child: Text(receipt, style: small)),
        ],
      ),
    );
  }
}

class _ResultBody extends StatelessWidget {
  final ChatResult result;
  final ValueChanged<String>? job;
  final void Function(String, int)? workspace;
  final ValueChanged<Json>? edit;
  const _ResultBody(this.result, this.job, this.workspace, this.edit);

  Widget block(List<Widget> children) => Container(
    padding: const EdgeInsets.all(10),
    margin: const EdgeInsets.only(top: 6),
    decoration: BoxDecoration(
      color: surfaceCard,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  Widget badge(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: selectionTint,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      text,
      style: small.copyWith(color: blue, fontWeight: FontWeight.w600),
    ),
  );

  Widget open(String id) => OutlinedButton.icon(
    onPressed: job == null ? null : () => job!(id),
    icon: const Icon(Icons.open_in_new, size: 15),
    label: Text('Job #$id'),
  );

  Widget jobCard(Json j) {
    final app = j['application'];
    final product = j['product'];
    final title = j['name']?.toString().trim() ?? '';
    final application = app is Map ? app['name'] : app;
    final version = app is Map ? app['version'] : j['version'];
    final hardware = j['perNode'];
    final specs = <String>[
      if (hardware is Map) ...[
        if (hardware['cpu'] != null) '${hardware["cpu"]} CPU',
        if (hardware['gpu'] is num && hardware['gpu'] > 0)
          '${hardware["gpu"]} × ${hardware["gpuModel"] ?? "GPU"}',
        if (hardware['memoryInGigs'] != null)
          '${hardware["memoryInGigs"]} GB RAM',
      ],
    ];
    final identity = [
      if (j['mine'] == true)
        'You'
      else if (j['createdBy'] != null)
        j['createdBy'],
      if (application != null &&
          (application != title || version != null) &&
          (title.isNotEmpty || version != null))
        [application, ?version].join(' '),
      if (j['queuePosition'] != null) 'Queue #${j['queuePosition']}',
    ].join(' · ');
    final machine = [
      if (product is Map) ?product['provider'],
      if (product is Map) ?product['id'],
      if (j['replicas'] != null)
        j['replicas'] == 1 ? '1 node' : '${j['replicas']} nodes',
    ].join(' · ');
    final expiry = j['expiresAt'];
    return block([
      Text(title.isEmpty ? '${application ?? "Job"}' : title, style: strong),
      if (identity.isNotEmpty) Text(identity, style: small),
      if (machine.isNotEmpty) Text(machine, style: small),
      if (specs.isNotEmpty) Text('${specs.join(" · ")} per node', style: small),
      if (j['state'] == 'RUNNING' &&
          expiry is int &&
          expiry > 0 &&
          expiry <= 8640000000000000)
        Text(
          'Ends ${DateTime.fromMillisecondsSinceEpoch(expiry).toString().split(".").first} local time',
          style: small,
        ),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        children: [
          badge(switch (j['state']) {
            'IN_QUEUE' => 'Queued',
            'RUNNING' => 'Running',
            'SUCCESS' => 'Completed',
            final String state => state.replaceAll('_', ' '),
            _ => 'Unknown',
          }),
          if (j['id'] case final String id) open(id),
        ],
      ),
    ]);
  }

  Widget allocation(Json a) {
    final left = a['remaining'], quota = a['quota'];
    final unit = a['unit'] ?? '';
    final free = a['free'] == true;
    final fraction = !free && left is num && quota is num && quota > 0
        ? left / quota
        : null;
    return block([
      Text(
        '${a['category'] ?? 'Allocation'} · ${a['provider'] ?? 'Unknown provider'}',
        style: strong,
      ),
      if (fraction != null) ...[
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: fraction.clamp(0, 1),
          minHeight: 7,
          borderRadius: BorderRadius.circular(4),
          color: fraction < .1 ? Colors.deepOrange : blue,
        ),
        const SizedBox(height: 6),
      ],
      Text(
        free
            ? 'Free to use'
            : left is num
            ? '${Allocation.format(left)} of ${Allocation.format(quota)} $unit left'
            : 'Balance unavailable',
      ),
      if (a['observedUsePerHour'] case final Json rate)
        Text(
          'Observed ${Allocation.format(rate['low'])}–${Allocation.format(rate['high'])} $unit/h',
          style: small,
        ),
      if (a['nextExpiry'] != null)
        Text('Next expiry · ${a['nextExpiry']}', style: small),
    ]);
  }

  Widget counts(Json d) {
    final items = rows(d['workspaces']);
    final labels = items.map((e) => e['workspace']).toList();
    Widget cell(String s, {bool header = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 3),
      child: Text(s, style: header ? strong : small),
    );
    TableRow row(Json w, {bool total = false}) {
      final id = w['projectId'];
      final label = total
          ? 'Total'
          : labels.where((v) => v == w['workspace']).length > 1
          ? '${w["workspace"]} · $id'
          : w['workspace'];
      return TableRow(
        children: [
          if (!total && workspace != null && id is String)
            TextButton(onPressed: () => workspace!(id, 0), child: Text(label))
          else
            cell(label, header: total),
          for (final key in ['running', 'queued'])
            cell(
              w.containsKey('error')
                  ? 'Failed'
                  : '${w[key] ?? "—"} (${w["${key}Mine"] ?? "?"})',
              header: total,
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (d['complete'] == false)
          const SettingNotice(
            'Partial results · Some workspaces could not be checked.',
            warning: true,
          ),
        Text('Counts in parentheses are yours. ? means unknown.', style: small),
        Table(
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          columnWidths: const {0: FlexColumnWidth(1.35)},
          border: TableBorder(horizontalInside: BorderSide(color: line)),
          children: [
            TableRow(
              children: [
                for (final s in ['Workspace', 'Running', 'Queued'])
                  cell(s, header: true),
              ],
            ),
            for (final w in items) row(w),
            if (d['complete'] == true)
              if (d['totals'] case final Json totals) row(totals, total: true),
          ],
        ),
      ],
    );
  }

  Widget rule(Json r) {
    final metric = Metric.values
        .where((m) => m.name == r['metric'])
        .firstOrNull;
    final deleted = result.data['state'] == 'deleted';
    return block([
      Text(
        '${metric?.label ?? "Threshold"} below ${r['below']} ${metric?.unit ?? ""}',
        style: strong,
      ),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          badge(
            deleted
                ? 'Deleted'
                : r['enabled'] == true
                ? 'Enabled'
                : 'Paused',
          ),
          if (!deleted && edit != null)
            OutlinedButton.icon(
              onPressed: () => edit!(r),
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: const Text('Edit alert'),
            ),
        ],
      ),
    ]);
  }

  Widget machine(Json m) {
    final product = m['product'];
    return block([
      Text('${product["id"]} · ${product["provider"]}', style: strong),
      Text('${m["gpuModel"] ?? "GPU"} · ${m["availability"]}'),
      Text(m['guidance'], style: small),
      SettingDetail(
        'Queued for this size',
        m['queuedSameProductAndNodes']?.toString() ?? 'Unknown',
      ),
    ]);
  }

  Widget price(Json p) {
    final cost = p['estimatedTotal'], remaining = p['remaining'];
    final unit = p['unit'] ?? '';
    return block([
      Text('${p['id']} · ${p['provider']}', style: strong),
      Text(
        '${p["category"]} · ${p["billingFrequency"]?.toString().replaceAll('_', ' ').toLowerCase() ?? "Billing period unknown"}',
        style: small,
      ),
      if (p['gpuCountPerNode'] is num && p['gpuCountPerNode'] > 0)
        Text(
          '${p['gpuCountPerNode']} × ${p['gpuModel'] ?? "GPU"} per node · ${p['gpuMemoryGBPerDevice'] ?? "?"} GB each',
        ),
      SettingDetail(
        'Estimated total',
        cost is num ? '${Allocation.format(cost)} $unit' : 'Unknown',
      ),
      SettingDetail(
        'Available',
        remaining is num ? '${Allocation.format(remaining)} $unit' : 'Unknown',
      ),
      if (cost is num && remaining is num)
        SettingDetail(
          'After estimate',
          '${Allocation.format(remaining - cost)} $unit',
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final d = result.data, scope = d['projectId'];
    final key = d['section'] ?? result.tool;
    final items = switch (key) {
      'ucloud_jobs' || 'past' => ('jobs', jobCard),
      'balances' || 'ucloud_allocations' => ('allocations', allocation),
      'prices' => ('products', price),
      AgentProjects.capacity => ('matches', machine),
      AgentProjects.alerts => ('rules', rule),
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (key == AgentProjects.counts) counts(d),
        if (key == AgentProjects.list)
          for (final p in rows(d['projects']))
            OutlinedButton(
              onPressed: workspace == null
                  ? null
                  : () => workspace!(p['projectId'], 0),
              child: Text('${p["title"]} · ${p["projectId"]}'),
            ),
        if (key == AgentJobs.detail) jobCard(d),
        if (d['partial'] == true) const Text('Recent results only.'),
        if (d['checkedAt'] is String || d['updatedAt'] is String)
          Text(
            'Snapshot · ${DateTime.tryParse(d["checkedAt"] ?? d["updatedAt"])?.toLocal().toString().split(".").first ?? "Time unknown"}',
            style: small,
          ),
        if (key == AgentProjects.capacity && d['queueScope'] != null)
          Text(d['queueScope'], style: small),
        if (key == 'prices') ...[
          if (d['seconds'] is num)
            Text(
              '${d["copies"] == 1 ? "1 copy" : "${d["copies"]} copies"} × ${d["nodes"] == 1 ? "1 node" : "${d["nodes"]} nodes"} × ${Allocation.format(d["seconds"] / 3600)} h',
              style: strong,
            ),
          if (d['extensionSeconds'] == 0) const Text('No extension needed.'),
          if (d['until'] != null) Text('Extend until ${d["until"]}'),
          if ((d['duplicateCount'] ?? 0) > 0)
            const SettingNotice(
              'Duplicate output paths detected.',
              warning: true,
            ),
          if (d['note'] != null) Text(d['note'], style: small),
        ],
        if (d['unavailable'] != null)
          Text(
            d['unavailable'] is String ? d['unavailable'] : 'Data unavailable',
          ),
        if (d['systemAlerts'] == false)
          const SettingNotice('System alerts are off.', warning: true),
        if (d['rule'] case final Json r) rule(r),
        if (items != null && d[items.$1] is List)
          _ResultList(rows(d[items.$1]), items.$2, items.$1),
        if (d['preview'] case final Json preview) ...[
          Text(
            '${preview["start"].split("T").first} – ${preview["end"].split("T").first}',
            style: strong,
          ),
          for (final form in rows(preview['forms']))
            block([
              Text(form['title'], style: strong),
              for (final r in rows(form['resources']))
                SettingDetail(r['name'], '${r["amount"]} ${r["unit"]}'),
              for (final f in rows(form['answers'])) ...[
                const Divider(),
                Text(f['title'], style: strong),
                SelectionArea(
                  child: Text(f['answer'].isEmpty ? 'Unanswered' : f['answer']),
                ),
              ],
            ]),
        ],
        if (key == 'gpu') _GpuSnapshot(result),
        if (key == 'notices')
          for (final event in rows(d['events']))
            block([Text(event['title'], style: strong), Text(event['period'])]),
        if (d['jobId'] case final String id) open(id),
        if (scope is String && workspace != null)
          OutlinedButton(
            onPressed: () => workspace!(
              scope,
              key == 'balances' || key == 'ucloud_allocations' ? 4 : 0,
            ),
            child: Text('Open ${d["workspace"]}'),
          ),
      ],
    );
  }
}

class _ResultList extends StatefulWidget {
  final List<Json> items;
  final Widget Function(Json) render;
  final String label;
  const _ResultList(this.items, this.render, this.label);
  @override
  State<_ResultList> createState() => _ResultListState();
}

class _ResultListState extends State<_ResultList> {
  int limit = 5;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.items.isEmpty) Text('No ${widget.label} returned.'),
      for (final item in widget.items.take(limit)) widget.render(item),
      if (widget.items.length > limit)
        OutlinedButton(
          onPressed: () => setState(() => limit += 5),
          child: Text('Show more · ${widget.items.length - limit} remaining'),
        ),
    ],
  );
}
