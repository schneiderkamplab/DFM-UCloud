part of 'main.dart';

enum _Outcome { confirmed, rejected, unknown }

class _SubmissionReceipt extends StatelessWidget {
  const _SubmissionReceipt(
    this.outcome,
    this.summary, {
    this.note,
    this.action,
  });
  final _Outcome outcome;
  final String summary;
  final String? note;
  final Widget? action;
  @override
  Widget build(BuildContext context) => SettingsSection(
    switch (outcome) {
      _Outcome.confirmed => 'Submitted',
      _Outcome.unknown => 'Outcome unknown',
      _Outcome.rejected => 'Submission rejected',
    },
    [
      SelectableText(summary),
      if (note != null) Text(note!),
      if (outcome == _Outcome.unknown)
        const Text(
          'A second submission may create a duplicate. Compare the ID, workspace and request details first.',
        ),
      ?action,
    ],
  );
}

Future<List<Json>> _sentApplications(Cloud api, String? scope) async {
  return (await api.list(
    'grants/v2/browse',
    project: scope,
    query: const {
      'includeOutgoingApplications': 'true',
      'filter': 'SHOW_ALL',
      'includeIngoingApplications': 'false',
    },
  )).where((v) => _outgoingGrant(v, scope, api.user)).toList();
}

Future<void> _checkApplications(
  BuildContext context,
  Cloud api,
  String? scope,
  String title,
  bool Function() valid,
  Json request,
  String? id,
) async {
  if (!valid()) {
    notice(context, 'Workspace access changed. Reopen Allocations.');
    return;
  }
  await Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text('Sent applications · $title')),
        body: SafeArea(
          child: _Directory(
            'Applications',
            () async {
              if (!valid()) throw Problem('Workspace access changed.');
              final items = await _sentApplications(api, scope);
              if (!valid()) throw Problem('Workspace access changed.');
              return items.where((v) => id == null || v['id'] == id).toList();
            },
            (v) => '${v["id"]} ${v["status"]?["overallState"]}',
            (v, reload) {
              final label = 'Application #${v["id"]}';
              return _entry(
                Icons.article_outlined,
                label,
                _describe([
                  v['status']?['overallState'],
                  _dateLabel(v['updatedAt']),
                ]),
                open: () {
                  if (valid()) _details(context, label, _grantSummary(v));
                },
              );
            },
            actions: (_) => ExpansionTile(
              title: const Text('Compare with your request'),
              children: [
                for (final e in grantDocumentFields(request).entries)
                  ListTile(
                    title: Text(e.key),
                    subtitle: SelectableText(e.value),
                  ),
              ],
            ),
            empty: 'No matching sent applications yet. Delivery may be delayed. Do not resubmit until verified.',
          ),
        ),
      ),
    ),
  );
}

DeliveryJournal _delivery(Cloud api, String? project, {required bool grant}) {
  final store = _EditorDraft(
    api,
    project,
    grant ? 'delivery.application' : 'delivery.job',
  );
  return DeliveryJournal(
    store.key,
    () async => (await store.read())?['data'] as Json?,
    store.write,
  );
}

class _PendingDelivery extends StatefulWidget {
  const _PendingDelivery(
    this.journal,
    this.api,
    this.scope,
    this.title, {
    required this.grant,
  });
  final DeliveryJournal journal;
  final Cloud api;
  final String? scope;
  final String title;
  final bool grant;
  @override
  State<_PendingDelivery> createState() => _PendingDeliveryState();
}

class _PendingDeliveryState extends State<_PendingDelivery> {
  late final marker = widget.journal.read();
  bool checking = false, closed = false;
  Future<void> inspect(String attempt) async {
    setState(() => checking = true);
    try {
      final api = widget.api;
      final items = widget.grant
          ? await _sentApplications(api, widget.scope)
          : rows(
              (await api.request(
                'jobs/browse',
                project: widget.scope,
                query: {'itemsPerPage': '25'},
              ))['items'],
            );
      if (!mounted || api.closed) return;
      final done = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Previous submission · ${widget.title}'),
          scrollable: true,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sent for processing ${DateTime.parse(attempt).toLocal()}. No confirmation arrived. A delayed result can still appear.',
              ),
              for (final item in items)
                ListTile(
                  title: Text(
                    '#${item["id"]} · ${widget.grant ? (item["status"]?["overallState"] ?? "Application") : jobName(item)}',
                  ),
                ),
              if (items.isEmpty) const Text('No results yet.'),
              const Text(
                'Clearing the reminder sends nothing. Check for duplicates before submitting again.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Keep reminder'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Reviewed · Clear reminder'),
            ),
          ],
        ),
      );
      if (done == true && mounted && !api.closed) {
        await widget.journal.acknowledge(attempt);
        closed = true;
      }
    } catch (e) {
      if (mounted) notice(context, message(e));
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Json?>(
    future: marker,
    builder: (c, s) {
      if (closed || s.data == null) return const SizedBox.shrink();
      return Card(
        child: ListTile(
          title: Text(
            widget.grant
                ? 'Previous application unconfirmed'
                : 'Previous job unconfirmed',
          ),
          subtitle: Text(widget.title),
          trailing: TextButton(
            onPressed: checking ? null : () => inspect(s.data!['attempt']),
            child: const Text('Check results'),
          ),
        ),
      );
    },
  );
}
