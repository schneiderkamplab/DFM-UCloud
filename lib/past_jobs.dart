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

class _PastJobs extends StatefulWidget {
  final _History history;
  final VoidCallback clear;
  final Cloud api;
  final String? project;
  final String title, query;
  final Widget search;
  final ValueChanged<String> submitted;
  const _PastJobs(
    this.history,
    this.clear,
    this.api,
    this.project,
    this.title,
    this.query,
    this.search,
    this.submitted, {
    required super.key,
  });

  @override
  State<_PastJobs> createState() => _PastJobsState();
}

class _PastJobsState extends State<_PastJobs> {
  Map<String, Json> get jobs => widget.history.jobs;
  Set<String> get cursors => widget.history.cursors;
  String? get next => widget.history.next;
  String? error;
  bool scanning = false;
  Future<void> scan() async {
    setState(() => scanning = true);
    do {
      await loadPage();
    } while (mounted && scanning && next != null && error == null);
    if (mounted) setState(() => scanning = false);
  }

  bool loading = false;

  @override
  void initState() {
    super.initState();
    if (!widget.history.loaded) loadPage();
  }

  Future<void> loadPage() async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      // UCloud accepts one state per request. Keep its cross-state ordering.
      final page = await widget.api.request(
        'jobs/browse',
        project: widget.project,
        query: {'itemsPerPage': '50', 'next': ?next},
      );
      if (!mounted) return;
      final String? cursor = page['next'];
      final entries = <String, Json>{
        for (final job in rows(page['items']))
          if (_pastStates.containsKey(job['status']?['state']) &&
              job['id'] is String)
            job['id']: job,
      };
      if (cursor != null && cursor.isNotEmpty && !cursors.add(cursor)) {
        throw Problem('Repeated history page. Refresh to reload past jobs.');
      }
      jobs.addAll(entries);
      widget.history
        ..loaded = true
        ..next = cursor == '' ? null : cursor;
    } catch (e) {
      error = message(e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> review(Json job) async {
    final id = await cloneJob(
      context,
      widget.api,
      widget.project,
      widget.title,
      job,
      rerun: true,
    );
    if (mounted && id != null) widget.submitted(id);
  }

  String get outcome => widget.history.outcome;
  set outcome(String s) => widget.history.outcome = s;

  Widget tile(Json job) {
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
      key: ValueKey(id),
      padding: const EdgeInsets.only(bottom: 7),
      child: panel(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _PastSettings(
                widget.api,
                widget.project,
                id,
                () => review(job),
                InkWell(
                  onTap: () => review(job),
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
                          ?date,
                          '#$id',
                          app['name'],
                          ?app['version'],
                          machineLabel(job),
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
    final matches = jobs.values
        .where(
          (job) =>
              (outcome == 'All outcomes' ||
                  _pastStates[job['status']['state']] == outcome) &&
              _jobMatches(
                job,
                widget.query,
                widget.title,
                JobConnections(job, const []),
              ),
        )
        .toList();
    final filter = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: surfaceCard,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(8),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: outcome,
          style: strong.copyWith(fontSize: 13),
          items: [
            for (final v in ['All outcomes', ..._pastStates.values])
              DropdownMenuItem(value: v, child: Text(v)),
          ],
          onChanged: (v) => setState(() => outcome = v!),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (_, c) =>
              c.maxWidth < 320 ||
                  MediaQuery.textScalerOf(context).scale(13) > 16
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [widget.search, filter],
                )
              : Row(
                  children: [
                    Expanded(child: widget.search),
                    const SizedBox(width: 10),
                    filter,
                  ],
                ),
        ),
        Container(
          margin: const EdgeInsets.symmetric(vertical: 10),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: selectionTint,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            'Review & rerun opens a copy you can edit. You choose when to submit it.',
            style: small,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            children: [
              Text('Past jobs · ${matches.length}', style: strong),
              Text('${jobs.length} loaded · Submission date', style: small),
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
            next != null &&
            error == null &&
            (widget.query.isNotEmpty || outcome != 'All outcomes'))
          TextButton(
            onPressed: scan,
            child: const Text('Search all older jobs'),
          ),
        for (final job in matches) tile(job),
        if (loading)
          const LinearProgressIndicator()
        else if (error != null) ...[
          Text(error!, style: TextStyle(color: amber)),
          TextButton(onPressed: loadPage, child: const Text('Retry history')),
        ] else ...[
          if (matches.isEmpty)
            Text(
              next != null
                  ? 'No matching past jobs on loaded pages'
                  : jobs.isEmpty
                  ? 'No past jobs in this workspace'
                  : 'No matching past jobs',
            ),
          if (next != null)
            OutlinedButton(
              onPressed: loadPage,
              child: const Text('Load older jobs'),
            )
          else if (matches.isNotEmpty)
            Center(child: Text('End of history', style: small)),
        ],
      ],
    );
  }
}

class _PastSettings extends StatefulWidget {
  final Cloud api;
  final String? project;
  final String id;
  final VoidCallback review;
  final Widget summary;
  const _PastSettings(
    this.api,
    this.project,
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
