part of 'main.dart';

extension _HomeScans on _HomeState {
  Future<void> storageChanged(String? id, String path) async {
    if (!mounted || api.closed || !workspaceNames.containsKey(id)) return;
    final store = _views.putIfAbsent(id, _WorkspaceView.new).drives.estimates;
    if (!api.demo) await store.restore(api.origin, api.user, id);
    store.changed(path);
    await store.save();
  }

  ScanRequest scanRequest(
    Map<String?, String> spaces, {
    Map<String, String>? target,
    bool members = false,
    ScanMode mode = ScanMode.refresh,
  }) {
    final client = api, account = client.user;
    bool allowed(String? id) =>
        mounted &&
        client == api &&
        !client.closed &&
        client.user == account &&
        workspaceNames.containsKey(id);
    ScanEstimates storeFor(String? id) =>
        _views.putIfAbsent(id, _WorkspaceView.new).drives.estimates;
    Future<bool> publish(String? id) {
      final panel = drivePanel;
      if (panel != null &&
          panel.active &&
          panel.scope == id &&
          panel.mode == 0) {
        panel.orderFiles();
        panel.refreshProgress();
      }
      return storeFor(id).save();
    }

    final jobs = <String?, List<Json>>{};
    final providers = <ScanTarget, String>{};
    void rememberProvider(String? id, Json d) {
      final provider = d['specification']?['product']?['provider'];
      if (provider is String && provider.isNotEmpty) {
        providers[(id, '/${d["id"]}')] = provider;
      }
    }

    final panel = drivePanel;
    if (panel != null && panel.active && spaces.containsKey(panel.scope)) {
      for (final d in panel.visibleDrives.values) {
        rememberProvider(panel.scope, d);
      }
    }
    var ownsShell = false;
    return ScanRequest(
      mode: mode,
      providerFor: (id, path) => providers[(id, '/${path.split("/")[1]}')],
      pauseJob: () {
        if (ownsShell) {
          unawaited(indexer.cancel());
        }
      },
      jobScan: (id, drive, scanMode, current, onStart) async {
        if (client.demo) return null;
        final running = jobs[id] ??= await runningIndexJobs(client, id);
        if (!mounted || !current()) return false;
        final options = indexMounts(
          running,
          drive.key,
          drive.value,
        ).where((m) => !m.readOnly).toList();
        if (options.isEmpty) return null;
        final cpus = {for (final j in running) "${j['id']}": jobCPUs(j)};
        final full = scanMode == ScanMode.full;
        final settings = rescans.settings;
        final threads = settings[ScanSetting.jobWorkers];
        var selected = 0;
        final choice = await showDialog<int>(
          context: context,
          builder: (c) => StatefulBuilder(
            builder: (c, update) => AlertDialog(
              scrollable: true,
              title: Text('Scan ${drive.value}?'),
              content: SizedBox(
                width: 440,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(spaces[id]!, style: strong),
                    const SizedBox(height: 12),
                    _ScanLocation(
                      options,
                      cpus,
                      selected,
                      (v) => update(() => selected = v),
                    ),
                    if (selected >= 0)
                      Text(
                        '#${options[selected].job} · ${options[selected].path}\n${full ? "Start over" : "Refresh or resume"} with up to $threads threads. Writes the drive index and checkpoints in $indexDirectory/.',
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Skip'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, selected),
                  child: const Text('Confirm'),
                ),
              ],
            ),
          ),
        );
        if (!current() || choice == null) return false;
        if (choice < 0) return null;
        if (indexer.running) return false;
        onStart();
        ownsShell = true;
        try {
          await indexer.run(
            client,
            id,
            options[choice],
            drive.key,
            full ? 'full' : 'refresh',
            threads,
            storeFor(id),
            current,
            minutes: settings[ScanSetting.maxAge],
          );
          if (!current() || !indexer.succeeded) return false;
          await publish(id);
          return true;
        } finally {
          ownsShell = false;
        }
      },
      inspect: (id, path) => client.request(
        'files/retrieve',
        project: id,
        query: {
          'id': path,
          'includeTimestamps': 'true',
          'includeSizes': 'true',
          'includeSizesNonBlocking': 'true',
        },
      ),
      retain: (id, path, recovery) async {
        final store = storeFor(id);
        if (!client.demo) await store.restore(client.origin, account, id);
        if (!allowed(id)) return 0;
        final count = store.retain(path, recovery);
        if (!await store.save()) throw Problem('Could not save measurements.');
        return count;
      },
      lookup: (id, path, stamp, cutoff) =>
          storeFor(id).reuse(path, stamp, cutoff: cutoff),
      recent: (id, path, cutoff) {
        final store = storeFor(id);
        return store.fresh(path, cutoff) ? store[path]?.scan : null;
      },
      target: target?.entries.single,
      members: members,
      spaces: spaces,
      allowed: allowed,
      roots: (id, current) async {
        final store = storeFor(id);
        if (!client.demo) await store.restore(client.origin, account, id);
        if (!current()) throw StateError('Unavailable');
        if (target != null) return target;
        final storage = StorageSources(client, id, spaces[id]!, false);
        final key = id ?? '';
        await storage.read(
          key,
          details: true,
          showMembers: members || id == null,
        );
        if (!current()) throw StateError('Unavailable');
        final drives = storage.listings[key]!.values.where(
          (d) => id == null || members || !_memberDrive(d),
        );
        for (final d in drives) {
          rememberProvider(id, d);
        }
        store.rememberDrives(drives, project: id, account: account);
        return {
          for (final drive in drives) '/${drive["id"]}': _specName(drive),
        };
      },
      read: (id, dir, next, pageSize) => _readFolder(
        client,
        id,
        dir,
        next,
        hidden: true,
        scanPageSize: pageSize,
      ),
      publish: (id, path, totals, partial, time, run) {
        storeFor(id).accept(path, totals, time, partial: partial, run: run);
        return publish(id);
      },
    );
  }

