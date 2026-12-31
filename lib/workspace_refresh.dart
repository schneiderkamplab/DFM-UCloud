part of 'main.dart';

extension _RefreshControl on _HomeState {
  void syncAutomatic() {
    if (!mounted) return;
    if (refreshPolicy.seconds == 0) liveRefresh.reset();
    if (!api.demo) alerts.automatic(refreshPolicy.seconds > 0);
    updateHome(() {});
  }

  void liveTask(Json task) {
    if (alerts.enabled) unawaited(recordTask(api, task));
    liveRefresh.task(task, api.user);
  }

  Future<void> applyChanges(LiveChanges batch) async {
    final dashboard = navigation.page == WorkspacePage.dashboard || globalJobs;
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
          if (mounted &&
              board.data.takeDeferred() &&
              refreshPolicy.seconds > 0) {
            liveRefresh.deferDiscovery(board.data.allowDiscovery);
          }
        } finally {
          if (mounted && ticket == generation) {
            updateHome(() => loading = false);
          }
        }
      }
      return;
    }
    if (navigation.page == WorkspacePage.drives &&
        batch.transfers.contains(project)) {
      drivePanel?.refreshIfIdle(transfer: true);
    }
    if (batch.directory) {
      await load(quiet: true);
      if (mounted &&
          !loading &&
          !failed(WorkspaceSource.directory) &&
          !workspaceNames.containsKey(project) &&
          !refreshBlocked) {
        navigate(3);
      }
      return;
    }
    final visible = workspaceFeeds(tab, section);
    final only = <Feed>{
      if (batch.activity &&
          visible.contains(Feed.activity) &&
          board.data.mayAffect(batch, project))
        Feed.activity,
      if (batch.wallets && visible.contains(Feed.allocations)) Feed.allocations,
    };
    if (only.isNotEmpty) await load(quiet: true, only: only);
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
    if (navigation.page == WorkspacePage.drives) {
      if (drivePanel?.refreshIfIdle() == true) unawaited(load(quiet: true));
      return;
    }
    if (navigation.page == WorkspacePage.dashboard ||
        globalJobs ||
        workspaceFeeds(tab, section).isNotEmpty) {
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
