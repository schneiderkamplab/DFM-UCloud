part of 'main.dart';

bool _jobMatches(
  Json job,
  String query,
  String workspace, [
  JobConnections? connection,
]) => RegExp(r'^#\d+$').hasMatch(query)
    ? '${job['id']}' == query.substring(1)
    : [
            workspace,
            job['owner']?['createdBy'] ?? '',
            job['specification']?['hostname'] ?? '',
            job['specification']?['application']?['version'] ?? '',
            connection?.ssh ?? '',
            connection?.publicIps ?? '',
            jobName(job),
            machineLabel(job),
            job['specification']['application']['name'],
            job['id'],
            job['status']['state'],
            _pastStates[job['status']['state']] ?? '',
          ]
          .join(' ')
          .toLowerCase()
          .contains(query.replaceFirst(RegExp(r'^#(?=\d)'), ''));

const _pastStates = {
  'SUCCESS': 'Completed',
  'FAILURE': 'Failed',
  'EXPIRED': 'Expired',
};

typedef _HistoryScope = ({String name, _History history});
typedef _PastEntry = ({String? scope, String label, Json job});

class _PastJobs extends StatefulWidget {
  final Map<String?, _HistoryScope> spaces;
  final InterfaceDetail level;
  final _History filters;
  final VoidCallback clear;
  final Cloud api;
  final String query;
  final Widget search;
  final void Function(String?, String, String) submitted;
  const _PastJobs(
    this.spaces,
    this.filters,
    this.clear,
    this.api,
    this.query,
    this.search,
    this.submitted, {
    required this.level,
    required super.key,
  });
  @override
  State<_PastJobs> createState() => _PastJobsState();
}

class _PastJobsState extends State<_PastJobs> {
  final failures = <String?, String>{};
  bool scanning = false, loading = false;
  bool get more => widget.spaces.values.any(
    (s) => s.history.next != null || !s.history.loaded,
  );
  String get outcome => widget.filters.outcome;
  set outcome(String s) => widget.filters.outcome = s;

  @override
  void initState() {
    super.initState();
    loadPage(first: true);
  }

  Future<void> scan() async {
    setState(() => scanning = true);
    do {
      await loadPage();
    } while (mounted && scanning && more && failures.isEmpty);
    if (mounted) setState(() => scanning = false);
  }

  // Each project owns its cursor and its job IDs, even when displayed together.
  Future<void> loadPage({bool first = false}) async {
    if (loading) return;
    final tasks = widget.spaces.entries.where((e) {
      final h = e.value.history;
      if (failures.isNotEmpty) return failures.containsKey(e.key);
      return !h.loaded || (!first && h.next != null);
    }).toList();
    if (tasks.isEmpty) return;
    final scanningAtStart = scanning;
    setState(() {
      loading = true;
      failures.clear();
    });
    var index = 0;
    Future<void> worker() async {
      while (mounted &&
          !widget.api.closed &&
          index < tasks.length &&
          (!scanningAtStart || scanning)) {
        final e = tasks[index++];
        final h = e.value.history;
        try {
          final page = await widget.api.request(
            'jobs/browse',
            project: e.key,
            query: {'itemsPerPage': '50', 'next': ?h.next},
          );
          if (!mounted) return;
          final String? cursor = page['next'];
          final entries = <String, Json>{
            for (final job in rows(page['items']))
              if (_pastStates.containsKey(job['status']?['state']) &&
                  job['id'] is String &&
                  !(job['owner'] is Map &&
                      job['owner'].containsKey('project') &&
                      job['owner']['project'] != e.key))
                job['id']: job,
          };
          if (cursor != null && cursor.isNotEmpty && !h.cursors.add(cursor)) {
            throw Problem(
              'Repeated history page. Refresh to reload past jobs.',
            );
          }
          h.jobs.addAll(entries);
          h.loaded = true;
          h.next = cursor == '' ? null : cursor;
        } catch (error) {
          failures[e.key] = '${e.value.name} · ${message(error)}';
        }
      }
    }

    await Future.wait(
      List.generate(math.min(3, tasks.length), (_) => worker()),
    );
    if (mounted) setState(() => loading = false);
  }

