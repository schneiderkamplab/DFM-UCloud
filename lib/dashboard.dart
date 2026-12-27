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
  Iterable<Json> get low => balances.where((a) => Allocation.from(a).nearLimit);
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
  ({String? id})? selection;
  _Space? get scope => selection == null ? null : spaces[selection!.id];
  set scope(_Space? s) => selection = s == null ? null : (id: s.id);
  final expanded = <(String?, String)>{};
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
      if (errors.isEmpty) {
        _views.removeWhere((id, _) => !directory.containsKey(id));
      }
      if (!directory.containsKey(project) && errors.isEmpty) {
        project = null;
        title = 'My workspace';
      }
      board.spaces.removeWhere((k, v) => !directory.containsKey(k));
      if (board.selection != null &&
          !directory.containsKey(board.selection!.id)) {
        board.scope = null;
      }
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

  Future<_Space?> chooseDestination() {
    final options = board.spaces.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final preferred = board.scope?.id ?? project;
    final first = board.scope ?? board.spaces[preferred];
    if (first != null) {
      options.remove(first);
      options.insert(0, first);
    }
    return showDialog<_Space>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Where should it run?'),
        children: [
          for (final s in options)
            ListTile(
              leading: Icon(
                s.id == null ? Icons.person_outline : Icons.layers_outlined,
              ),
              title: Text(s.name),
              subtitle: s == first
                  ? Text(
                      board.scope == null
                          ? 'Current workspace'
                          : 'Selected on dashboard',
                    )
                  : null,
              onTap: () => Navigator.pop(ctx, s),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Widget activity(bool narrow) {
    final all = board.spaces.values.toList()
      ..sort(
        (a, b) => a.total != b.total
            ? b.total.compareTo(a.total)
            : a.name.compareTo(b.name),
      );
    final filter = board.filter;
    final directory = [
      _Filter.limits,
      _Filter.workspaces,
      _Filter.partial,
    ].contains(filter);
    final spaces = board.scope == null || filter == _Filter.workspaces
        ? all
        : [board.scope!];
    final failures = spaces.where((s) => s.problems.isNotEmpty).toList();
    bool missing(String k) =>
        loading ||
        errors.isNotEmpty ||
        failures.any((s) => s.problems.contains(k));
    final low = spaces.fold<int>(0, (n, s) => n + s.low.length);
    final query = board.search.text.trim().toLowerCase();
    bool fits(String text) => text.toLowerCase().contains(query);
    bool matches(_Space s, Json j) {
      if (board.mine && j['owner']?['createdBy'] != api.user) return false;
      return _jobMatches(j, query, s.name, s.connection(j));
    }

    final running = <_Run>[
      for (final s in spaces)
        for (final j in s.running)
          if (matches(s, j)) (s, j),
    ];
    final waiting = <_Run>[
      for (final s in spaces)
        for (final j in s.waiting)
          if (matches(s, j)) (s, j),
    ];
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
      _Filter.limits => 'Allocations at 90% or more',
      _Filter.workspaces => 'Workspaces',
      _Filter.partial => 'Incomplete data',
      _ => 'Active jobs',
    };
    final stamp = board.checked == null
        ? ''
        : TimeOfDay.fromDateTime(board.checked!).format(context);
    void change(_Filter f) => updateHome(() {
      if (directory ||
          [_Filter.workspaces, _Filter.limits, _Filter.partial].contains(f)) {
        board.search.clear();
      }
      board.filter = f;
    });
    String count(int n, bool partial) =>
        partial ? (n == 0 ? '—' : '$n+') : '$n';
    Widget segment(_Filter f, String name, int n, bool partial) {
      final selected = filter == f;
      return Expanded(
        child: Semantics(
          selected: selected,
          button: true,
          child: Material(
            color: selected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            child: InkWell(
              onTap: () => change(f),
              borderRadius: BorderRadius.circular(9),
              child: Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: DefaultTextStyle(
                    style: strong.copyWith(
                      color: selected ? blue : muted,
                      fontSize: 13,
                    ),
                    child: Row(
                      children: [
                        Text(name),
                        const SizedBox(width: 6),
                        Text(count(n, partial)),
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

    final segments = Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xffdfe7f1),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: [
          segment(
            _Filter.all,
            'All',
            running.length + waiting.length,
            missing('Running') || missing('Queue'),
          ),
          segment(
            _Filter.running,
            'Running',
            running.length,
            missing('Running'),
          ),
          segment(_Filter.queued, 'Queued', waiting.length, missing('Queue')),
        ],
      ),
    );
    final search = Row(
      children: [
        Expanded(
          child: searchBox(
            board.search,
            board.focus,
            directory ? 'Find workspace' : 'Job, workspace, GPU or IP',
          ),
        ),
        if (!directory) ...[
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('Mine'),
            selected: board.mine,
            onSelected: (v) => updateHome(() => board.mine = v),
          ),
        ],
      ],
    );
    final groups = [
      if (filter != _Filter.queued && running.isNotEmpty)
        ('Running', running, sea, missing('Running')),
      if (filter != _Filter.running && waiting.isNotEmpty)
        ('Queued', waiting, amber, missing('Queue')),
    ];
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: narrow ? 12 : 22),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 12),
                    panel(
                      Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: PopupMenuButton<int>(
                                  tooltip: 'Filter by workspace',
                                  onSelected: (i) => updateHome(() {
                                    board.scope = i == 0 ? null : all[i - 1];
                                    if (directory) board.filter = _Filter.all;
                                  }),
                                  itemBuilder: (_) => [
                                    for (int i = 0; i <= all.length; i++)
                                      CheckedPopupMenuItem(
                                        value: i,
                                        checked: i == 0
                                            ? board.scope == null
                                            : board.scope == all[i - 1],
                                        child: Text(
                                          i == 0
                                              ? 'All workspaces'
                                              : all[i - 1].name,
                                        ),
                                      ),
                                  ],
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.layers_outlined,
                                          color: blue,
                                          size: 19,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      board.scope?.name ??
                                                          'All workspaces ($workspaceCount)',
                                                      style: strong,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                  const Icon(
                                                    Icons.expand_more,
                                                    size: 17,
                                                  ),
                                                ],
                                              ),
                                              Text(
                                                loading
                                                    ? 'Checking ${board.done} of $workspaceCount'
                                                    : 'Updated $stamp',
                                                style: small,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Workspaces',
                                icon: const Icon(Icons.list_alt, size: 20),
                                onPressed: () => change(_Filter.workspaces),
                              ),
                            ],
                          ),
                          const Divider(height: 1, color: line),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (low > 0)
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      foregroundColor: amber,
                                    ),
                                    onPressed: () => change(_Filter.limits),
                                    icon: const Icon(
                                      Icons.warning_amber,
                                      size: 18,
                                    ),
                                    label: Text(
                                      "${count(low, missing('Allocations'))} ${low == 1 ? 'allocation' : 'allocations'} near limit",
                                    ),
                                  )
                                else
                                  Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          missing('Allocations')
                                              ? Icons.info_outline
                                              : Icons.check_circle_outline,
                                          size: 17,
                                          color: missing('Allocations')
                                              ? muted
                                              : sea,
                                        ),
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: Text(
                                            missing('Allocations')
                                                ? 'Allocation check incomplete'
                                                : 'No allocations near limit',
                                            style: small,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (failures.isNotEmpty)
                                  TextButton(
                                    onPressed: () => change(_Filter.partial),
                                    style: TextButton.styleFrom(
                                      foregroundColor: amber,
                                    ),
                                    child: Text(
                                      '${failures.length} incomplete',
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!api.demo) const ServiceStatus(),
                    for (final e in errors)
                      Text(e, style: const TextStyle(color: amber)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            label,
                            style: strong.copyWith(fontSize: 17),
                          ),
                        ),
                        if (directory)
                          TextButton(
                            onPressed: () => change(_Filter.all),
                            child: const Text('All jobs'),
                          )
                        else
                          IconButton(
                            tooltip: board.dense
                                ? 'Show expanded rows'
                                : 'Show compact rows',
                            icon: Icon(
                              board.dense
                                  ? Icons.view_agenda_outlined
                                  : Icons.density_small,
                              size: 18,
                              color: muted,
                            ),
                            onPressed: () =>
                                updateHome(() => board.dense = !board.dense),
                          ),
                      ],
                    ),
                    if (directory)
                      search
                    else if (narrow) ...[
                      segments,
                      const SizedBox(height: 6),
                      search,
                    ] else
                      Row(
                        children: [
                          Expanded(child: segments),
                          const SizedBox(width: 14),
                          Expanded(child: search),
                        ],
                      ),
                    const SizedBox(height: 10),
                    if (!loading &&
                        (directory ? shown.isEmpty : groups.isEmpty) &&
                        (query.isNotEmpty ||
                            board.mine ||
                            filter != _Filter.all ||
                            board.scope != null))
                      TextButton(
                        onPressed: () => updateHome(() {
                          board.search.clear();
                          board.mine = false;
                          board.filter = _Filter.all;
                          board.scope = null;
                        }),
                        child: const Text('Clear all filters'),
                      ),
                    if (directory ? shown.isEmpty : groups.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Center(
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
                            style: small,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (directory)
                SliverList.builder(
                  itemCount: shown.length,
                  itemBuilder: (_, i) => panel(spaceRow(shown[i], filter)),
                )
              else
                for (final (name, runs, color, partial) in groups) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Text(
                        '${name.toUpperCase()} · ${count(runs.length, partial)}',
                        style: small.copyWith(
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.2,
                          color: color,
                        ),
                      ),
                    ),
                  ),
                  SliverList.builder(
                    itemCount: runs.length,
                    itemBuilder: (_, i) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: panel(runRow(runs[i], narrow)),
                    ),
                  ),
                ],
              const SliverToBoxAdapter(child: SizedBox(height: 20)),
            ],
          ),
        ),
      ],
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

    final owner = j['owner']?['createdBy'];
    final identity = [
      if (owner is String) owner == api.user ? 'You' : owner.split('#').first,
      '#${j['id']}',
    ].join('  ·  ');
    final dense = board.dense;

    final key = (s.id, j['id'] as String);
    final expanded = board.expanded.contains(key);
    JobConnections? current() {
      if (!mounted) return null;
      final space = board.spaces[s.id];
      final fresh = space?.running.where((e) => e['id'] == key.$2).firstOrNull;
      return fresh == null ? null : space!.connection(fresh);
    }

    final actions = live
        ? jobActions(context, api, s.id, j, info, current)
        : <Widget>[];
    final details = [
      spec['application']['name'],
      machineLabel(j),
      if (timing.isNotEmpty) timing,
    ].join(' · ');
    final controls = Wrap(
      spacing: 6,
      children: [
        ...actions,
        if (extra.isNotEmpty || dense)
          IconButton(
            tooltip: expanded ? 'Hide details' : 'Show details',
            icon: Icon(
              expanded ? Icons.expand_less : Icons.expand_more,
              size: 19,
            ),
            onPressed: () => updateHome(() {
              if (expanded) {
                board.expanded.remove(key);
              } else {
                board.expanded.add(key);
              }
            }),
          )
        else
          const Icon(Icons.chevron_right, size: 19, color: muted),
      ],
    );
    final stack =
        narrow && MediaQuery.sizeOf(context).width < 355 && actions.isNotEmpty;
    return InkWell(
      key: ValueKey(('open', s.id, j['id'])),
      onTap: () => openRun(s.id, s.name, j, info),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: narrow ? 10 : 16,
          vertical: dense ? 3 : 10,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        jobName(j),
                        style: strong,
                        maxLines: dense ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${s.name} · $identity',
                        style: small,
                        maxLines: dense ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (!dense && !narrow) Text(details, style: small),
                    ],
                  ),
                ),
                if (!stack) controls,
              ],
            ),
            if (stack) controls,
            if (expanded) ...[
              const Divider(color: line),
              if (dense || narrow) Text(details, style: small),
              if (extra.isNotEmpty) Text(extra, style: small),
              TextButton(
                onPressed: () => goSpace(s.id, s.name, 0),
                child: Text('Open ${s.name}'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
