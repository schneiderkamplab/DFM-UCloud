part of 'main.dart';

class _JobPreferences extends StatefulWidget {
  final Cloud api;
  final bool reports;
  const _JobPreferences(this.api, this.reports);
  @override
  State<_JobPreferences> createState() => _JobPreferencesState();
}

class _JobPreferencesState extends State<_JobPreferences> {
  static const rates = {
    '0ms': 'Do not sample',
    '250ms': '250 ms (default)',
    '500ms': '500 ms',
    '750ms': '750 ms',
    '1000ms': '1 second',
    '5000ms': '5 seconds',
    '10000ms': '10 seconds',
    '30000ms': '30 seconds',
    '60000ms': '1 minute',
    '120000ms': '2 minutes',
  };
  Json? baseline;
  Json fields = {};
  bool busy = false;
  String? error;
  bool get reports => widget.reports;
  bool get changed => !mapEquals(fields, baseline);
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<Json> read() async {
    final data = await widget.api.request(
      reports ? 'jobs/settings/retrieve' : 'notifications/retrieveSettings',
    );
    final settings = reports ? data : data['settings'];
    if (settings is! Json) throw const FormatException();
    if (reports) {
      if (settings['toggled'] is! bool ||
          !rates.containsKey(settings['sampleRateValue'] ?? '250ms')) {
        throw const FormatException();
      }
      return {
        'toggled': settings['toggled'],
        'sampleRateValue': settings['sampleRateValue'],
      };
    }
    if (settings['jobStarted'] is! bool || settings['jobStopped'] is! bool) {
      throw const FormatException();
    }
    return {
      'jobStarted': settings['jobStarted'],
      'jobStopped': settings['jobStopped'],
    };
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
      baseline = null;
    });
    try {
      final data = await read();
      if (mounted) {
        setState(() {
          baseline = data;
          fields = {...data};
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'These preferences are unavailable for this account.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (busy || baseline == null || !changed) return;
    setState(() => busy = true);
    var sent = false;
    try {
      final description = reports
          ? 'Job reports · ${fields["toggled"] ? "On" : "Off"}\nSampling · ${rates[fields["sampleRateValue"] ?? "250ms"]}'
          : 'Job started · ${fields["jobStarted"] ? "On" : "Off"}\nJob stopped · ${fields["jobStopped"] ? "On" : "Off"}';
      if (!await confirm(
            context,
            'Update account preferences?',
            '${widget.api.user} · All workspaces\n$description',
          ) ||
          !mounted) {
        return;
      }
      final fresh = await read();
      if (!mounted || widget.api.closed) return;
      if (!mapEquals(fresh, baseline)) throw const FormatException();
      sent = true;
      await widget.api.request(
        reports ? 'jobs/settings' : 'notifications/settings',
        body: fields,
      );
      if (!mounted) return;
      await load();
    } catch (_) {
      if (mounted) {
        setState(() {
          baseline = null;
          error = sent
              ? 'Update unconfirmed. Reload before trying again.'
              : 'Could not verify previous settings. Reload to review changes.';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget toggle(String key, String label) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    value: fields[key] == true,
    onChanged: busy ? null : (v) => setState(() => fields[key] = v),
  );
  @override
  Widget build(BuildContext context) => _settingList([
    SettingsSection(widget.api.user, [
      if (busy && baseline == null) const LinearProgressIndicator(),
      if (error != null) ...[
        SettingNotice(error!),
        OutlinedButton(
          onPressed: busy ? null : load,
          child: const Text('Reload'),
        ),
      ],
      if (baseline != null) ...[
        if (reports) ...[
          const Text(
            'Collect resource utilization metrics in the CSV job report. This account setting is separate from the live charts on this device.',
          ),
          toggle('toggled', 'Enable job reports'),
          DropdownButtonFormField<String>(
            decoration: const InputDecoration(labelText: 'Sampling interval'),
            initialValue: fields['sampleRateValue'] ?? '250ms',
            items: [
              for (final e in rates.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: busy || fields['toggled'] != true
                ? null
                : (v) => setState(
                    () => fields['sampleRateValue'] = v == '250ms' ? null : v,
                  ),
          ),
        ] else ...[
          const Text(
            'These settings control UCloud notifications across workspaces. System alerts and email have separate controls.',
          ),
          toggle('jobStarted', 'Job started'),
          toggle('jobStopped', 'Job stopped'),
        ],
        FilledButton(
          onPressed: busy || !changed ? null : save,
          child: const Text('Review changes'),
        ),
      ],
    ]),
  ]);
}
