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
  Future<bool> loadIndexIfAvailable(String drive, int ticket) {
    final key = (drive, ticket);
    return indexLookups.putIfAbsent(
      key,
      () => _readIndex(drive, ticket).whenComplete(() {
        indexLookups.remove(key);
      }),
    );
  }

  Future<bool> _readIndex(String drive, int ticket) async {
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
    final settings = owner.rescans.settings;
    final ticket = scanId;
    bool current() =>
        active &&
        scanId == ticket &&
        scope == project &&
        session == api &&
        user == account &&
        owner.workspaceNames.containsKey(project);
    await settings.ready;
    if (!mounted || !current()) return;
    final threads = settings[ScanSetting.jobWorkers];
    final minutes = settings[ScanSetting.maxAge];
    final plan = ScanPlan(
      mounts: const [],
      root: root,
      incompatible: m.incompatible.contains(drive),
      preferDevice: settings[ScanSetting.preferDevice] == 1,
      busy: task.running,
      lookupFailed: false,
    );
    final discovery = ScanDiscovery(
      drive: drive,
      name: driveName,
      plan: plan,
      current: current,
      load: () => runningIndexJobs(session, project),
    );
    if (root && !session.demo) {
      unawaited(cache.open());
      unawaited(
        loadIndexIfAvailable(drive, ticket).then((_) {
          if (discovery.valid) {
            discovery.manifestChanged(m.incompatible.contains(drive));
          }
        }),
      );
    }
    unawaited(discovery.lookup());
    final changes = Listenable.merge([
      discovery,
      store,
      cache,
      owner.automation,
    ]);
    final action = await showDialog<SizeAction>(
      context: context,
      builder: (c) => ListenableBuilder(
        listenable: changes,
        builder: (c, _) => StatefulBuilder(
          builder: (c, update) {
            if (!current()) {
              return AlertDialog(
                title: const Text('Workspace changed'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('Close'),
                  ),
                ],
              );
            }
            final schedule = owner.automation.schedule(project, drive);
            final fresh = store.fresh(
              id,
              DateTime.now().subtract(Duration(minutes: minutes)),
            );
            final info = sizeInfo(label, id, item);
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
                      onPressed: () => Navigator.pop(c, SizeAction.map),
                      icon: const Icon(Icons.grid_view_rounded),
                      label: const Text('Storage treemap'),
                    ),
                    if (fresh)
                      Text(
                        'Measured within the last $minutes min',
                        style: small,
                      ),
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
                            onPressed: () =>
                                Navigator.pop(c, SizeAction.forget),
                            child: const Text('Use UCloud size'),
                          ),
                      ],
                    ),
                    const Divider(height: 28),
                    if (plan.loading) ...[
                      const LinearProgressIndicator(),
                      Text(
                        plan.awaitingChoice ? 'Checking running jobs…' : 'This device selected · checking for other options…',
                      ),
                      if (plan.awaitingChoice)
                        OutlinedButton(
                          onPressed: () => update(() => plan.select(-1)),
                          child: const Text('Use this device'),
                        ),
                    ],
                    if (plan.lookupFailed) ...[
                      const Text(
                        'Could not check running jobs. You can scan on this device or retry.',
                      ),
                      OutlinedButton.icon(
                        onPressed: discovery.lookup,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Retry job lookup'),
                      ),
                    ],
                    DriveScanOptions(
                      plan: plan,
                      cpus: discovery.cpus,
                      minutes: minutes,
                      workers: threads,
                      driveName: driveName.isEmpty ? drive : driveName,
                      update: update,
                    ),
                    if (plan.canManageIndex)
                      OutlinedButton.icon(
                        onPressed: () => Navigator.pop(c, SizeAction.read),
                        icon: const Icon(Icons.visibility_outlined),
                        label: const Text('Read saved size without scanning'),
                      ),
                    if (root && !session.demo) ...[
                      const Divider(height: 28),
                      Text('Drive tools', style: strong),
                      _DriveCacheCard(cache),
                      if (plan.canOfferTemporary) ...[
                        const SizedBox(height: 12),
                        Text('One-time scan', style: strong),
                        const Text(
                          'A temporary CPU job may incur charges. Keep the app open until shutdown is confirmed.',
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              Navigator.pop(c, SizeAction.temporary),
                          icon: const Icon(Icons.timer_outlined),
                          label: const Text('Start temporary scan job'),
                        ),
                      ],
                      if (plan.canManageIndex || schedule != null) ...[
                        const SizedBox(height: 12),
                        Text('Recurring scans', style: strong),
                        const Text(
                          'Checks run while the app is open using an existing job. Unavailable mounts are skipped.',
                        ),
                      ],
                      if (plan.canManageIndex)
                        OutlinedButton.icon(
                          onPressed: () =>
                              Navigator.pop(c, SizeAction.schedule),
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
                            onPressed: () =>
                                Navigator.pop(c, SizeAction.unschedule),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ),
                    ],
                    if (plan.canManageIndex)
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Theme.of(c).colorScheme.error,
                        ),
                        onPressed: () => Navigator.pop(c, SizeAction.discard),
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
                  onPressed: intent == null || plan.awaitingChoice
                      ? null
                      : () => Navigator.pop(c, switch (intent) {
                          ScanIntent.read => SizeAction.read,
                          ScanIntent.full => SizeAction.full,
                          ScanIntent.refresh => SizeAction.refresh,
                        }),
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
      ),
    ).whenComplete(discovery.dispose);
    final mount = plan.selected;
    if (!mounted || action == null || !current()) return;
    bool valid() =>
        owner.mounted &&
        owner.api == session &&
        !session.closed &&
        session.user == user &&
        owner.workspaceNames.containsKey(project);
    if (const [
      SizeAction.temporary,
      SizeAction.schedule,
      SizeAction.unschedule,
    ].contains(action)) {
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
    if (action == SizeAction.map) return treemap(id);
    if (action == SizeAction.forget) {
      m.ignoredIndexes.add(drive);
      store.forget(id);
      await saveEstimates();
    } else if (mount == null) {
      owner.startRescan(
        {scope: owner.title},
        target: {id: label},
        mode: action == SizeAction.full ? ScanMode.full : ScanMode.refresh,
      );
    } else {
      final selected = mount;
      final description = switch (action) {
        SizeAction.discard => 'Delete only the unfinished scan on this drive. Keep the published index.',
        SizeAction.read =>
          'Read the last published size without changing the drive.',
        SizeAction.full =>
          'Discard previous progress and scan the entire drive from scratch.',
        _ =>
          'Read a recent index, resume saved work, or scan the whole drive if older than $minutes minutes.',
      };
      if (!await confirm(
        context,
        action == SizeAction.discard
            ? 'Discard job scan progress?'
            : action == SizeAction.read
            ? 'Read saved size?'
            : 'Scan with a running job?',
        '${owner.title} · ${selected.name} #${selected.job}\n$driveName ($drive) → ${selected.path}\n\n$description${action == SizeAction.read || action == SizeAction.discard ? "" : "\n\nUses up to $threads threads and writes checkpoints and the index under ${selected.path}/$indexDirectory/."}',
      )) {
        return;
      }
      if (!active || !valid()) return;
      await task.run(
        session,
        project,
        selected,
        id,
        action.name,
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