  Future<void> review(_PastEntry entry) async {
    final id = await cloneJob(
      context,
      widget.api,
      entry.scope,
      entry.label,
      entry.job,
      rerun: true,
    );
    if (mounted && id != null) widget.submitted(entry.scope, entry.label, id);
  }

  Widget tile(_PastEntry entry) {
    final job = entry.job;
    final created = job['createdAt'];
    final date = created is int && created > 0
        ? MaterialLocalizations.of(context)
              .formatShortDate(DateTime.fromMillisecondsSinceEpoch(created))
        : null;
    final app = job['specification']['application'];
    final state = job['status']['state'];
    final color = switch (state) {
      'SUCCESS' => sea,
      'FAILURE' => danger,
      _ => amber,
    };
    final String id = job['id'];
    return Padding(
      key: ValueKey((entry.scope, id)),
      padding: const EdgeInsets.only(bottom: 7),
      child: panel(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _PastSettings(
                widget.api,
                entry.scope,
                entry.label,
                state,
                id,
                () => review(entry),
                InkWell(
                  onTap: () => review(entry),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              jobName(job),
                              style: strong.copyWith(fontSize: 16),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: .09),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              _pastStates[state]!,
                              style: small.copyWith(
                                color: color,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          if (widget.spaces.length > 1) entry.label,
                          ?date,
                          if (!widget.level.basic || date == null) '#$id',
                          if (widget.level.full) ...[
                            app['name'],
                            ?app['version'],
                          ],
                          if (!widget.level.basic) machineLabel(job),
                        ].join(' · '),
                        style: small,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final jobs = <_PastEntry>[
      for (final e in widget.spaces.entries)
        for (final job in e.value.history.jobs.values)
          (scope: e.key, label: e.value.name, job: job),
    ];
    int stamp(_PastEntry v) =>
        v.job['createdAt'] is int ? v.job['createdAt'] : 0;
    if (widget.spaces.length > 1) {
      jobs.sort((a, b) => stamp(b).compareTo(stamp(a)));
    }
    final matches = jobs
        .where(
          (entry) =>
              (outcome == 'All outcomes' ||
                  _pastStates[entry.job['status']['state']] == outcome) &&
              _jobMatches(
                entry.job,
                widget.query,
                entry.label,
                JobConnections(entry.job, const []),
              ),
        )
        .toList();
    final filters = ['All outcomes', ..._pastStates.values];
    return CustomScrollView(
      key: PageStorageKey(('past', widget.key)),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                widget.search,
                Subtabs(
                  ['All', ..._pastStates.values],
                  filters.indexOf(outcome),
                  (i) => setState(() => outcome = filters[i]),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 10,
                    children: [
                      Text('Past jobs · ${matches.length}', style: strong),
                      Text(
                        '${jobs.length} loaded · Submission date',
                        style: small,
                      ),
                    ],
                  ),
                ),
                if (matches.isEmpty &&
                    !loading &&
                    (widget.query.isNotEmpty || outcome != 'All outcomes'))
                  TextButton(
                    onPressed: () {
                      setState(() => outcome = 'All outcomes');
                      widget.clear();
                    },
                    child: const Text('Clear all filters'),
                  ),
                if (scanning)
                  TextButton(
                    onPressed: () => setState(() => scanning = false),
                    child: Text('Cancel search · ${jobs.length} loaded'),
                  )
                else if (!loading &&
                    more &&
                    failures.isEmpty &&
                    (widget.query.isNotEmpty || outcome != 'All outcomes'))
                  TextButton(
                    onPressed: scan,
                    child: const Text('Search all older jobs'),
                  ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: SliverList.builder(
            itemCount: matches.length,
            itemBuilder: (_, index) {
              final entry = matches[index];
              return KeyedSubtree(
                key: ValueKey((entry.scope, entry.job['id'])),
                child: tile(entry),
              );
            },
          ),
        ),
        SliverToBoxAdapter(
          child: Column(
            children: [
              if (loading)
                const LinearProgressIndicator()
              else if (failures.isNotEmpty) ...[
                for (final error in failures.values)
                  Text(error, style: TextStyle(color: amber)),
                TextButton(
                  onPressed: loadPage,
                  child: const Text('Retry history'),
                ),
              ] else ...[
                if (matches.isEmpty)
                  Text(
                    more
                        ? 'No matching past jobs on loaded pages'
                        : jobs.isEmpty
                        ? 'No past jobs in this workspace'
                        : 'No matching past jobs',
                  ),
                if (more)
                  OutlinedButton(
                    onPressed: loadPage,
                    child: const Text('Load older jobs'),
                  )
                else if (matches.isNotEmpty)
                  Center(child: Text('End of history', style: small)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _PastSettings extends StatefulWidget {
  final Cloud api;
  final String? project;
  final String id, workspace, outcome;
  final VoidCallback review;
  final Widget summary;
  const _PastSettings(
    this.api,
    this.project,
    this.workspace,
    this.outcome,
    this.id,
    this.review,
    this.summary,
  );
  @override
  State<_PastSettings> createState() => _PastSettingsState();
}

class _PastSettingsState extends State<_PastSettings> {
  Future<CloneDraft?>? preview;
  Future<CloneDraft?> read() async {
    try {
      return CloneDraft.from(
        await _readJobSource(
          widget.api,
          widget.project,
          widget.id,
          rerun: true,
          checkScope: true,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _JobHeader(
        summary: (_) => widget.summary,
        actions: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              style: _jobButtonStyle(context),
              onPressed: () => setState(() {
                preview = preview == null ? read() : null;
              }),
              iconAlignment: IconAlignment.end,
              icon: Icon(
                preview == null ? Icons.expand_more : Icons.expand_less,
                size: 17,
              ),
              label: const Text('Settings'),
            ),
            FilledButton.tonal(
              onPressed: widget.review,
              child: const Text('Review & rerun'),
            ),
          ],
        ),
      ),
      if (preview != null)
        FutureBuilder<CloneDraft?>(
          future: preview,
          builder: (_, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            final draft = snapshot.data;
            if (draft == null) {
              return TextButton(
                onPressed: () => setState(() {
                  preview = read();
                }),
                child: const Text('Settings unavailable · Retry'),
              );
            }

            final spec = draft.spec;
            final time = spec['timeAllocation'];
            final folders = [
              for (final item in draft.resources)
                if (item['type'] == 'file') item['path'],
              for (final item in draft.parameters.values)
                if (item is Map && item['type'] == 'file') item['path'],
            ];
            final scripts = draft.parameters.keys.where(
              (key) => RegExp(
                'script|startup|initCommand|commandToRun',
                caseSensitive: false,
              ).hasMatch(key),
            );
            final settings = {
              'Machine': machineLabel({'specification': spec}),
              'Time limit': time == null
                  ? 'Not reported'
                  : "${time['hours'] ?? 0}h ${time['minutes'] ?? 0}m ${time['seconds'] ?? 0}s",
              if (draft.hostname != null) 'Hostname': draft.hostname!,
              'Folders': folders.isEmpty ? 'None' : folders.join(', '),
              if (spec['openedFile'] != null) 'Open file': spec['openedFile'],
              'Startup options': scripts.isEmpty
                  ? 'None identified'
                  : scripts.join(', '),
              'Parameters': draft.parameters.isEmpty
                  ? 'None'
                  : draft.parameters.keys.join(', '),
              for (final item in draft.resources)
                if (item['type'] != 'file')
                  'Resource · ${item['type']}': 'Attached',
              'SSH': draft.sshEnabled ? 'Enabled' : 'Disabled',
              if (draft.omitted.isNotEmpty)
                'Excluded bindings': draft.omitted.join(', '),
            };
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Divider(color: line, height: 1),
                if (ArchiveTarget.fromSpec({
                      ...spec,
                      'parameters': draft.parameters,
                    })
                    case final target?)
                  target.card(
                    context,
                    widget.api,
                    widget.project,
                    widget.workspace,
                    widget.outcome,
                  ),
                for (final entry in settings.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 2, child: Text(entry.key, style: small)),
                        Expanded(
                          flex: 3,
                          child: Text(
                            entry.value.toString(),
                            textAlign: TextAlign.end,
                            style: small.copyWith(color: ink),
                          ),
                        ),
                      ],
                    ),
                  ),
                Text(
                  'Review & rerun shows parameter values and lets you edit them.',
                  style: small,
                ),
              ],
            );
          },
        ),
    ],
  );
}
