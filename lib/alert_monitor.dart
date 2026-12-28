part of 'alerts.dart';

extension AlertMonitor on DeviceAlerts {
  void reschedule() {
    timer?.cancel();
    final current = ++epoch;
    if (!mounted) return;
    final activeRules = rules.all.where((r) => r.enabled);
    update(
      () => monitor = !ready
          ? 'Rules unavailable'
          : activeRules.isEmpty
          ? 'No active alerts'
          : 'Waiting for check',
    );
    if (!enabled || activeRules.isEmpty) return;
    bool active() => mounted && enabled && current == epoch && !api.closed;
    Future<void> tick() async {
      if (!active() || checking) return;
      checking = true;
      try {
        final data = ProjectData(api, {
          for (final r in activeRules) r.project: r.project,
        }, false);
        final failed = await rules.check(
          DateTime.now(),
          (id, jobs) async => jobs
              ? await data.jobs(id, 'RUNNING')
              : (await data.read(id, 'ucloud_allocations')).wallets,
          alerts.show,
          active,
        );
        if (active()) {
          update(
            () => monitor = failed > 0
                ? 'Some checks failed · retrying'
                : 'Active · every minute',
          );
        }
      } finally {
        checking = false;
      }
    }

    timer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(tick()),
    );
    unawaited(tick());
  }

  Future<bool> review(
    BuildContext ctx,
    Map<String, String> spaces,
    AlertRule? old,
    AlertRule? next,
  ) async {
    final r = (next ?? old!);
    return await showDialog<bool>(
          context: ctx,
          builder: (dialog) => AlertDialog(
            scrollable: true,
            title: Text(next == null ? 'Delete alert?' : 'Save alert?'),
            content: Text(
              [
                '${spaces[r.project] ?? "Workspace"} · ${r.project}',
                if (old != null)
                  'Current: ${old.label} · ${old.enabled ? "On" : "Paused"}',
                if (next != null)
                  'New: ${next.label} · ${next.enabled ? "On" : "Paused"}',
                if (!enabled) 'System alerts are off.',
              ].join('\n'),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: Text(next == null ? 'Delete' : 'Save alert'),
              ),
            ],
          ),
        ) ??
        false;
  }
}
