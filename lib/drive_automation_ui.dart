part of 'main.dart';

extension _AutomationHost on _HomeState {
  Future<bool> runScheduled(ScanSchedule s, bool Function() current) async {
    final settings = rescans.settings;
    await settings.ready;
    if (!current()) return false;
    return runAutomatic(
      s.project,
      s.drive,
      s.mount,
      settings[ScanSetting.jobWorkers],
      math.min(s.interval - 1, settings[ScanSetting.maxAge]),
      false,
      current,
    );
  }

  Future<bool> runAutomatic(
    String? scope,
    String drive,
    IndexMount mount,
    int workers,
    int minutes,
    bool full,
    bool Function() current,
  ) async {
    if (!current()) return false;
    final store = _views
        .putIfAbsent(scope, _WorkspaceView.new)
        .drives
        .estimates;
    await store.restore(api.origin, api.user, scope);
    if (!current() || indexer.running) return false;
    if (automation.cancellable) {
      automation.interrupt = () => unawaited(indexer.cancel());
    }
    try {
      await indexer.run(
        api,
        scope,
        mount,
        drive,
        full ? 'full' : 'refresh',
        workers,
        store,
        current,
        minutes: minutes,
      );
    } finally {
      automation.interrupt = null;
    }
    if (!current()) return false;
    final panel = drivePanel;
    if (panel != null && panel.active && panel.scope == scope) {
      panel.orderFiles();
      panel.refreshProgress();
    }
    return indexer.succeeded;
  }
}

extension _AutomationReview on _DrivesState {
  Future<void> reviewAutomatic(
    SizeAction action,
    String drive,
    IndexMount? mount,
    bool full,
    int workers,
    int minutes,
  ) async {
    final owner = home, project = scope, client = api, user = account;
    final automation = owner.automation;
    bool approved() =>
        active &&
        scope == project &&
        client == api &&
        api.user == user &&
        owner.workspaceNames.containsKey(project);
    try {
      if (!mounted || !approved()) return;
      if (action == SizeAction.unschedule) {
        await automation.configure(project, drive, null, 0);
        return;
      }
      if (action == SizeAction.schedule && mount != null) {
        var interval = automation.schedule(project, drive)?.interval ?? 60;
        final ok = await confirm(
          context,
          'Schedule drive scans?',
          '${owner.title} · $drive → ${mount.path}\n${mount.name} #${mount.job}\n\nWhile signed in and the app is running, refresh the whole drive using the configured thread limit (currently $workers). Writes checkpoints and sizes in $indexDirectory/. Skips unavailable mounts. Never starts or stops this job. Replaces any schedule for this drive.',
          options: StatefulBuilder(
            builder: (c, update) {
              final next = DateTime.now().add(Duration(minutes: interval));
              return DropdownButtonFormField<int>(
                initialValue: interval,
                decoration: InputDecoration(
                  labelText: 'Refresh interval',
                  helperText:
                      'First check around ${next.toString().substring(0, 16)} if the app stays open.',
                  helperMaxLines: 4,
                ),
                items: [
                  for (final v in ScanSchedule.intervals)
                    DropdownMenuItem(
                      value: v,
                      child: Text(
                        v < 60
                            ? 'Every $v minutes'
                            : v == 60
                            ? 'Every hour'
                            : 'Every ${v ~/ 60} hours',
                      ),
                    ),
                ],
                onChanged: (v) => update(() => interval = v ?? interval),
              );
            },
          ),
        );
        if (!ok || !approved()) return;
        final fresh = await fallbackMounts(client, project, drive, approved);
        if (!approved()) return;
        if (!fresh.contains(mount)) {
          throw Problem('Job or drive access changed. Reopen the size dialog.');
        }
        await automation.configure(project, drive, mount, interval);
        return;
      }
      if (action != SizeAction.temporary) return;
      if (!automation.canLaunch) {
        throw Problem('Wait for the current scan or cleanup to finish.');
      }
      notice(context, 'Checking the drive and available CPU machines…');
      final plan = await ScanLaunch.prepare(client, project, drive);
      if (!mounted || !approved()) return;
      final threads = math.min(workers, plan.cores);
      final (provider, category, machine) = machineKey(plan.product);
      final ok = await confirm(
        context,
        'Start and stop a temporary job?',
        '${owner.title} · ${plan.label} ($drive)\nTerminal Ubuntu ${plan.app["version"]} · $provider / $category / $machine\n1 node · ${plan.cores} CPU · no GPU · 1 hour maximum\n${plan.impact}\n\n${full ? "Full rescan discards previous progress" : "Refresh or resume"} with $threads threads. Mounts the whole drive read/write and saves $indexDirectory/. Compute may be charged even if the scan fails.\n\nKeep this app open. It will request termination on completion, failure, cancellation or queue timeout. If disconnected, check Jobs. The runtime limit applies after the job starts.',
      );
      if (!ok || !approved()) return;
      await automation.launch(
        plan,
        approved,
        (mountedDrive, current) => owner.runAutomatic(
          project,
          drive,
          mountedDrive,
          threads,
          minutes,
          full,
          current,
        ),
      );
    } catch (e) {
      if (mounted && approved()) notice(context, message(e));
    }
  }
}

class _AutomationStatus extends StatelessWidget {
  const _AutomationStatus(this.controller);
  final ScanAutomation controller;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (c, _) => controller.message.isEmpty
        ? const SizedBox.shrink()
        : Material(
            color: Theme.of(c).colorScheme.surfaceContainerHigh,
            child: ListTile(
              title: Text(controller.message),
              trailing: controller.unconfirmed
                  ? null
                  : IconButton(
                      tooltip: controller.cancellable
                          ? 'Cancel temporary scan'
                          : 'Dismiss scan message',
                      onPressed: controller.cancellable
                          ? controller.cancel
                          : controller.dismiss,
                      icon: Icon(
                        controller.cancellable
                            ? Icons.stop_circle_outlined
                            : Icons.close,
                      ),
                    ),
            ),
          ),
  );
}
