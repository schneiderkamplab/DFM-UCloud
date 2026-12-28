part of 'alerts.dart';

Future<void> editAlertRule(
  BuildContext context,
  DeviceAlerts d,
  Map<String, String> spaces, [
  AlertRule? old,
  bool Function()? active,
]) async {
  var project = old?.project ?? spaces.keys.first;
  var metric = old?.metric ?? Metric.jobMinutes;
  var enabled = old?.enabled ?? true;
  var value = old?.below.toString() ?? '30';
  String? error;
  bool saving = false;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, refresh) {
        Future<void> save(bool remove) async {
          if (saving) return;
          refresh(() => saving = true);
          try {
            final rule = remove
                ? null
                : AlertRule(
                    project,
                    old?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
                    metric,
                    num.tryParse(value.trim().replaceAll(',', '.')) ?? 0,
                    enabled,
                  );
            if (remove && !await d.review(ctx, spaces, old, null)) return;
            if (!ctx.mounted || !d.mounted) return;
            if (active != null && !active()) {
              Navigator.pop(ctx);
              return;
            }
            await d.rules.replace(old, rule);
            d.reschedule();
            if (ctx.mounted) Navigator.pop(ctx);
          } on FormatException catch (e) {
            error = e.message.isEmpty
                ? 'Enter a positive number${metric.unit == '%' ? ' up to 100' : ''}.'
                : e.message;
          } catch (_) {
            error = 'Could not save. Reopen the rules and retry.';
          } finally {
            if (ctx.mounted) refresh(() => saving = false);
          }
        }

        return AlertDialog(
          scrollable: true,
          title: Text(old == null ? 'New alert' : 'Edit alert'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: project,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Workspace'),
                  items: [
                    for (final e in spaces.entries)
                      DropdownMenuItem(
                        value: e.key,
                        child: Text(
                          spaces.values.where((v) => v == e.value).length > 1
                              ? '${e.value} · ${e.key}'
                              : e.value,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: saving ? null : (v) => refresh(() => project = v!),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<Metric>(
                  itemHeight: null,
                  initialValue: metric,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Notify me when',
                  ),
                  items: [
                    for (final m in Metric.values)
                      DropdownMenuItem(
                        value: m,
                        child: Text('${m.label} (${m.unit})'),
                      ),
                  ],
                  onChanged: saving
                      ? null
                      : (v) => refresh(() {
                          metric = v!;
                          error = null;
                        }),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  initialValue: value,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Falls below',
                    suffixText: metric.unit,
                    errorText: error,
                    errorMaxLines: 3,
                  ),
                  onChanged: (v) => value = v,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enabled'),
                  value: enabled,
                  onChanged: saving ? null : (v) => refresh(() => enabled = v),
                ),
                Text(switch (metric) {
                  Metric.jobMinutes =>
                    'Checks each running job with an expiry time.',
                  Metric.jobPercent =>
                    'Checks each running job using its start and expiry times.',
                  Metric.storageGB =>
                    'Checks each storage allocation with a known unit.',
                  Metric.storagePercent =>
                    'Checks each storage allocation separately.',
                  Metric.allocationPercent =>
                    'Checks each allocation separately.',
                }),
              ],
            ),
          ),
          actions: [
            if (old != null)
              OutlinedButton(
                onPressed: saving ? null : () => save(true),
                child: const Text('Delete'),
              ),
            OutlinedButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving ? null : () => save(false),
              child: const Text('Save alert'),
            ),
          ],
        );
      },
    ),
  );
}

Widget _ruleSection(
  BuildContext context,
  DeviceAlerts d,
  Map<String, String> spaces,
) => SettingsSection('Threshold alerts', [
  const Text(
    'Local to this device, independent of email. Checks every minute while the app is running and connected. Alerts once per crossing, including the first check after launch.',
  ),
  SettingDetail(
    'Monitoring',
    d.enabled ? d.monitor : 'Enable system alerts above',
  ),
  for (final r in d.rules.all)
    ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(r.label),
      subtitle: Text(
        '${spaces[r.project] ?? r.project} · ${r.enabled ? 'On' : 'Paused'}',
      ),
      trailing: const Icon(Icons.edit_outlined),
      onTap: () =>
          editAlertRule(context, d, {r.project: r.project, ...spaces}, r),
    ),
  OutlinedButton.icon(
    onPressed: d.ready && spaces.isNotEmpty
        ? () => editAlertRule(context, d, spaces)
        : null,
    icon: const Icon(Icons.add_alert_outlined),
    label: const Text('Add alert'),
  ),
]);
