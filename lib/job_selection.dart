part of 'main.dart';

typedef _JobSelection = ({String? owner, int days, String order});
const _initialSelection = (owner: null, days: 0, order: 'Default');

extension _SelectActive on _HomeState {
  Future<void> filterActive(List<_Run> source) async {
    var owner = jobSelection.owner,
        days = jobSelection.days,
        order = jobSelection.order;
    final owners = {
      ?owner,
      for (final r in source)
        if (r.$2['owner']?['createdBy'] is String)
          r.$2['owner']['createdBy'] as String,
    }.toList()..sort();
    final result = await showDialog<_JobSelection>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Filter active jobs'),
        scrollable: true,
        content: SizedBox(
          width: 380,
          child: Column(
            children: [
              DropdownButtonFormField<String>(
                decoration: const InputDecoration(labelText: 'Created by'),
                isExpanded: true,
                initialValue: owner ?? '',
                items: [
                  const DropdownMenuItem(value: '', child: Text('Anyone')),
                  for (final s in owners)
                    DropdownMenuItem(value: s, child: Text(s)),
                ],
                onChanged: (v) => owner = v == '' ? null : v,
              ),
              DropdownButtonFormField<int>(
                decoration: const InputDecoration(labelText: 'Submitted'),
                initialValue: days,
                items: [
                  for (final d in [0, 1, 7, 30])
                    DropdownMenuItem(
                      value: d,
                      child: Text(
                        d == 0
                            ? 'Any time'
                            : d == 1
                            ? 'Last 24 hours'
                            : 'Last $d days',
                      ),
                    ),
                ],
                onChanged: (v) => days = v!,
              ),
              DropdownButtonFormField<String>(
                decoration: const InputDecoration(labelText: 'Sort by'),
                initialValue: order,
                items: [
                  for (final s in [
                    'Default',
                    'Newest',
                    'Oldest',
                    'Expires first',
                    'Name',
                    'Workspace',
                  ])
                    DropdownMenuItem(value: s, child: Text(s)),
                ],
                onChanged: (v) => order = v!,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, _initialSelection),
            child: const Text('Reset'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(c, (owner: owner, days: days, order: order)),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (mounted && result != null) {
      updateHome(() {
        jobSelection = result;
        submittedId = null;
      });
    }
  }

  List<_Run> filterSort(List<_Run> runs) {
    final s = jobSelection;
    if (s == _initialSelection) return runs;
    final since = DateTime.now()
        .subtract(Duration(days: s.days))
        .millisecondsSinceEpoch;
    runs.removeWhere(
      (r) =>
          s.owner != null && s.owner != r.$2['owner']?['createdBy'] ||
          s.days > 0 && (r.$2['createdAt'] ?? 0) < since,
    );
    int time(_Run r) => r.$2['createdAt'] ?? 0;
    int end(_Run r) {
      final t = r.$2['status']?['expiresAt'];
      return t is int && t > 0 ? t : 0x7fffffffffffffff;
    }

    if (s.order != 'Default') {
      runs.sort(
        (a, b) => switch (s.order) {
          'Newest' => time(b).compareTo(time(a)),
          'Oldest' => time(a).compareTo(time(b)),
          'Expires first' => end(a).compareTo(end(b)),
          'Name' => jobName(
            a.$2,
          ).toLowerCase().compareTo(jobName(b.$2).toLowerCase()),
          _ => a.$1.name.compareTo(b.$1.name),
        },
      );
    }
    return runs;
  }

  Future<void> reviewSelection(List<_Run> matches) async {
    final selected = <(String?, String), _Run>{};
    final eligible = {
      for (final r in matches)
        if (['RUNNING', 'IN_QUEUE'].contains(r.$2['status']?['state']))
          (r.$1.id, r.$2['id'] as String): r,
    };
    final current = project, source = api;
    final start = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: const Text('Stop or cancel jobs'),
          content: SizedBox(
            width: 480,
            height: 380,
            child: ListView(
              children: [
                const Text(
                  'Review each selected job before sending a request. Cancelling a review ends the sequence.',
                ),
                for (final entry in eligible.entries)
                  CheckboxListTile(
                    value: selected.containsKey(entry.key),
                    onChanged: (v) => update(() {
                      if (v == true) {
                        selected[entry.key] = entry.value;
                      } else {
                        selected.remove(entry.key);
                      }
                    }),
                    title: Text(jobName(entry.value.$2)),
                    subtitle: Text(
                      '${entry.value.$1.name} · #${entry.key.$2} · ${entry.value.$2["status"]["state"]}',
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Back'),
            ),
            FilledButton(
              onPressed: selected.isEmpty ? null : () => Navigator.pop(c, true),
              child: Text('Review (${selected.length})'),
            ),
          ],
        ),
      ),
    );
    bool valid() =>
        mounted && source == api && !source.closed && project == current;
    if (start != true || !valid()) return;
    final results = <String>[];
    for (final entry in selected.entries) {
      if (!mounted || !valid()) return;
      final id = entry.key.$2, label = entry.value.$1.name;
      final confirmed = await reviewStop(
        context,
        source,
        entry.key.$1,
        label,
        id,
        authorized: valid,
      );
      results.add(
        '$label · #$id · ${confirmed == null ? "Review ended. Check current state" : "Requested"}',
      );
      if (confirmed == null) break;
    }
    if (!mounted || !valid()) return;
    await load(quiet: true);
    if (mounted && valid()) {
      await _details(context, 'Job requests', {
        'Results': results.join('\n'),
        'Not reviewed': selected.length - results.length,
      });
    }
  }
}