  void startRescan(
    Map<String?, String> spaces, {
    Map<String, String>? target,
    bool useJobs = false,
    bool members = false,
    ScanMode mode = ScanMode.refresh,
  }) {
    final accepted = rescans.enqueue(
      scanRequest(spaces, target: target, members: members, mode: mode)
        ..useJobs = useJobs,
    );
    if (!accepted && mounted) {
      notice(context, 'This scan is already running or queued.');
    }
  }

  Widget withScans({required Widget child}) => SafeArea(
    child: Column(
      children: [
        Expanded(child: child),
        _IndexStatus(indexer),
        ListenableBuilder(
          listenable: transfers,
          builder: (c, _) => transfers.active == null
              ? const SizedBox.shrink()
              : _CacheMeter(transfers.active!),
        ),
        _AutomationStatus(automation),
        ListenableBuilder(
          listenable: rescans,
          builder: (context, _) {
            if (rescans.title.isEmpty) return const SizedBox.shrink();
            final colors = Theme.of(context).colorScheme;
            final issues = rescans.running ? const <String>[] : rescans.issues;
            return Material(
              color: colors.surfaceContainerHigh,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (rescans.saveFailed)
                    const Text('Progress could not be saved on this device.'),
                  if (rescans.running)
                    const LinearProgressIndicator(
                      minHeight: 3,
                      semanticsLabel: 'Storage scan in progress',
                    ),
                  Padding(
                    padding: const EdgeInsets.only(
                      left: 14,
                      top: 4,
                      bottom: 4,
                      right: 4,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                rescans.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              Text(
                                rescans.detail,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              if (!rescans.running &&
                                  !rescans.paused &&
                                  rescans.nextRetry != null)
                                Text(
                                  rescans.retriesPaused
                                      ? 'Automatic retries paused · Open Issues to resume'
                                      : 'Retry scheduled for ${TimeOfDay.fromDateTime(rescans.nextRetry!).format(context)} · Manage in Issues',
                                  style: small,
                                ),
                              if (!rescans.running && rescans.reusedBytes > 0)
                                Text(
                                  '${_driveSize(rescans.reusedBytes)} reused · ${_driveSize(rescans.readBytes)} measured',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                        if (rescans.paused)
                          FilledButton(
                            onPressed: rescans.transitioning
                                ? null
                                : rescans.resume,
                            child: const Text('Resume'),
                          )
                        else if (issues.isNotEmpty && !rescans.running)
                          TextButton(
                            onPressed: () => showScanIssues(issues),
                            child: Text('Issues (${issues.length})'),
                          ),
                        if (rescans.running)
                          Badge(
                            label: Text('${rescans.waitingCount}'),
                            isLabelVisible: rescans.waitingCount > 0,
                            child: IconButton(
                              tooltip: 'Scan queue',
                              icon: const Icon(Icons.format_list_numbered),
                              onPressed: () => showDialog<void>(
                                context: context,
                                builder: (_) => _ScanQueue(rescans),
                              ),
                            ),
                          ),
                        if (rescans.active != null)
                          IconButton(
                            tooltip: 'Pause scan',
                            icon: const Icon(Icons.pause_circle_outline),
                            onPressed: rescans.pause,
                          ),
                        if (rescans.active != null || rescans.paused)
                          TextButton(
                            onPressed: rescans.transitioning
                                ? null
                                : rescans.cancel,
                            child: const Text('Cancel scan'),
                          )
                        else if (!rescans.running && !rescans.transitioning)
                          IconButton(
                            tooltip: 'Dismiss scan result',
                            onPressed: () async {
                              if (rescans.failedFolders > 0 &&
                                  !await confirm(
                                    context,
                                    'Discard saved progress?',
                                    'This removes the retry option. Completed folder sizes stay on this device.',
                                  )) {
                                return;
                              }
                              if (mounted) rescans.dismiss();
                            },
                            icon: const Icon(Icons.close),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    ),
  );
}

class _ScanModePicker extends StatelessWidget {
  const _ScanModePicker(this.selected, this.change);
  final ScanMode selected;
  final ValueChanged<ScanMode> change;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DropdownButtonFormField<ScanMode>(
        initialValue: selected,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Scan mode'),
        items: [
          for (final option in ScanMode.values)
            DropdownMenuItem(value: option, child: Text(option.label)),
        ],
        onChanged: (value) {
          if (value != null) change(value);
        },
      ),
      const SizedBox(height: 8),
      Text(selected.description, style: small),
    ],
  );
}

extension _RescanActions on _DrivesState {
  Future<void> discardScanData() async {
    final scans = home.rescans, id = scope, store = m.estimates;
    bool busy() =>
        home.indexer.running ||
        scans.running ||
        scans.paused ||
        scans.transitioning;
    if (busy()) {
      notice(
        context,
        'Cancel or finish the scan queue before discarding measurements.',
      );
      return;
    }
    if (!await confirm(
      context,
      'Discard scan data?',
      'Remove saved sizes, saved progress and retries for all drives in ${home.workspaceNames[id] ?? "this workspace"} on this device? Files and UCloud quotas stay unchanged. Saved drive summaries can load again next session.',
    )) {
      return;
    }
    if (!mounted || !active || id != scope || busy()) return;
    scans.discardRetries(id);
    m.ignoreIndexes = true;
    store.discardMeasurements();
    orderFiles();
    refreshProgress();
    await saveEstimates();
  }

  Future<void> rescanDrives() async {
    final spaces = Map<String?, String>.of(home.workspaceNames);
    await home.rescans.settings.ready;
    if (!mounted || !active) return;
    var useJobs =
        !api.demo && home.rescans.settings[ScanSetting.preferDevice] == 0;
    var selected = ScanMode.refresh;
    var all = false, members = scope != null && m.showMembers != false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: const Text('Rescan drive sizes'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RadioGroup<bool>(
                groupValue: all,
                onChanged: (value) => update(() => all = value ?? false),
                child: Column(
                  children: [
                    RadioListTile<bool>(
                      contentPadding: EdgeInsets.zero,
                      value: false,
                      title: const Text('This workspace'),
                      subtitle: Text(home.title),
                    ),
                    if (spaces.length > 1)
                      RadioListTile<bool>(
                        contentPadding: EdgeInsets.zero,
                        value: true,
                        title: Text(
                          'All connected workspaces (${spaces.length})',
                        ),
                      ),
                  ],
                ),
              ),
              if (all || scope != null)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: members,
                  onChanged: (v) => update(() => members = v ?? false),
                  title: const Text('Include member drives'),
                ),
              const SizedBox(height: 12),
              if (!api.demo)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: useJobs,
                  onChanged: (value) => update(() => useJobs = value ?? false),
                  title: const Text('Prefer running jobs'),
                  subtitle: const Text(
                    'Review each matching job. Other drives use this device.',
                  ),
                ),
              _ScanModePicker(selected, (v) => update(() => selected = v)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(
                (home.rescans.running || home.rescans.paused)
                    ? 'Queue scan'
                    : 'Start scan',
              ),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true && active) {
      home.startRescan(
        all ? spaces : {scope: home.title},
        members: members,
        mode: selected,
        useJobs: useJobs,
      );
    }
  }
}

class _ScanQueue extends StatelessWidget {
  const _ScanQueue(this.scans);
  final StorageRescans scans;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: scans,
    builder: (context, _) {
      final waiting = scans.pending;
      return AlertDialog(
        title: const Text('Scan queue'),
        content: SizedBox(
          width: 440,
          child: ListView(
            shrinkWrap: true,
            children: [
              if (scans.active case final current?)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(current.label),
                  subtitle: Text('Running · ${current.description}'),
                  trailing: IconButton(
                    tooltip: 'Cancel current scan',
                    icon: const Icon(Icons.stop_circle_outlined),
                    onPressed: scans.cancel,
                  ),
                )
              else
                Text(
                  scans.running ? 'Finishing cancelled reads…' : scans.title,
                ),
              const Divider(),
              Text(
                waiting.isEmpty
                    ? 'No scans waiting'
                    : 'Waiting (${waiting.length})',
                style: strong,
              ),
              for (final (index, request) in waiting.indexed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  key: ObjectKey(request),
                  leading: Text('${index + 1}'),
                  title: Text(request.label),
                  subtitle: Text(request.description),
                  trailing: IconButton(
                    tooltip: 'Remove ${request.label} from queue',
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: () => scans.remove(request),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}
