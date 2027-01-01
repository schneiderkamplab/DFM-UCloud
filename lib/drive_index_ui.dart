part of 'main.dart';

extension _DriveIndexUI on _DrivesState {
  Future<void> updateFromCache(String target) async {
    final generation = scanId;
    final value = await cachedFolder(target, generation);
    if (value != null && active && scanId == generation && path == target) {
      orderFiles();
      refreshProgress();
    }
  }

  Future<void> showDeviceIndexes() async {
    final copies = await home.transfers.saved(scope);
    if (!mounted || !active) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Downloaded indexes'),
        scrollable: true,
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (copies.isEmpty)
                const Text(
                  'No saved indexes in this workspace. Open Drive size beside a drive to download its published index.',
                ),
              for (final copy in copies) ...[
                Text(
                  visibleDrives[copy.drive.substring(
                            1,
                          )]?['specification']?['title']
                          ?.toString() ??
                      copy.drive,
                  style: strong,
                ),
                _DriveCacheCard(copy),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<JobIndex?> cachedFolder(String id, int ticket) async {
    final drive = '/${id.split('/')[1]}';
    bool valid() =>
        active &&
        scanId == ticket &&
        !m.ignoreIndexes &&
        !m.ignoredIndexes.contains(drive);
    if (api.demo || !valid()) return null;
    final cache = home.transfers.drive(scope, drive);
    // Do not block a live listing on device storage initialization.
    if (cache.current == null) return null;
    final result = await cache.query(id);
    if (!valid() || result == null) return null;
    await result.apply(id, m.estimates);
    return valid() ? result : null;
  }

  // Read only the published manifest. Cache transfers use Files independently
  // of a job and survive navigation away from the Drives view.
  Future<bool> loadIndexIfAvailable(String drive, int ticket) async {
    bool current() =>
        active &&
        scanId == ticket &&
        !m.ignoreIndexes &&
        !m.ignoredIndexes.contains(drive);
    if (api.demo || !current()) return false;
    final now = DateTime.now(), last = m.indexChecks[drive];
    if (last != null && now.difference(last) < const Duration(minutes: 1)) {
      return false;
    }
    m.indexChecks[drive] = now;
    final file = '$drive/$indexDirectory/summary.json';
    try {
      final info = await api.request(
        'files/retrieve',
        project: scope,
        query: {
          'id': file,
          'includeSizes': 'true',
          'includeTimestamps': 'true',
        },
      );
      if (!current() ||
          info['id'] != file ||
          info['status']?['type'] != 'FILE') {
        return false;
      }
      final size = info['status']['sizeInBytes'];
      if (size is! int || size < 1 || size > indexLimit) return false;
      final time = info['status']['modifiedAt'];
      final cache = home.transfers.drive(scope, drive);
      final old = cache.latest?.at;
      if (old != null && time is int && time < old - 1000) {
        return false;
      }
      final bytes = await api.fileBytes(scope, file, limit: indexLimit);
      if (!current()) return false;
      final raw = jsonDecode(utf8.decode(bytes)) as Json;
      if (raw['format'] != indexFormat ||
          raw['pageVersion'] != 1 ||
          raw['pages'] is! List ||
          (raw['pages'] as List).isEmpty) {
        m.incompatible.add(drive);
        return false;
      }
      final summary = JobIndex.fromData(drive, raw);
      m.incompatible.remove(drive);
      unawaited(cache.observe(raw));
      if (!current()) return false;
      final previous = m.estimates[drive]?.at;
      if (previous != null && !summary.time.isAfter(previous)) return false;
      await summary.apply(drive, m.estimates);
      return true;
    } catch (_) {
      // Missing, unreadable or incomplete summaries leave existing sizes alone.
      return false;
    }
  }

  Future<void> indexActions(String id, String label, Json item) async {
    final owner = home;
    final session = api, project = scope, user = account, store = m.estimates;
    final driveId = id.split('/')[1], drive = '/$driveId';
    final root = drive == id;
    final driveName = root
        ? label
        : visibleDrives[driveId]?['specification']?['title']?.toString() ?? '';

    final task = owner.indexer;
    final cache = owner.transfers.drive(project, drive);
    if (root && !session.demo) {
      unawaited(cache.open());
      unawaited(loadIndexIfAvailable(drive, scanId));
    }
    // Drives does not subscribe to the Jobs feed. Resolve mounts only when
    // requested, never from a previous workspace or a stale dashboard list.
    var mounts = <IndexMount>[];
    var lookupFailed = false;
    final cpus = <String, int>{};
    try {
      final jobs = task.running
          ? <Json>[]
          : await runningIndexJobs(session, project);
      for (final job in jobs) {
        cpus['${job['id']}'] = jobCPUs(job);
      }
      mounts = indexMounts(jobs, drive, driveName);
    } catch (_) {
      lookupFailed = true;
    }
    await owner.rescans.settings.ready;
    if (!mounted || !active) return;
    final schedule = owner.automation.schedule(project, drive);
    final threads = owner.rescans.settings[ScanSetting.jobWorkers];
    final settings = owner.rescans.settings;
    final minutes = settings[ScanSetting.maxAge];
    final cutoff = DateTime.now().subtract(Duration(minutes: minutes));
    final fresh = store.fresh(id, cutoff);
    final info = sizeInfo(label, id, item);
    final plan = ScanPlan(
      mounts: mounts,
      root: root,
      incompatible: m.incompatible.contains(drive),
      preferDevice: settings[ScanSetting.preferDevice] == 1,
      busy: task.running,
      lookupFailed: lookupFailed,
    );
    final action = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) {
          final intent = plan.intent;
          return AlertDialog(
            title: Text(root ? 'Drive size' : 'Folder size'),
            scrollable: true,
            content: SizedBox(
              width: 470,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: strong),
                  Text(
                    bytesFor(item) == null
                        ? 'Size unknown'
                        : _driveSize(bytesFor(item)!),
                    style: Theme.of(c).textTheme.headlineSmall,
                  ),
                  if (info['Source'] case final source?)
                    Text(source, style: small),
                  if (info['Partial scan'] case final partial?) Text(partial),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.pop(c, 'map'),
                    icon: const Icon(Icons.grid_view_rounded),
                    label: const Text('Storage treemap'),
                  ),
                  if (fresh)
                    Text('Measured within the last $minutes min', style: small),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Measurement details'),
                    children: [
                      for (final entry in info.entries.skip(1))
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: Text(entry.key),
                          subtitle: Text(entry.value),
                        ),
                      if (store[id] != null || store.partial(id) != null)
                        OutlinedButton(
                          onPressed: () => Navigator.pop(c, 'forget'),
                          child: const Text('Use UCloud size'),
                        ),
                    ],
                  ),
                  const Divider(height: 28),
                  DriveScanOptions(
                    plan: plan,
                    cpus: cpus,
                    minutes: minutes,
                    workers: threads,
                    driveName: driveName.isEmpty ? drive : driveName,
                    update: update,
                  ),
                  if (plan.canManageIndex)
                    OutlinedButton.icon(
                      onPressed: () => Navigator.pop(c, 'read'),
                      icon: const Icon(Icons.visibility_outlined),
                      label: const Text('Read saved size without scanning'),
                    ),
                  if (root && !session.demo) ...[
                    const Divider(height: 28),
                    Text('Drive tools', style: strong),
                    _DriveCacheCard(cache),
                    if (plan.canOfferTemporary)
                      OutlinedButton.icon(
                        onPressed: () => Navigator.pop(c, 'temporary'),
                        icon: const Icon(Icons.timer_outlined),
                        label: const Text('Start temporary scan job'),
                      ),
                    if (plan.canManageIndex)
                      OutlinedButton.icon(
                        onPressed: () => Navigator.pop(c, 'schedule'),
                        icon: const Icon(Icons.schedule),
                        label: Text(
                          schedule == null
                              ? 'Schedule scans'
                              : 'Change schedule',
                        ),
                      ),
                    if (schedule != null)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Every ${schedule.interval} min · job #${schedule.mount.job}',
                        ),
                        subtitle: Text(
                          'Next check · ${schedule.next.toLocal().toString().substring(0, 16)}',
                        ),
                        trailing: IconButton(
                          tooltip: 'Remove schedule',
                          onPressed: () => Navigator.pop(c, 'unschedule'),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ),
                  ],
                  if (plan.canManageIndex)
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Theme.of(c).colorScheme.error,
                      ),
                      onPressed: () => Navigator.pop(c, 'discard'),
                      child: const Text('Discard job scan progress'),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Close'),
              ),
              FilledButton(
                onPressed: intent == null
                    ? null
                    : () => Navigator.pop(c, intent.name),
                child: Text(switch (intent) {
                  ScanIntent.read || null => 'Read saved size',
                  ScanIntent.full =>
                    !root && plan.mayScanWholeDrive
                        ? 'Rescan whole drive'
                        : 'Start full rescan',
                  ScanIntent.refresh =>
                    !root && plan.mayScanWholeDrive
                        ? 'Review drive scan'
                        : 'Refresh size',
                }),
              ),
            ],
          );
        },
      ),
    );
    final mount = plan.selected;
    if (action == null || !mounted || !active) return;
    bool valid() =>
        owner.mounted &&
        owner.api == session &&
        !session.closed &&
        session.user == user &&
        owner.workspaceNames.containsKey(project);
    if (const ['temporary', 'schedule', 'unschedule'].contains(action)) {
      await reviewAutomatic(
        action,
        drive,
        mount,
        plan.full || plan.incompatible,
        threads,
        minutes,
      );
      return;
    }
    if (action == 'map') return treemap(id);
    if (action == 'forget') {
      m.ignoredIndexes.add(drive);
      store.forget(id);
      await saveEstimates();
    } else if (mount == null) {
      owner.startRescan(
        {scope: owner.title},
        target: {id: label},
        mode: action == 'full' ? ScanMode.full : ScanMode.refresh,
      );
    } else {
      final selected = mount;
      final description = switch (action) {
        'discard' => 'Delete only the unfinished scan on this drive. Keep the published index.',
        'read' => 'Read the last published size without changing the drive.',
        'full' =>
          'Discard previous progress and scan the entire drive from scratch.',
        _ =>
          'Read a recent index, resume saved work, or scan the whole drive if older than $minutes minutes.',
      };
      if (!await confirm(
        context,
        action == 'discard'
            ? 'Discard job scan progress?'
            : action == 'read'
            ? 'Read saved size?'
            : 'Scan with a running job?',
        '${owner.title} · ${selected.name} #${selected.job}\n$driveName ($drive) → ${selected.path}\n\n$description${action == "read" || action == "discard" ? "" : "\n\nUses up to $threads threads and writes checkpoints and the index under ${selected.path}/$indexDirectory/."}',
      )) {
        return;
      }
      if (!active || !valid()) return;
      await task.run(
        session,
        project,
        selected,
        id,
        action,
        threads,
        store,
        valid,
        minutes: minutes,
      );
    }
    final panel = owner.mounted ? owner.drivePanel : null;
    if (panel != null && panel.active && panel.scope == project) {
      panel.orderFiles();
      panel.refreshProgress();
    }
  }
}

class _IndexStatus extends StatelessWidget {
  const _IndexStatus(this.task);
  final JobIndexer task;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: task,
    builder: (c, _) => task.status.isEmpty
        ? const SizedBox.shrink()
        : Material(
            color: Theme.of(c).colorScheme.surfaceContainerHigh,
            child: ListTile(
              leading: task.running
                  ? const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.storage),
              title: Text(task.title),
              subtitle: Text(task.status),
              trailing: IconButton(
                tooltip: task.running
                    ? (task.canPause ? 'Pause job scan' : 'Cancel request')
                    : 'Dismiss index result',
                onPressed: task.running ? task.cancel : task.dismiss,
                icon: Icon(
                  task.running && task.canPause
                      ? Icons.pause_circle_outline
                      : Icons.close,
                ),
              ),
            ),
          ),
  );
}
