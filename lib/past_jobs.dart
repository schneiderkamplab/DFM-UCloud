part of 'main.dart';

bool _jobMatches(Json job, String query) => [
  jobName(job),
  machineLabel(job),
  job['specification']['application']['name'],
  job['id'],
  job['status']['state'],
  _pastStates[job['status']['state']] ?? '',
].join(' ').toLowerCase().contains(query);

const _pastStates = {
  'SUCCESS': 'Completed',
  'FAILURE': 'Failed',
  'EXPIRED': 'Expired',
};

class _PastJobs extends StatefulWidget {
  final Cloud api;
  final String? project;
  final String title, query;
  final VoidCallback submitted;
  const _PastJobs(
    this.api,
    this.project,
    this.title,
    this.query,
    this.submitted, {
    required super.key,
  });

  @override
  State<_PastJobs> createState() => _PastJobsState();
}

class _PastJobsState extends State<_PastJobs> {
  final jobs = <String, Json>{};
  final cursors = <String>{};
  String? next, error;
  bool loading = false;

  @override
  void initState() {
    super.initState();
    loadPage();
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
      next = cursor == '' ? null : cursor;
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
    if (mounted && id != null) widget.submitted();
  }

  Widget tile(Json job) {
    final created = job['createdAt'];
    final date = created is int && created > 0
        ? MaterialLocalizations.of(context)
              .formatMediumDate(DateTime.fromMillisecondsSinceEpoch(created))
        : null;
    final app = job['specification']['application'];
    return ListTile(
      title: Text(jobName(job), style: strong),
      subtitle: Text(
        [
          '#${job["id"]}',
          _pastStates[job['status']['state']]!,
          ?date,
          app['name'],
          ?app['version'],
          machineLabel(job),
        ].join(' · '),
      ),
      trailing: TextButton(
        onPressed: () => review(job),
        child: const Text('Review & rerun'),
      ),
      onTap: () => review(job),
    );
  }

  @override
  Widget build(BuildContext context) {
    final matches = jobs.values.where((job) => _jobMatches(job, widget.query));
    return Column(
      children: [
        for (final job in matches) tile(job),
        if (loading)
          const LinearProgressIndicator()
        else if (error != null) ...[
          Text(error!, style: const TextStyle(color: amber)),
          TextButton(onPressed: loadPage, child: const Text('Retry history')),
        ] else ...[
          if (matches.isEmpty)
            ListTile(
              title: Text(
                next != null
                    ? 'No matching past jobs on loaded pages'
                    : widget.query.isEmpty
                    ? 'No past jobs in this workspace'
                    : 'No matching past jobs',
              ),
            ),
          if (next != null)
            TextButton(
              onPressed: loadPage,
              child: const Text('Load older jobs'),
            ),
        ],
      ],
    );
  }
}
