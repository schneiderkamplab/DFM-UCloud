part of 'main.dart';

extension _WorkspaceJobs on _HomeState {
  String jobCount(int n, bool partial) => loading
      ? '…'
      : partial
      ? (n == 0 ? '—' : '$n+')
      : '$n';
  String get workspaceStamp {
    final updated = workspaceUpdated;
    if (loading || updated == null) return 'Updating…';
    if (errors.isNotEmpty) return 'Partial update';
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
    final spaces = <String?, String>{
      if (!allJobs)
        project: title
      else ...{
        if (api.personalAvailable) null: 'My workspace',
        for (final p in projects) p['id']: p['specification']['title'],
      },
    };
    final sources = allJobs
        ? board.spaces.values
        : [_Space(project, title, jobs, queue, const [], ips, [])];
    final active = <_Run>[
      for (final s in sources)
        for (final j in [...s.running, ...s.waiting])
          if (_jobMatches(
            j,
            query,
            s.name,
            allJobs ? s.connection(j) : connectionsFor(j),
          ))
            (s, j),
    ];
    filterSort(active);
    bool running(_Run r) => r.$2['status']['state'] == 'RUNNING';
    final matches = active
        .where(
          (r) => jobFilter == null || running(r) == (jobFilter == 'Running'),
        )
        .toList();
    final recent = matches.indexWhere(
      (r) => r.$1.id == project && r.$2['id'] == submittedId,
    );
    if (recent > 0) matches.insert(0, matches.removeAt(recent));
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
        : failed('Jobs') || failed('Queue');
    final n = active.where(running).length;
    final filters = ['All', 'Running', 'Queued'];
    return ListView(
      key: PageStorageKey((
        project,
        allJobs,
        tab,
        section,
        jobFilter,
        submittedId,
      )),
      padding: EdgeInsets.all(wide ? 22 : 12),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: jobWorkspaces(),
          ),
        ),
        const SizedBox(height: 12),
        for (final e in errors) Text(e, style: TextStyle(color: amber)),
        if (widget.automaticGuides &&
            !api.demo &&
            !past &&
            !loading &&
            !partial &&
            workspaceUpdated != null &&
            localSearch.text.isEmpty)
          if (sources.every((s) => s.running.isEmpty && s.waiting.isEmpty))
            tip(Guide.launch)
          else if (n > 0)
            tip(Guide.connect),
        if (past)
          _PastJobs(
            {
              for (final e in spaces.entries)
                e.key: (
                  name: e.value,
                  history: _views
                      .putIfAbsent(e.key, _WorkspaceView.new)
                      .history,
                ),
            },
            viewMemory.history,
            () => updateHome(localSearch.clear),
            api,
            query,
            searchBox(localSearch, localFocus, 'Search loaded jobs'),
            showSubmission,
            level: workspaceDetail,
            key: ValueKey((
              project,
              allJobs,
              Object.hashAll(spaces.keys),
              historyRefresh,
            )),
          )
        else ...[
          searchBox(localSearch, localFocus, 'Find job, app, machine or ID'),
          Subtabs(
            filters,
            jobFilter == null ? 0 : filters.indexOf(jobFilter!),
            (i) => updateHome(() {
              submittedId = null;
              jobFilter = i == 0 ? null : filters[i];
            }),
            counts: [
              for (final v in [active.length, n, active.length - n])
                jobCount(v, partial),
            ],
          ),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => filterActive([
                  for (final s in sources)
                    for (final j in [...s.running, ...s.waiting]) (s, j),
                ]),
                icon: const Icon(Icons.tune),
                label: Text(
                  jobSelection == _initialSelection
                      ? 'Filters & sort'
                      : _describe([
                          jobSelection.owner,
                          if (jobSelection.days > 0) '${jobSelection.days}d',
                          jobSelection.order,
                        ]),
                ),
              ),
              if (!workspaceDetail.basic && matches.length > 1)
                OutlinedButton.icon(
                  onPressed: busy ? null : () => reviewSelection(matches),
                  icon: const Icon(Icons.checklist),
                  label: const Text('Select jobs'),
                ),
            ],
          ),
          if (missed.isNotEmpty)
            SettingNotice(
              'Incomplete job lists · ${missed.join(", ")}',
              warning: true,
            ),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 10,
              children: [
                Text(
                  "${jobFilter ?? 'Active jobs'} · ${jobCount(matches.length, partial)}",
                  style: strong,
                ),
                Text(
                  allJobs
                      ? (loading
                            ? '${board.done} of ${spaces.length} checked'
                            : '${spaces.length} workspaces')
                      : workspaceStamp,
                  style: small,
                ),
              ],
            ),
          ),
          if (matches.isEmpty && !loading)
            Text(
              partial
                  ? 'Job list incomplete'
                  : query.isEmpty && jobFilter == null
                  ? 'No active jobs to display'
                  : 'No matching jobs',
            ),
          if (matches.isEmpty &&
              !loading &&
              (query.isNotEmpty ||
                  jobFilter != null ||
                  jobSelection != _initialSelection))
            TextButton(
              onPressed: () => updateHome(() {
                jobFilter = null;
                jobSelection = _initialSelection;
                localSearch.clear();
              }),
              child: const Text('Clear all filters'),
            ),
          for (final (s, j) in matches) activeJob(j, space: allJobs ? s : null),
        ],
      ],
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
    final compact = tab == 3 ? board.compact(detail) : !workspaceDetail.full;
    final brief = compact && !expanded;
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
    final toggle = IconButton(
      tooltip: expanded ? 'Hide details' : 'Show details',
      onPressed: toggleInfo,
      icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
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
                summary: (trailing) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      key: ValueKey(('open', scope, id)),
                      onTap: details,
                      child: ConstrainedBox(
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
                                                  id == selectedJob &&
                                                  scope == selectedScope &&
                                                  id != submittedId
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
                                      id == submittedId)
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
                    ),
                    if (identity.isNotEmpty || machine.isNotEmpty)
                      Text([...identity, ...machine].join(' · '), style: small),
                  ],
                ),
                actions: brief && connections.isEmpty
                    ? null
                    : Wrap(
                        spacing: 8,
                        runSpacing: 3,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ...connections,
                          if (!brief)
                            Wrap(
                              spacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (running)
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
