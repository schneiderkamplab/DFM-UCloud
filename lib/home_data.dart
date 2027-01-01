part of 'main.dart';

extension _HomeData on _HomeState {
  void acceptDirectory(List<Json> list) {
    final lost = directoryController.replace(
      list,
      personal: api.personalAvailable,
    );
    final directory = workspaceNames;
    if (!api.demo &&
        api.user.isNotEmpty &&
        directory.isNotEmpty &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      unawaited(automation.start());
      unawaited(transfers.restore());
      unawaited(
        rescans.restore(
          ScanJournal(api.origin, api.user),
          directory,
          scanRequest,
        ),
      );
    }
    navigation.retain(directory);
    expandedPages.removeWhere((key) => !directory.containsKey(key.$1));
    board.expanded.removeWhere((key) => !directory.containsKey(key.$1));
    if (fileClipboard.project != null &&
        !directory.containsKey(fileClipboard.project)) {
      fileClipboard.paths.clear();
    }
    if (lost) {
      activeJobs.resetFocus();
      jobs = [];
      queue = [];
      ips = [];
      balances = [];
      status = {};
      navigation.resetHistory();
    }
    if (board.selection != null &&
        !directory.containsKey(board.selection!.id)) {
      board.removedWorkspace = board.scope?.name ?? 'The selected workspace';
      board.scope = null;
    }
    board.spaces.removeWhere((k, v) => !directory.containsKey(k));
    activeJobs.retainScopes(directory);
  }

  Future<void> leaveUnavailableWorkspace() {
    coordinator.clear();
    updateHome(() {
      board.removedWorkspace = 'The selected workspace';
      navigation.page = WorkspacePage.dashboard;
      allJobs = false;
      loading = false;
      resetSearch();
      board.checked = null;
      rememberLocation();
    });
    return load();
  }

  Widget feedNotice() {
    final errors = coordinator.failures;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final entry in errors.entries) ...[
          Text(
            '${entry.key.label} • ${entry.value}',
            style: TextStyle(color: amber),
          ),
          if (coordinator.lastRows[entry.key] case final rows?
              when rows.isNotEmpty)
            ExpansionTile(
              title: Text(
                'Last confirmed ${TimeOfDay.fromDateTime(coordinator.successes[entry.key]!).format(context)} · Read only',
              ),
              children: [
                for (final label in rows) ListTile(title: Text(label)),
              ],
            ),
        ],
        TextButton.icon(
          onPressed: loading ? null : () => load(quiet: true),
          icon: const Icon(Icons.refresh),
          label: const Text('Retry'),
        ),
      ],
    );
  }

  Future<void> _loadWorkspace({required bool quiet, Set<Feed>? only}) async {
    board.data.invalidate();
    final feeds = only ?? workspaceFeeds(tab, section);
    final ticket = ++generation, p = project, user = api.user;
    bool current() =>
        mounted && ticket == generation && api.user == user && !api.closed;
    updateHome(() {
      loading = true;
      if (tab == 3 || globalJobs) board.done = 0;
      if (!quiet) {
        dashboardReady = false;
        workspaceUpdated = null;
        queue = [];
        ips = [];
        jobs = [];
        balances = [];
        status = {};
      }
    });
    if (navigation.page == WorkspacePage.dashboard || globalJobs) {
      coordinator.failures.clear();
      await gather(ticket);
      return;
    }
    void failure(WorkspaceSource source, Object error) {
      updateHome(() {
        coordinator.fail(
          source,
          message(error),
          transient:
              error is SocketException ||
              error is TimeoutException ||
              error is HttpException ||
              error is TemporaryFailure,
        );
        dashboardReady = false;
        switch (source) {
          case WorkspaceSource.directory:
            break;
          case WorkspaceSource.running:
            jobs = [];
          case WorkspaceSource.queued:
            queue = [];
          case WorkspaceSource.members:
            status = {};
          case WorkspaceSource.allocations:
            balances = [];
          case WorkspaceSource.addresses:
            ips = [];
        }
      });
    }

    final loader = WorkspaceLoader(api, p, current: current, onError: failure);
    if (only == null) {
      await loader.read(
        WorkspaceSource.directory,
        api.workspaceProjects,
        (directory) => updateHome(() {
          acceptDirectory(directory);
          coordinator.success(WorkspaceSource.directory, []);
        }),
      );
      if (!current()) return;
      if (!failed(WorkspaceSource.directory) &&
          !workspaceNames.containsKey(p)) {
        return leaveUnavailableWorkspace();
      }
    }
    void accept(WorkspaceSource source, List<Json> list) => updateHome(() {
      switch (source) {
        case WorkspaceSource.running:
          jobs = list;
        case WorkspaceSource.queued:
          queue = list;
        case WorkspaceSource.addresses:
          ips = list;
        case WorkspaceSource.allocations:
          balances = list.map(Allocation.from).toList()
            ..sort((a, b) => b.priority.compareTo(a.priority));
          Observations.of(api).record(p, balances, DateTime.now());
          if (!balances.any((item) => item.provider == providerFilter)) {
            providerFilter = null;
          }
        default:
          throw StateError('Unexpected list feed');
      }
      coordinator.success(source, switch (source) {
        WorkspaceSource.running || WorkspaceSource.queued => list.map(jobName),
        WorkspaceSource.allocations => balances.map(
          (a) => '${a.name} · ${a.provider}',
        ),
        _ => const <String>[],
      });
    });
    final previous = {for (final row in jobs) row['id']};
    await loader.load(
      feeds,
      includeMembers: !quiet || feeds.contains(Feed.members),
      accept: accept,
      members: (data) => updateHome(() {
        status = {...data['status']};
        coordinator.success(WorkspaceSource.members, []);
      }),
    );
    if (current() && feeds.contains(Feed.activity)) {
      if (jobs.isEmpty) {
        ips = [];
        coordinator.failures.remove(WorkspaceSource.addresses);
      } else if (only == null ||
          failed(WorkspaceSource.addresses) ||
          previous.length != jobs.length ||
          jobs.any((j) => !previous.contains(j['id']))) {
        await loader.read(
          WorkspaceSource.addresses,
          () => api.list('networkips/browse', project: p),
          (rows) => accept(WorkspaceSource.addresses, rows),
        );
      }
    }
    if (current()) {
      updateHome(() {
        loading = false;
        if (coordinator.failures.isEmpty) workspaceUpdated = DateTime.now();
        dashboardReady = coordinator.failures.keys.every(
          (e) => e == WorkspaceSource.addresses,
        );
      });
      if (widget.automaticGuides &&
          !api.demo &&
          (jobs.isNotEmpty || queue.isNotEmpty) &&
          guideBook.state(Guide.launch).isEmpty) {
        unawaited(guideBook.markExperienced(Guide.launch));
      }
      await resumeSharing();
    }
  }
}
