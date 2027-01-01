part of 'main.dart';

typedef _JobRetry = ({ScanTarget target, IndexMount mount});

extension _DriveScanIssues on _HomeState {
  Future<void> showScanIssues(List<String> issues) async {
    final session = api, account = api.user;
    final targets = rescans.fallbackTargets;
    bool valid() =>
        mounted && session == api && session.user == account && !session.closed;
    bool available(ScanTarget target) =>
        valid() &&
        !indexer.running &&
        !rescans.running &&
        !rescans.paused &&
        rescans.fallbackTargets.containsKey(target);
    final due = rescans.nextRetry;
    var stayPaused = rescans.retriesPaused;
    if (due != null) rescans.setRetryPaused(true);
    Future<List<_JobRetry>> choices() async {
      final result = <_JobRetry>[];
      for (final target in targets.keys) {
        if (!available(target)) continue;
        try {
          final mounts = await fallbackMounts(
            session,
            target.$1,
            target.$2,
            () => available(target),
          );
          for (final mount in mounts) {
            result.add((target: target, mount: mount));
          }
        } catch (_) {
          // A failed eligibility check must never prevent a device retry.
        }
      }
      return result;
    }

    final options = choices();
    try {
      final action = await showDialog<Object>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Scan issues'),
          content: SizedBox(
            width: 460,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: issues.length + 1,
              itemBuilder: (_, i) {
                if (i > 0) return ListTile(title: Text(issues[i - 1]));
                final n = rescans.failedFolders;
                if (n == 0) return const SizedBox.shrink();
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Retry only $n failed ${n == 1 ? "folder" : "folders"} with fewer parallel reads. Successful listings will be reused.',
                      style: small,
                    ),
                    if (due != null)
                      OutlinedButton(
                        onPressed: () => Navigator.pop(c, 'toggle'),
                        child: Text(
                          stayPaused
                              ? 'Resume automatic retries'
                              : 'Pause automatic retries',
                        ),
                      ),
                    if (targets.isNotEmpty && !session.demo)
                      FutureBuilder<List<_JobRetry>>(
                        future: options,
                        builder: (c, snapshot) {
                          final jobs = snapshot.data;
                          if (jobs == null) {
                            return const LinearProgressIndicator();
                          }
                          if (jobs.isEmpty) {
                            return const Text(
                              'No verified writable whole-drive mount available for job scanning.',
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final job in jobs)
                                OutlinedButton.icon(
                                  onPressed: () => Navigator.pop(c, job),
                                  icon: const Icon(Icons.dns_outlined),
                                  label: Text(
                                    'Scan with ${job.mount.name} · ${targets[job.target]}',
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                  ],
                );
              },
            ),
          ),
          actions: [
            if (rescans.failedFolders > 0)
              FilledButton(
                onPressed: () => Navigator.pop(c, 'now'),
                child: const Text('Retry failed folders'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      if (!mounted || !valid()) return;
      if (action == 'toggle') {
        stayPaused = !stayPaused;
      } else if (action == 'now') {
        stayPaused = false;
        rescans.retryFailed();
      } else if (action is _JobRetry && available(action.target)) {
        final target = action.target, mount = action.mount;
        final (scope, path) = target;
        final threads = rescans.settings[ScanSetting.jobWorkers];
        var full = false;
        if (!await confirm(
          context,
          'Scan with a running job?',
          '${workspaceNames[scope]} · ${mount.name} #${mount.job}\n$path · ${mount.path}\n\nRefresh the entire mounted drive index with up to $threads threads, even for a failed subfolder. Reuses recent work and writes $indexDirectory/. Requires available storage and terminal access.',
          options: StatefulBuilder(
            builder: (_, update) => CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: full,
              title: const Text('Full rescan'),
              subtitle: const Text(
                'Discard unfinished job progress and start over.',
              ),
              onChanged: (v) => update(() => full = v ?? false),
            ),
          ),
        )) {
          return;
        }
        if (!available(target)) return;
        final current = await fallbackMounts(
          session,
          scope,
          path,
          () => available(target),
        );
        if (!mounted || !available(target)) return;
        if (!current.contains(mount)) {
          rescans.jobUnavailable();
          return;
        }
        final store = _views
            .putIfAbsent(scope, _WorkspaceView.new)
            .drives
            .estimates;
        await store.restore(session.origin, account, scope);
        if (!available(target)) return;
        bool currentScope() => valid() && workspaceNames.containsKey(scope);
        await indexer.run(
          session,
          scope,
          mount,
          path,
          full ? 'full' : 'refresh',
          threads,
          store,
          currentScope,
        );
        if (!currentScope() ||
            !indexer.succeeded ||
            rescans.running ||
            rescans.paused) {
          return;
        }
        if (store.partial(path) != null) {
          rescans.jobUnavailable(
            'The saved index predates this failure. Choose Full rescan or retry on this device.',
          );
          return;
        }
        rescans.resolvedByJob(target);
        final panel = drivePanel;
        if (panel != null &&
            panel.active &&
            panel.scope == scope &&
            panel.mode == 0) {
          panel.orderFiles();
          panel.refreshProgress();
        }
      }
    } catch (_) {
      if (mounted && valid()) {
        rescans.jobUnavailable();
      }
    } finally {
      if (valid() && due != null) rescans.setRetryPaused(stayPaused);
    }
  }
}
