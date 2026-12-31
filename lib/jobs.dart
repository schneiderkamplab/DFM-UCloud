part of 'main.dart';

extension _WorkspaceJobs on _HomeState {
  String jobCount(int n, bool partial) => loading
      ? '…'
      : partial
      ? (n == 0 ? '—' : '$n+')
      : '$n';
  String get workspaceStamp {
    final updated = workspaceUpdated;
    if (errors.isNotEmpty) return 'Partial update';
    if (loading || updated == null) return 'Updating…';
    return 'Updated ${TimeOfDay.fromDateTime(updated).format(context)}';
  }

  Widget jobWorkspaces() {
    final disabled = busy || starting;
    final style = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
    return Tooltip(
      message: 'Switch workspace',
      child: OutlinedButton(
        style: style,
        onPressed: disabled
            ? null
            : () => switchWorkspace(() {}, forJobs: true),
        child: Row(
          children: [
            const Icon(Icons.workspaces_outline, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (MediaQuery.sizeOf(context).width >= 360)
                    Text('Switch workspace', style: small),
                  Text(
                    allJobs ? 'All workspaces' : title,
                    style: strong,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const Icon(Icons.expand_more),
          ],
        ),
      ),
    );
  }

  Widget workspaceJobs(bool wide, String query) {
    final past = section == 1;
    final spaces = allJobs ? workspaceNames : <String?, String>{project: title};
    if (past) {
      return _PastJobs(
        {
          for (final e in spaces.entries)
            e.key: (
              name: e.value,
              history: _views.putIfAbsent(e.key, _WorkspaceView.new).history,
            ),
        },
        viewMemory.history,
        () => updateHome(localSearch.clear),
        api,
        query,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            jobWorkspaces(),
            const SizedBox(height: 6),
            searchBox(localSearch, localFocus, 'Search loaded jobs'),
            if (errors.isNotEmpty) feedNotice(),
          ],
        ),
        showSubmission,
        level: workspaceDetail,
        key: ValueKey((
          project,
          allJobs,
          Object.hashAll(spaces.keys),
          historyRefresh,
        )),
      );
    }
    final sources = allJobs
        ? board.spaces.values
        : [_Space(project, title, jobs, queue, const [], ips, [])];
    final active = activeJobs.active(
      sources,
      query: query,
      revision: generation,
    );
    bool running(ActiveRun r) => r.$2['status']['state'] == 'RUNNING';
    final matches = activeJobs.matches(active);
    final missed = allJobs
        ? [
            for (final s in sources)
              if (s.problems.contains('Running') ||
                  s.problems.contains('Queue'))
                s.name,
          ]
        : <String>[];
    final partial = allJobs
        ? missed.isNotEmpty || errors.isNotEmpty
        : failed(WorkspaceSource.running) || failed(WorkspaceSource.queued);
    final n = active.where(running).length;
    final filters = ['All', 'Running', 'Queued'];
    final narrow = MediaQuery.sizeOf(context).width < 700;
    final large = MediaQuery.textScalerOf(context).scale(14) > 17;
    final counts = [
      for (final v in [active.length, n, active.length - n])
        jobCount(v, partial),
    ];
    void status(int i) => updateHome(() {
      activeJobs.clearSubmission();
      activeJobs.status = i == 0 ? null : filters[i];
    });
    final selected = activeJobs.status == null
        ? 0
        : filters.indexOf(activeJobs.status!);
    final applied =
        query.isNotEmpty ||
        activeJobs.status != null ||
        activeJobs.selection != defaultJobSelection;
    final search = LayoutBuilder(
      builder: (c, box) {
        final condensed = box.maxWidth < 540 || large;
        return Row(
          children: [
            Expanded(
              child: searchBox(
                localSearch,
                localFocus,
                large || box.maxWidth < 300
                    ? 'Find job'
                    : 'Find job, app, machine or ID',
              ),
            ),
            const SizedBox(width: 6),
            if (large || box.maxWidth < 300)
              IconButton(
                tooltip: 'Filters & sort',
                onPressed: () => filterActive(activeJobs.runs(sources)),
                icon: Badge(
                  isLabelVisible: activeJobs.selection != defaultJobSelection,
                  child: const Icon(Icons.tune),
                ),
              )
            else
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: condensed ? box.maxWidth * .40 : box.maxWidth * .36,
                ),
                child: Tooltip(
                  message: 'Filters & sort',
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: Size(0, _hitHeight(context, 40)),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => filterActive(activeJobs.runs(sources)),
                    icon: const Icon(Icons.tune),
                    label: Text(
                      activeJobs.selection == defaultJobSelection
                          ? 'Filters & sort'
                          : _describe([
                              activeJobs.selection.owner,
                              if (activeJobs.selection.days > 0)
                                '${activeJobs.selection.days}d',
                              activeJobs.selection.order,
                            ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            if (!workspaceDetail.basic && matches.length > 1)
              if (condensed)
                IconButton(
                  tooltip: 'Select jobs',
                  onPressed: busy ? null : () => reviewSelection(matches),
                  icon: const Icon(Icons.checklist),
                )
              else
                TextButton.icon(
                  onPressed: busy ? null : () => reviewSelection(matches),
                  icon: const Icon(Icons.checklist),
                  label: const Text('Select jobs'),
                ),
          ],
        );
      },
    );
    final controls = <Widget>[
      if (!large && MediaQuery.sizeOf(context).width >= 1080)
        Row(
          children: [
            Expanded(flex: 2, child: jobWorkspaces()),
            const SizedBox(width: 10),
            Expanded(flex: 4, child: search),
          ],
        )
      else ...[
        jobWorkspaces(),
        const SizedBox(height: 6),
        search,
      ],
      if (errors.isNotEmpty) feedNotice(),
      if (widget.automaticGuides &&
          !api.demo &&
          !loading &&
          !partial &&
          workspaceUpdated != null &&
          localSearch.text.isEmpty)
        if (sources.every((s) => s.running.isEmpty && s.waiting.isEmpty))
          tip(Guide.launch)
        else if (n > 0)
          tip(Guide.connect),
      ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: large || MediaQuery.sizeOf(context).width < 360
              ? DropdownButtonFormField<int>(
                  initialValue: selected,
                  key: ValueKey(selected),
                  isExpanded: true,
                  decoration: const InputDecoration(isDense: true),
                  items: [
                    for (final (i, label) in filters.indexed)
                      DropdownMenuItem(
                        value: i,
                        child: Text('$label · ${counts[i]}'),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) status(v);
                  },
                )
              : Row(
                  children: [
                    for (final (i, label) in filters.indexed)
                      Expanded(
                        child: TextButton(
                          style: TextButton.styleFrom(
                            backgroundColor: selected == i
                                ? Theme.of(context).colorScheme.primary
                                : Colors.transparent,
                            foregroundColor: selected == i
                                ? Theme.of(context).colorScheme.onPrimary
                                : blue,
                            minimumSize: Size(0, _hitHeight(context, 38)),
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                          onPressed: () => status(i),
                          child: Semantics(
                            selected: selected == i,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Flexible(child: Text(label)),
                                Text(' ${counts[i]}'),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
        if (applied)
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final value in [
                if (query.isNotEmpty) query,
                ?activeJobs.status,
                ?activeJobs.selection.owner,
                if (activeJobs.selection.days > 0)
                  '${activeJobs.selection.days}d',
                if (narrow && activeJobs.selection.order != 'Default')
                  activeJobs.selection.order,
              ])
                Chip(label: Text(value, overflow: TextOverflow.ellipsis)),
              TextButton(
                onPressed: () => updateHome(() {
                  activeJobs.status = null;
                  activeJobs.selection = defaultJobSelection;
                  localSearch.clear();
                }),
                child: const Text('Clear all filters'),
              ),
            ],
          ),
        if (missed.isNotEmpty)
          SettingNotice(
            'Incomplete job lists · ${missed.join(", ")}',
            warning: true,
          ),
        if (allJobs)
          Text(
            loading
                ? '${board.done} of ${spaces.length} checked'
                : '${spaces.length} workspaces',
            style: small,
          ),
        if (matches.isEmpty && !loading)
          Text(
            partial
                ? 'Job list incomplete'
                : query.isEmpty && activeJobs.status == null
                ? 'No active jobs to display'
                : 'No matching jobs',
          ),
      ],
    ];
    return ListView.builder(
      key: PageStorageKey((
        project,
        allJobs,
        tab,
        section,
        activeJobs.status,
        activeJobs.submitted,
      )),
      padding: EdgeInsets.all(wide ? 16 : 8),
      itemCount: 1 + matches.length,
      itemBuilder: (_, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: controls,
          );
        }
        final (s, j) = matches[index - 1];
        return KeyedSubtree(
          key: ValueKey((s.id, j['id'])),
          child: activeJob(j, space: allJobs ? s : null),
        );
      },
    );
  }

  Widget activeJob(Json job, {_Space? space}) {
    final scope = space == null ? project : space.id;
    final label = space?.name ?? title;
    final String id = job['id'];
    final spec = job['specification'];
    final running = job['status']['state'] == 'RUNNING';
    final info = space?.connection(job) ?? connectionsFor(job);
    JobConnections? current() {
      if (!mounted || api.closed) return null;
      if (space != null) {
        final fresh = board.spaces[scope];
        final match = fresh?.running.where((j) => j['id'] == id).firstOrNull;
        return match == null ? null : fresh!.connection(match);
      }
      if (scope != project) return null;
      for (final j in jobs) {
        if (j['id'] == id) return connectionsFor(j);
      }
      return null;
    }

    void details() => openRun(scope, label, job, info);
    final time = remaining(job);
    final expandedSet = _views.putIfAbsent(scope, _WorkspaceView.new).expanded;
    final expanded = expandedSet.contains(id);
    final compact = board.compact(detail);
    final brief = compact && !expanded;
    final showManagement =
        !brief &&
        (navigation.page != WorkspacePage.overview ||
            pinManagement ||
            expanded);
    final owner = job['owner']?['createdBy'];
    final identity = [
      if (!brief || !workspaceDetail.basic) '#$id',
      if (space != null) label,
      if (owner != null && (space != null || brief && owner != api.user))
        owner == api.user ? 'You' : owner,
    ];
    final machine = [
      if (!brief) spec['application']['name'],
      if (!brief || !workspaceDetail.basic) ?spec['product']?['id'],
      if (!running && !brief) queuedHardware(job),
    ];
    void toggleInfo() => updateHome(() {
      if (!expandedSet.remove(id)) expandedSet.add(id);
    });
    final connections = running
        ? jobActions(
            context,
            api,
            scope,
            job,
            info,
            current,
            level: workspaceDetail,
          )
        : <Widget>[];
    final toggle = Semantics(
      label: running
          ? 'Connection addresses and job actions'
          : 'Queue information and job actions',
      expanded: expanded,
      child: IconButton(
        tooltip: expanded ? 'Hide details' : 'Show details',
        onPressed: toggleInfo,
        icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
      ),
    );

    return Padding(
      key: ValueKey((scope, id, running)),
      padding: const EdgeInsets.only(bottom: 7),
      child: panel(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _JobHeader(
                details: compact
                    ? toggle
                    : OutlinedButton(
                        style: _jobButtonStyle(context),
                        onPressed: details,
                        child: const Text('Details'),
                      ),
                summary: (trailing) => InkWell(
                  key: ValueKey(('open', scope, id)),
                  onTap: details,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: _hitHeight(context, 34),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          sideBySide &&
                                                  activeJobs.selected ==
                                                      (scope: scope, id: id) &&
                                                  activeJobs.selected !=
                                                      activeJobs.submitted
                                              ? '✓ ${jobName(job)}'
                                              : jobName(job),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: strong.copyWith(fontSize: 16),
                                        ),
                                      ),
                                      if (compact)
                                        const Tooltip(
                                          message: 'Details',
                                          child: Icon(
                                            Icons.chevron_right,
                                            size: 18,
                                          ),
                                        ),
                                    ],
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: running
                                          ? successTint
                                          : warningTint,
                                      borderRadius: BorderRadius.circular(7),
                                    ),
                                    child: Text(
                                      space != null
                                          ? (running ? 'RUNNING' : 'QUEUED')
                                          : running
                                          ? 'Running'
                                          : 'Queued',
                                      style: small.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: running ? sea : amber,
                                      ),
                                    ),
                                  ),
                                  if (space == null &&
                                      tab == 1 &&
                                      activeJobs.submitted ==
                                          (scope: scope, id: id))
                                    Text(
                                      'Submitted',
                                      style: small.copyWith(
                                        color: blue,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  if (running && time.isNotEmpty)
                                    Text(
                                      time,
                                      style: small.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (trailing != null) ...[
                              const SizedBox(width: 6),
                              trailing,
                            ],
                          ],
                        ),
                      ),
                      if (identity.isNotEmpty || machine.isNotEmpty)
                        Text(
                          [...identity, ...machine].join(' · '),
                          style: small,
                        ),
                    ],
                  ),
                ),
                actions: brief && connections.isEmpty
                    ? null
                    : Wrap(
                        spacing: 8,
                        runSpacing: 3,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ...connections,
                          if (showManagement)
                            Wrap(
                              spacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (running && !_readOnlyJob(job))
                                  OutlinedButton(
                                    style: _jobButtonStyle(context),
                                    onPressed: () async {
                                      final changed = await reviewRuntime(
                                        context,
                                        api,
                                        scope,
                                        label,
                                        id,
                                        authorized: () => current() != null,
                                      );
                                      if (mounted && changed != null) {
                                        board.checked = null;
                                        load();
                                      }
                                    },
                                    child: const Text('Adjust time'),
                                  ),
                                OutlinedButton(
                                  style: _jobButtonStyle(context),
                                  onPressed: () async {
                                    final result = await cloneJob(
                                      context,
                                      api,
                                      scope,
                                      label,
                                      job,
                                    );
                                    if (mounted && result != null) {
                                      showSubmission(scope, label, result);
                                    }
                                  },
                                  child: const Text('Clone'),
                                ),
                              ],
                            ),
                          if (!compact)
                            OutlinedButton(
                              style: _jobButtonStyle(context),
                              onPressed: toggleInfo,
                              child: Tooltip(
                                message: expanded
                                    ? 'Hide details'
                                    : 'Show details',
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(running ? 'Addresses' : 'Queue info'),
                                    Icon(
                                      expanded
                                          ? Icons.expand_less
                                          : Icons.expand_more,
                                      size: 17,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
              if (expanded && space != null) ...[
                if (info.ssh != null)
                  Text('SSH ${info.ssh!.split(":").last}', style: small),
                TextButton(
                  onPressed: () => goSpace(scope, label, 0),
                  child: Text('Open $label'),
                ),
              ],
              if (expanded) ...[
                Divider(height: 1, color: line),
                if (running)
                  ...connectionRows(
                    context,
                    api,
                    scope,
                    job,
                    info,
                    current,
                    detail: false,
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      'Visible in this workspace · ${QueueDepth.count(space?.waiting ?? queue, queuedMachine(job), spec['replicas'], current: job)?.summary(spec['replicas'], existing: true) ?? 'Queue comparison unavailable'}',
                      style: small,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _JobHeader extends StatelessWidget {
  final Widget Function(Widget?) summary;
  final Widget? details;
  final Widget? actions;
  const _JobHeader({
    required this.summary,
    required this.actions,
    this.details,
  });
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, constraints) {
      if (constraints.maxWidth >= 760 &&
          MediaQuery.textScalerOf(context).scale(14) <= 17) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Expanded(child: summary(null)),
              const SizedBox(width: 12),
              ?details,
              if (details != null) const SizedBox(width: 8),
              if (actions != null)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 425),
                  child: actions,
                ),
            ],
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          summary(details),
          if (actions != null) ...[const SizedBox(height: 6), actions!],
        ],
      );
    },
  );
}
