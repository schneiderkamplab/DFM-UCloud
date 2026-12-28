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
    final picker = Tooltip(
      message: 'Switch workspace',
      child: OutlinedButton(
        style: style,
        onPressed: disabled ? null : () => switchWorkspace(() {}),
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
                    title,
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
    if (workspaceCount < 2) return picker;
    final all = OutlinedButton.icon(
      style: style,
      onPressed: disabled
          ? null
          : () {
              board.scope = null;
              board.filter = _Filter.all;
              board.mine = false;
              board.search.clear();
              navigate(3);
            },
      icon: const Icon(Icons.view_list_outlined, size: 20),
      label: const Text('All workspaces'),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth <
            366 * MediaQuery.textScalerOf(context).scale(14) / 14) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [picker, const SizedBox(height: 8), all],
          );
        }
        return Row(
          children: [
            Expanded(child: picker),
            const SizedBox(width: 10),
            all,
          ],
        );
      },
    );
  }

  Widget workspaceJobs(bool wide, String query) {
    final past = jobFilter == 'Past';
    final active = [
      if (jobFilter != 'Queued') ...jobs,
      if (jobFilter != 'Running') ...queue,
    ];
    final matches = active
        .where((job) => _jobMatches(job, query, title, connectionsFor(job)))
        .toList();
    final recent = matches.indexWhere((j) => j['id'] == submittedId);
    if (recent > 0) matches.insert(0, matches.removeAt(recent));
    final partial =
        (jobFilter != 'Queued' && failed('Jobs')) ||
        (jobFilter != 'Running' && failed('Queue'));
    final filters = <String, String>{
      'Active': jobCount(
        jobs.length + queue.length,
        failed('Jobs') || failed('Queue'),
      ),
      'Running': jobCount(jobs.length, failed('Jobs')),
      'Queued': jobCount(queue.length, failed('Queue')),
      'Past': '',
    };
    return ListView(
      key: PageStorageKey((project, tab, jobFilter, submittedId)),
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
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 540),
            decoration: BoxDecoration(
              color: groupTint,
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.all(4),
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceEvenly,
              spacing: 2,
              runSpacing: 3,
              children: [
                for (final e in filters.entries)
                  _jobFilter(
                    e.key,
                    e.value,
                    () => updateHome(() {
                      historyVisited = historyVisited || past;
                      submittedId = null;
                      jobFilter = e.key == 'Active' ? null : e.key;
                    }),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (past || historyVisited)
          Visibility(
            visible: past,
            maintainState: true,
            child: _PastJobs(
              viewMemory.history,
              () => updateHome(pastSearch.clear),
              api,
              project,
              title,
              pastSearch.text.trim().toLowerCase(),
              past
                  ? searchBox(pastSearch, localFocus, 'Search loaded jobs')
                  : const SizedBox.shrink(),
              (id) => showSubmission(project, title, id),
              key: ValueKey((project, historyRefresh)),
            ),
          ),
        if (!past) ...[
          searchBox(localSearch, localFocus, 'Find job, app, machine or ID'),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 10,
              children: [
                Text(
                  "${jobFilter ?? 'Active jobs'} · ${jobCount(matches.length, partial)}",
                  style: strong,
                ),
                Text(workspaceStamp, style: small),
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
              (query.isNotEmpty || jobFilter != null))
            TextButton(
              onPressed: () => updateHome(() {
                jobFilter = null;
                localSearch.clear();
              }),
              child: const Text('Clear all filters'),
            ),
          for (final j in matches) activeJob(j),
        ],
      ],
    );
  }

  Widget _jobFilter(String name, String count, VoidCallback choose) {
    final selected = (jobFilter ?? 'Active') == name;
    return Semantics(
      selected: selected,
      child: TextButton(
        style: TextButton.styleFrom(
          backgroundColor: selected ? surfaceCard : Colors.transparent,
          foregroundColor: selected ? blue : muted,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: Size(48, _hitHeight(context, 38)),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: small.copyWith(fontWeight: FontWeight.w600, fontSize: 13),
        ),
        onPressed: choose,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) const Icon(Icons.check, size: 14),
            Text(name),
            if (count.isNotEmpty) Text(' $count'),
          ],
        ),
      ),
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
                details: OutlinedButton(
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
                                  Text(
                                    sideBySide &&
                                            id == selectedJob &&
                                            id != submittedId
                                        ? '✓ ${jobName(job)}'
                                        : jobName(job),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: strong.copyWith(fontSize: 16),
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
                    Wrap(
                      spacing: 10,
                      runSpacing: 2,
                      children: [
                        Text(
                          [
                            '#$id',
                            if (space != null) label,
                            if (space != null &&
                                job['owner']?['createdBy'] != null)
                              job['owner']['createdBy'] == api.user
                                  ? 'You'
                                  : job['owner']['createdBy'],
                          ].join(' · '),
                          style: small,
                        ),
                        Text(
                          [
                            if (space == null || !board.dense)
                              spec['application']['name'],
                            ?spec['product']?['id'],
                            if (!running) queuedHardware(job),
                          ].join(' · '),
                          style: small,
                        ),
                      ],
                    ),
                  ],
                ),
                actions: Wrap(
                  spacing: 8,
                  runSpacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (running)
                      ...jobActions(context, api, scope, job, info, current),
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
                    OutlinedButton(
                      style: _jobButtonStyle(context),
                      onPressed: () => updateHome(() {
                        if (expanded) {
                          expandedSet.remove(id);
                        } else {
                          expandedSet.add(id);
                        }
                      }),
                      child: Tooltip(
                        message: expanded ? 'Hide details' : 'Show details',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(running ? 'Addresses' : 'Queue info'),
                            Icon(
                              expanded ? Icons.expand_less : Icons.expand_more,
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
  final Widget actions;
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
        children: [summary(details), const SizedBox(height: 6), actions],
      );
    },
  );
}
