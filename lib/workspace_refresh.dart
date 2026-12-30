part of 'main.dart';

extension _RefreshControl on _HomeState {
  void syncAutomatic() {
    if (!mounted) return;
    if (refreshPolicy.seconds == 0) {
      changeTimer?.cancel();
      changes = LiveChanges();
    }
    if (!api.demo) alerts.automatic(refreshPolicy.seconds > 0);
    updateHome(() {});
  }

  void liveTask(Json task) {
    if (alerts.enabled) unawaited(recordTask(api, task));
    if (refreshPolicy.seconds == 0 ||
        taskReference(task, api.user) == null ||
        task['status']['state'] != 'SUCCESS') {
      return;
    }
    final meta = task['meta'];
    if (meta is! Json) return;
    final scope = meta['workspaceProject'];
    if (scope != null && scope is! String) return;
    if (meta['jobId'] is String) {
      changes.jobIds.add(meta['jobId']);
    } else {
      changes.transfers.add(scope as String?);
    }
    scheduleChanges();
  }

  void liveProjects() {
    if (refreshPolicy.seconds == 0) return;
    changes.directory = true;
    scheduleChanges();
  }

  void liveNotification(Json event) {
    if (refreshPolicy.seconds > 0 && changes.notification(event)) {
      scheduleChanges();
    }
  }

  void scheduleChanges() {
    if (!mounted || api.closed || changeTimer?.isActive == true) return;
    changeTimer = Timer(const Duration(milliseconds: 650), applyChanges);
  }

  Future<void> applyChanges() async {
    if (!mounted || api.closed || refreshPolicy.seconds == 0) return;
    if (refreshBlocked) {
      // Keep just one batch until the view is safe. Polling still covers missed events.
      changeTimer = Timer(const Duration(seconds: 3), applyChanges);
      return;
    }
    final batch = changes;
    changes = LiveChanges();
    final dashboard = tab == 3 || globalJobs;
    if (batch.directory || (!dashboard && (batch.activity || batch.wallets))) {
      board.checked = null;
    }
    if (dashboard) {
      if (batch.directory || board.directoryError != null) {
        await load(quiet: true);
      } else if (batch.activity || (batch.wallets && !globalJobs)) {
        final ticket = ++generation;
        updateHome(() => loading = true);
        try {
          await board.data.patch(
            api,
            batch,
            wallets: !globalJobs,
            updated: () => updateHome(() {}),
          );
        } finally {
          if (mounted && ticket == generation) {
            updateHome(() => loading = false);
          }
        }
      }
      return;
    }
    if (tab == 5 && batch.transfers.contains(project)) {
      drivePanel?.refreshIfIdle();
    }
    if (batch.directory) {
      await load(quiet: true);
      if (mounted &&
          !loading &&
          !failed('Projects') &&
          !workspaceNames.containsKey(project) &&
          !refreshBlocked) {
        navigate(3);
      }
      return;
    }
    final visible = workspaceFeeds(tab, section);
    final only = <Feed>{
      if (batch.activity && visible.contains(Feed.activity)) Feed.activity,
      if (batch.wallets && visible.contains(Feed.allocations)) Feed.allocations,
    };
    if (only.isNotEmpty) await _loadWorkspace(quiet: true, only: only);
  }

  bool get refreshBlocked =>
      !mounted ||
      api.closed ||
      loading ||
      busy ||
      panelBusy ||
      starting ||
      hub != null ||
      guideScaffold.currentState?.isDrawerOpen == true ||
      ModalRoute.of(context)?.isCurrent != true ||
      WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed;

  void automaticRefresh() {
    if (refreshBlocked) {
      return;
    }
    if (tab == 5) {
      drivePanel?.refreshIfIdle();
      return;
    }
    if (tab == 3 || globalJobs || workspaceFeeds(tab, section).isNotEmpty) {
      unawaited(load(quiet: true));
    }
  }

  Widget refreshSettings() => SettingsSection('Automatic refresh', [
    DropdownButtonFormField<int>(
      key: ValueKey((refreshPolicy.seconds, refreshPolicy.saving)),
      initialValue: refreshPolicy.seconds,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Refresh interval'),
      items: [
        for (final option in refreshIntervals.entries)
          DropdownMenuItem(value: option.key, child: Text(option.value)),
      ],
      onChanged: refreshPolicy.saving
          ? null
          : (value) async {
              if (value == null || value == refreshPolicy.seconds) return;
              final result = refreshPolicy.save(value);
              updateHome(() {});
              final ok = await result;
              if (!mounted) return;
              syncAutomatic();
              if (!ok) {
                notice(
                  context,
                  'Could not save refresh interval. The previous setting is still active.',
                );
              }
            },
    ),
    const SizedBox(height: 8),
    Text(
      'Live events refresh affected views while you use the app. The interval checks for missed changes. Manual only turns off both automatic updates. Live telemetry and system alerts are independent.',
      style: small,
    ),
  ]);
}
