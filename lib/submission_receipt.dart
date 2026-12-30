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
