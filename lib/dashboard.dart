part of 'main.dart';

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

typedef _Space = SpaceSnapshot;

enum _Filter { all, running, queued, limits, workspaces, partial }

typedef _Run = (_Space, Json);

class _Board {
  final data = DashboardSnapshot();
  Map<String?, _Space> get spaces => data.spaces;
  ({String? id})? selection;
  _Space? get scope => selection == null ? null : spaces[selection!.id];
  set scope(_Space? s) => selection = s == null ? null : (id: s.id);
  final expanded = <(String?, String)>{};
  final search = TextEditingController();
  final focus = FocusNode();
  _Filter filter = _Filter.all;
  DateTime? checked;
  String? directoryError, removedWorkspace;

  bool mine = false;
  final density = <InterfaceDetail, bool>{};
  bool compact(InterfaceDetail level) => density[level] ?? !level.full;
  int done = 0;
  void dispose() {
    data.invalidate();
    search.dispose();
    focus.dispose();
  }
}

extension _Global on _HomeState {
  Future<void> gather(int ticket) async {
    final user = api.user;
    bool valid() =>
        mounted && generation == ticket && api.user == user && !api.closed;
    final cycle = board.data.begin(api);
    final result = await board.data.directory(api);
    final list = result.directory;
    if (list == null) {
      final e = result.error!;
      if (valid()) {
        updateHome(() {
          board.directoryError = message(e);
          errors.add('Projects • ${board.directoryError}');
          dashboardReady = false;
          loading = false;
        });
      }
      return;
    }
    if (!valid()) return;
    projects = list;
    final directory = workspaceNames;
    updateHome(() {
      board.directoryError = null;
      navigation.retain(directory);
      expandedPages.removeWhere((key) => !directory.containsKey(key.$1));
      board.expanded.removeWhere((key) => !directory.containsKey(key.$1));
      if (fileClipboard.project != null &&
          !directory.containsKey(fileClipboard.project)) {
        fileClipboard.paths.clear();
      }
      if (!directory.containsKey(project)) {
        project = directory.keys.firstOrNull;
        title = directory[project] ?? 'My workspace';
        selectedJob = null;
        jobs = [];
        queue = [];
        ips = [];
        balances = [];
        status = {};
        navigation.resetHistory();
      }
      if (board.selection != null &&
          !directory.containsKey(board.selection!.id)) {
        board.removedWorkspace = board.scope?.name ?? 'The selected workspace';
        board.scope = null;
      }
      board.spaces.removeWhere((k, v) => !directory.containsKey(k));
      if (selectedJob != null && !directory.containsKey(selectedScope)) {
        selectedJob = null;
      }
      board.done = 0;
      dashboardReady = true;
    });
    if (errors.isEmpty && await resumeLocation(directory, ticket)) return;
    await resumeSharing();
    final jobsOnly = globalJobs;
    await board.data.refresh(api, directory, cycle, (complete) {
      if (valid()) {
        updateHome(() {
          if (complete) board.done++;
        });
      }
    }, wallets: !jobsOnly);
    if (valid()) {
      updateHome(() {
        loading = false;
        board.checked = jobsOnly ? null : DateTime.now();
        if (board.filter == _Filter.partial &&
            board.spaces.values.every((s) => s.problems.isEmpty)) {
          board.filter = _Filter.all;
        }
      });
    }
  }

  bool get directoryUnavailable =>
      (tab == 3 || globalJobs) && board.directoryError != null;

  Widget directoryRecovery() {
    final last = board.checked;
    final scope = board.scope?.name;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 32),
            const SizedBox(height: 12),
            Text('Could not refresh workspaces', style: strong),
            if (scope != null) Text('Selected workspace · $scope'),
            if (last != null)
              Text(
                'Last update · ${TimeOfDay.fromDateTime(last).format(context)}',
              ),
            Text(board.directoryError!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: loading ? null : refreshWorkspace,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Future<_Space?> chooseDestination() async {
    if (directoryUnavailable) return null;
    final id = await _workspacePicker(
      context,
      {for (final s in board.spaces.values) s.id ?? '': s.name},
      board.scope?.id ?? (board.scope != null ? '' : project ?? ''),
      'Where should it run?',
      note: board.scope == null ? 'Current workspace' : 'Selected on dashboard',
    );
    return id == null ? null : board.spaces[id.isEmpty ? null : id];
  }

  Widget activity(bool narrow) {
    final dense = board.compact(detail);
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
            color: selected ? surfaceCard : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            child: InkWell(
              onTap: () => change(f),
              borderRadius: BorderRadius.circular(9),
              child: Container(
                constraints: BoxConstraints(minHeight: _hitHeight(context, 42)),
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
        color: groupTint,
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
      scrollCacheExtent: const ScrollCacheExtent.pixels(1200),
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
                    if (board.removedWorkspace case final String removed)
                      ListTile(
                        title: Text(
                          '$removed is no longer available. Showing all workspaces.',
                        ),
                        trailing: IconButton(
                          tooltip: 'Dismiss',
                          icon: const Icon(Icons.close),
                          onPressed: () =>
                              updateHome(() => board.removedWorkspace = null),
                        ),
                      ),
                    if (!api.demo)
                      ExpansionTile(
                        title: const Text(
                          'Invitations, applications and tasks',
                        ),
                        children: [dashboardInbox()],
                      ),
                    panel(
                      Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: PopupMenuButton<int>(
                                  tooltip: 'Filter by workspace',
                                  onSelected: (i) => updateHome(() {
                                    board.removedWorkspace = null;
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
                                        Icon(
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
                                                    : failures.isNotEmpty
                                                    ? 'Partial update'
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
                          Divider(height: 1, color: line),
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
                      Text(e, style: TextStyle(color: amber)),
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
                            tooltip: dense
                                ? 'Show expanded rows'
                                : 'Show compact rows',
                            icon: Icon(
                              dense
                                  ? Icons.view_agenda_outlined
                                  : Icons.density_small,
                              size: 18,
                              color: muted,
                            ),
                            onPressed: () => setCompact(!dense),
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
                      child: activeJob(runs[i].$2, space: runs[i].$1),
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
    onTap: () {
      if (filter == _Filter.limits) {
        final memory = _views.putIfAbsent(s.id, _WorkspaceView.new);
        memory.balance = _BalanceFilter.limits;
        memory.provider = null;
        memory.search.remove(4);
      }
      goSpace(s.id, s.name, filter == _Filter.limits ? 4 : 0);
    },
  );
}
