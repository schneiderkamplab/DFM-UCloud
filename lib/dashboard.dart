part of 'main.dart';

const ink = Color(0xff1a273b),
    muted = Color(0xff53667d),
    blue = Color(0xff1762c6),
    amber = Color(0xff995300),
    line = Color(0xffdfe5ec);
const small = TextStyle(fontSize: 12, color: muted);
const strong = TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: ink);

String jobName(Json j) {
  final spec = j['specification'];
  final name = spec['name']?.toString().trim() ?? '';
  return name.isEmpty ? spec['application']['name'] : name;
}

String machineLabel(Json j) {
  final spec = j['specification'];
  final nodes = spec['replicas'] ?? 1;
  return "${nodes == 1 ? '' : '$nodes × '}${spec['product']?['id'] ?? 'Machine unavailable'}";
}

String remaining(Json job) {
  final time = job['status']?['expiresAt'];
  if (time is! int || time <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(time)
      .difference(DateTime.now());
  if (d.isNegative) return 'Check status';
  if (d.inMinutes < 1) return '<1m left';
  return d.inHours > 0
      ? '${d.inHours}h ${d.inMinutes % 60}m left'
      : '${d.inMinutes}m left';
}

class _Space {
  final String? id;
  final String name;
  final List<Json> running, waiting, balances, addresses;
  final List<String> problems;
  _Space(
    this.id,
    this.name,
    this.running,
    this.waiting,
    this.balances,
    this.addresses,
    this.problems,
  );
  int get total => running.length + waiting.length;
  Iterable<Json> get low =>
      balances.where((a) => (Allocation.from(a).fraction ?? 0) >= .9);
  JobConnections connection(Json j) => JobConnections(
    j,
    addresses,
    unavailable: problems.contains('IPs') ? 'Lookup failed' : null,
  );

  static Future<_Space> fetch(
    Cloud api,
    String? id,
    String name,
    bool Function() valid,
  ) async {
    final problems = <String>[];
    Future<List<Json>> read(String label, String path, [String? state]) async {
      if (!valid()) return [];
      try {
        final data = await api.list(
          path,
          project: id,
          query: state == null
              ? {}
              : {
                  'filterState': state,
                  'includeProduct': 'true',
                  'includeApplication': 'true',
                  if (state == 'RUNNING') 'includeUpdates': 'true',
                },
        );
        return data.where((r) {
          final owner = r['owner'];
          if (owner is Map &&
              owner.containsKey('project') &&
              owner['project'] != id) {
            return false;
          }
          return state == null || r['status']?['state'] == state;
        }).toList();
      } catch (_) {
        problems.add(label);
        return [];
      }
    }

    final activity = await Future.wait([
      read('Running', 'jobs/browse', 'RUNNING'),
      read('Queue', 'jobs/browse', 'IN_QUEUE'),
    ]);
    final resources = await Future.wait([
      read('Allocations', 'accounting/v2/browseWallets'),
      if (activity.first.isNotEmpty) read('IPs', 'networkips/browse'),
    ]);
    return _Space(
      id,
      name,
      activity.first,
      activity.last,
      resources.first,
      resources.length > 1 ? resources.last : [],
      problems,
    );
  }
}

enum _Filter { all, running, queued, limits, workspaces, partial }

typedef _Run = (_Space, Json);

class _Board {
  final spaces = <String?, _Space>{};
  final search = TextEditingController();
  final focus = FocusNode();
  _Filter filter = _Filter.all;
  DateTime? checked;
  bool mine = false, dense = false;
  int done = 0;
  void dispose() {
    search.dispose();
    focus.dispose();
  }
}

extension _Global on _HomeState {
  Future<void> gather(int ticket) async {
    bool valid() => mounted && generation == ticket;
    var list = <Json>[];
    try {
      list = await api.workspaceProjects();
    } catch (e) {
      if (valid()) errors.add('Projects • ${message(e)}');
    }
    if (!valid()) return;
    final directory = <String?, String>{
      if (api.personalAvailable) null: 'My workspace',
      for (final p in list) p['id']: p['specification']['title'],
    };
    updateHome(() {
      projects = list;
      if (!directory.containsKey(project) && errors.isEmpty) {
        project = null;
        title = 'My workspace';
      }
      board.spaces.removeWhere((k, v) => !directory.containsKey(k));
      board.done = 0;
      dashboardReady = errors.isEmpty;
    });
    await resumeSharing();
    final tasks = directory.entries.toList()
      ..sort(
        (a, b) => (board.spaces[b.key]?.total ?? 0).compareTo(
          board.spaces[a.key]?.total ?? 0,
        ),
      );
    int next = 0;
    Future<void> worker() async {
      while (valid() && next < tasks.length) {
        final e = tasks[next++];
        final result = await _Space.fetch(api, e.key, e.value, valid);
        if (valid()) {
          updateHome(() {
            board.spaces[e.key] = result;
            board.done++;
          });
        }
      }
    }

    await Future.wait(List.generate(3, (_) => worker()));
    if (valid()) {
      updateHome(() {
        loading = false;
        board.checked = DateTime.now();
        if (board.filter == _Filter.partial &&
            board.spaces.values.every((s) => s.problems.isEmpty)) {
          board.filter = _Filter.all;
        }
      });
    }
  }

  Widget metric(
    String label,
    int n,
    IconData icon,
    Color color,
    _Filter type,
    bool compact, {
    bool incomplete = false,
  }) {
    final selected = type == board.filter;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Material(
          color: selected ? color.withValues(alpha: .09) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: selected ? color : line),
          ),
          clipBehavior: Clip.antiAlias,
          child: Semantics(
            button: true,
            selected: selected,
            child: Tooltip(
              message: switch (type) {
                _Filter.running => 'Show running jobs',
                _Filter.queued => 'Show queued jobs',
                _Filter.workspaces => 'Open any workspace',
                _ => 'Allocations at or above 90% usage',
              },
              child: InkWell(
                onTap: () => updateHome(() {
                  if ([
                        _Filter.limits,
                        _Filter.workspaces,
                        _Filter.partial,
                      ].contains(board.filter) ||
                      [_Filter.limits, _Filter.workspaces].contains(type)) {
                    board.search.clear();
                  }
                  board.filter = selected ? _Filter.all : type;
                }),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: compact ? 10 : 14,
                    horizontal: compact ? 2 : 13,
                  ),
                  child: Column(
                    crossAxisAlignment: compact
                        ? CrossAxisAlignment.center
                        : CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: compact
                            ? MainAxisAlignment.center
                            : MainAxisAlignment.start,
                        children: [
                          if (!compact) ...[
                            Icon(icon, color: color, size: 19),
                            const SizedBox(width: 9),
                          ],
                          Flexible(
                            child: Text(
                              incomplete && n == 0
                                  ? '—'
                                  : '$n${incomplete ? '+' : ''}',
                              style: TextStyle(
                                color: color,
                                fontSize: compact ? 20 : 24,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      FittedBox(
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: compact ? 11 : 13,
                            color: ink,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget activity(bool narrow) {
    final spaces = board.spaces.values.toList()
      ..sort(
        (a, b) => a.total != b.total
            ? b.total.compareTo(a.total)
            : a.name.compareTo(b.name),
      );
    final query = board.search.text.trim().toLowerCase();
    bool fits(String text) => text.toLowerCase().contains(query);
    final running = <_Run>[
      for (final s in spaces)
        for (final j in s.running) (s, j),
    ];
    final waiting = <_Run>[
      for (final s in spaces)
        for (final j in s.waiting) (s, j),
    ];
    final failures = spaces.where((s) => s.problems.isNotEmpty).toList();
    bool missing(String k) =>
        loading ||
        errors.isNotEmpty ||
        failures.any((s) => s.problems.contains(k));
    final filter = board.filter;
    final directory = [
      _Filter.limits,
      _Filter.workspaces,
      _Filter.partial,
    ].contains(filter);
    final runs =
        [
          if (filter != _Filter.queued) ...running,
          if (filter != _Filter.running) ...waiting,
        ].where((r) {
          final (s, j) = r;
          if (board.mine && j['owner']?['createdBy'] != api.user) return false;
          if (query.isEmpty) return true;
          return fits(
            "${s.name} ${jobName(j)} ${j['id']} ${j['specification']['application']['name']} ${machineLabel(j)} ${j['owner']?['createdBy'] ?? ''} ${s.connection(j).publicIps}",
          );
        }).toList();
    final shown = spaces
        .where(
          (s) => switch (filter) {
            _Filter.limits => s.low.isNotEmpty,
            _Filter.partial => s.problems.isNotEmpty,
            _ => true,
          },
        )
        .where(
          (s) => fits(s.name) || s.low.any((a) => fits(a['paysFor']['name'])),
        )
        .toList();
    final label = switch (filter) {
      _Filter.all => 'Active jobs',
      _Filter.queued => 'Queued jobs',
      _Filter.running => 'Running jobs',
      _Filter.limits => 'Allocations at 90% or more',
      _Filter.workspaces => 'Workspaces',
      _Filter.partial => 'Incomplete data',
    };
    final length = directory ? shown.length : runs.length;
    final stamp = board.checked == null
        ? ''
        : TimeOfDay.fromDateTime(board.checked!).format(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(narrow ? 10 : 23, 12, narrow ? 10 : 23, 14),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  loading
                      ? 'Checking workspaces · ${board.done} of $workspaceCount'
                      : api is PlatformCloud
                      ? 'Connected workspaces · Updated $stamp'
                      : 'All workspaces  ·  Updated $stamp',
                  style: small,
                ),
              ),
              if (!directory)
                IconButton(
                  tooltip: board.dense
                      ? 'Show expanded rows'
                      : 'Show compact rows',
                  icon: Icon(
                    board.dense
                        ? Icons.view_agenda_outlined
                        : Icons.density_small,
                    size: 17,
                    color: muted,
                  ),
                  onPressed: () => updateHome(() => board.dense = !board.dense),
                ),
              if (failures.isNotEmpty)
                TextButton.icon(
                  icon: const Icon(Icons.warning_amber, size: 16),
                  onPressed: () => updateHome(() {
                    board.search.clear();
                    board.filter = _Filter.partial;
                  }),
                  label: Text('${failures.length} incomplete'),
                  style: TextButton.styleFrom(foregroundColor: amber),
                ),
            ],
          ),
          if (!api.demo) const ServiceStatus(),
          for (final e in errors) Text(e, style: const TextStyle(color: amber)),
          const SizedBox(height: 10),
          Row(
            children: [
              metric(
                'Running',
                running.length,
                Icons.play_circle_outline,
                sea,
                _Filter.running,
                narrow,
                incomplete: missing('Running'),
              ),
              metric(
                'Queued',
                waiting.length,
                Icons.schedule,
                amber,
                _Filter.queued,
                narrow,
                incomplete: missing('Queue'),
              ),
              metric(
                'Workspaces',
                workspaceCount,
                Icons.layers_outlined,
                blue,
                _Filter.workspaces,
                narrow,
                incomplete: errors.isNotEmpty,
              ),
              metric(
                'Near limit',
                spaces.fold<int>(0, (n, s) => n + s.low.length),
                Icons.pie_chart_outline,
                const Color(0xff7748ac),
                _Filter.limits,
                narrow,
                incomplete: missing('Allocations'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              if (!narrow)
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                ),
              if (!directory)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: const Text('Mine'),
                    selected: board.mine,
                    showCheckmark: true,
                    onSelected: (v) => updateHome(() => board.mine = v),
                  ),
                ),
              if (filter != _Filter.all)
                TextButton(
                  onPressed: () => updateHome(() {
                    board.filter = _Filter.all;
                    board.mine = false;
                    board.search.clear();
                  }),
                  child: const Text('All jobs'),
                ),
              Flexible(
                child: searchBox(
                  board.search,
                  board.focus,
                  directory ? 'Find workspace' : 'Find job, project, GPU or IP',
                ),
              ),
            ],
          ),
          if (narrow)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(label, style: strong),
              ),
            ),
          const SizedBox(height: 10),
          Expanded(
            child: panel(
              length == 0
                  ? Center(
                      child: Text(
                        loading
                            ? 'Checking activity…'
                            : query.isNotEmpty
                            ? 'No matches'
                            : filter == _Filter.limits
                            ? 'No reported allocations near limit'
                            : failures.isNotEmpty || errors.isNotEmpty
                            ? 'No results in the available data'
                            : 'No matching activity',
                        style: const TextStyle(color: muted),
                      ),
                    )
                  : ListView.separated(
                      key: query.isEmpty
                          ? PageStorageKey(('activity', filter))
                          : ValueKey((filter, query)),
                      padding: EdgeInsets.zero,
                      itemCount: length,
                      separatorBuilder: (_, _) =>
                          const Divider(height: 1, color: line),
                      itemBuilder: (_, i) => directory
                          ? spaceRow(shown[i], filter)
                          : runRow(runs[i], narrow),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget spaceRow(_Space s, _Filter filter) => ListTile(
    leading: Icon(
      s.id == null ? Icons.person_outline : Icons.layers_outlined,
      color: blue,
    ),
    title: Text(s.name, style: strong),
    subtitle: Text(
      [
        if (filter != _Filter.limits)
          "${s.problems.contains('Running') ? '—' : s.running.length} running  ·  ${s.problems.contains('Queue') ? '—' : s.waiting.length} queued",
        if (s.problems.isNotEmpty) 'Unavailable · ${s.problems.join(', ')}',
        for (final w in s.low)
          "${w['paysFor']['name']} · ${Allocation.format(Allocation.from(w).fraction! * 100)}% used",
      ].join('\n'),
    ),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => goSpace(s.id, s.name, filter == _Filter.limits ? 4 : 0),
  );
  Widget runRow(_Run r, bool narrow) {
    final (s, j) = r;
    final spec = j['specification'];
    final live = j['status']['state'] == 'RUNNING';
    final info = s.connection(j);
    final timing = live ? remaining(j) : '';
    final extra = [
      if (info.ports.isNotEmpty) info.appPorts,
      if (info.ssh != null) 'SSH ${info.ssh!.split(':').last}',
      if (info.addresses.isNotEmpty) info.publicIps,
    ].join('   ·   ');
    final color = live ? sea : amber;
    final owner = j['owner']?['createdBy'];
    final identity = [
      if (owner is String) owner == api.user ? 'You' : owner.split('#').first,
      '#${j['id']}',
    ].join('  ·  ');
    final dense = board.dense;

    return InkWell(
      key: ValueKey(('open', s.id, j['id'])),
      onTap: () => openRun(s.id, s.name, j, info),
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: dense ? 3 : 9,
          horizontal: narrow ? 10 : 16,
        ),
        child: Row(
          children: [
            Tooltip(
              message: live ? 'Running' : 'Queued',
              child: Icon(
                live ? Icons.play_circle_fill : Icons.schedule_rounded,
                size: 19,
                color: color,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Tooltip(
                          message: jobName(j),
                          child: Text(
                            jobName(j),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: strong,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          identity,
                          style: small,
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    [
                      if (narrow) s.name,
                      if (!dense) spec['application']['name'],
                      machineLabel(j),
                      if (dense && live && extra.isNotEmpty) extra,
                      if (narrow && timing.isNotEmpty) timing,
                    ].join('  ·  '),
                    maxLines: narrow ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: small,
                  ),
                  if (!dense && live && extra.isNotEmpty)
                    Text(
                      extra,
                      style: small,
                      maxLines: narrow ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            if (!narrow) ...[
              SizedBox(
                width: 144,
                child: TextButton(
                  style: TextButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    minimumSize: const Size(40, 30),
                  ),
                  onPressed: () => goSpace(s.id, s.name, 0),
                  child: Text(
                    s.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              SizedBox(
                width: 85,
                child: Column(
                  children: [
                    Text(
                      live ? 'Running' : 'Queued',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                    if (timing.isNotEmpty) Text(timing, style: small),
                  ],
                ),
              ),
            ],
            const Icon(Icons.chevron_right, size: 18, color: muted),
          ],
        ),
      ),
    );
  }
}
