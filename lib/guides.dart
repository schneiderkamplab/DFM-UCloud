part of 'main.dart';

typedef _Selection = (Guide, int?);

extension _HomeGuides on _HomeState {
  Widget tip(Guide g) =>
      GuideTip(guideBook, g, () => runGuide(g), key: ValueKey(g));
  List<Guide> get relevant => switch (hub) {
    _Hub.access => [
      Guide.access,
      switch (accessTab) {
        0 => Guide.ssh,
        1 => Guide.login,
        2 => Guide.pair,
        _ => Guide.agent,
      },
    ],
    _Hub.settings => switch (settingsTab) {
      2 => [Guide.notifications, Guide.alerts],
      3 => [Guide.model, Guide.assistant],
      _ => [Guide.setup, Guide.access],
    },
    null => switch (tab) {
      1 => [Guide.jobs, Guide.launch, Guide.connect, Guide.terminal],
      2 => [Guide.project],
      4 => [Guide.resources, Guide.apply, Guide.renew],
      5 => [Guide.drives, Guide.transfer],
      3 => [Guide.dashboard, Guide.discover],
      _ => [Guide.discover, Guide.jobs, Guide.resources],
    },
  };
  Widget guideButton({VoidCallback? close}) => PopupMenuButton<Guide>(
    tooltip: 'Guides for this screen',
    icon: const Icon(Icons.help_outline, size: 20),
    enabled: !panelBusy && !busy && !starting,
    onSelected: (g) {
      close?.call();
      runGuide(g);
    },
    itemBuilder: (_) => [
      for (final g in relevant) PopupMenuItem(value: g, child: Text(g.title)),
    ],
  );

  Future<void> resetGuides() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Reset guides?'),
        content: const Text(
          'Clear this account’s guide progress and restore startup suggestions on this device. Your settings and keys stay unchanged.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Reset guides'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    for (final b in [guideBook, GuideBook(null)]) {
      await b.load();
      await b.reset();
    }
    if (mounted) notice(context, 'Guides reset.');
  }

  Future<void> help() async {
    await guideBook.load();
    if (!mounted) return;
    final choice = await Navigator.push<_Selection>(
      context,
      MaterialPageRoute(builder: (_) => _GuideLibrary(this)),
    );
    if (mounted && choice != null) await runGuide(choice.$1, from: choice.$2);
  }

  Future<void> runGuide(Guide g, {int? from}) async {
    if (!mounted || !canGuide) return;
    if (g == Guide.setup) {
      await onboard(manual: true);
      return;
    }
    if (g.tour) {
      await tour(g, from);
      return;
    }
    final action = await walkThrough(context, guideBook, g);
    if (!mounted || action == null || !canGuide) return;
    switch (g) {
      case Guide.login:
        localTokens();
      case Guide.ssh:
        accessPages[0] = 1;
        openHub(_Hub.access, 0);
      case Guide.pair:
        accessPages[2] = action == 'receive' ? 1 : 0;
        openHub(_Hub.access, 2);
      case Guide.transfer:
        navigate(5);
        selectSection(0);
        updateHome(() => expandedPages.add(workspaceKey));
      case Guide.launch:
        await startApp(guided: true);
      case Guide.connect:
        navigate(1);
        selectSection(0);
      case Guide.notifications:
      case Guide.alerts:
        notificationsPage = g == Guide.alerts ? 1 : 2;
        openHub(_Hub.settings, 2);
      case Guide.apply:
      case Guide.renew:
        if (project != null && !canManageMembers) {
          navigate(4);
          selectSection(0);
          notice(
            context,
            'Check project access in Allocations. Only project administrators can apply for this project.',
          );
          return;
        }
        if (g == Guide.apply) {
          await guidedGrant();
        } else {
          await startRenewal(project);
        }
      case Guide.model:
        openHub(_Hub.settings, 3);
      case Guide.agent:
        accessPages[3] = 0;
        openHub(_Hub.access, 3);
      default:
        break;
    }
  }

  Future<void> tour(Guide g, int? from) async {
    await guideBook.load();
    if (!mounted || !canGuide) return;
    if (g == Guide.terminal) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => TerminalPreview(guideBook, from)),
      );
      return;
    }
    if (g == Guide.assistant) {
      openChat(tourStart: from ?? guideBook.step(g));
      return;
    }
    final originalTab = tab,
        originalHub = hub,
        originalAccess = accessTab,
        originalSettings = settingsTab;
    final originalSections = Map<int, int>.from(viewMemory.sections);
    final originalHistory = priorPages.toList(),
        originalForward = laterPages.toList();
    const destinations = {
      Guide.dashboard: 3,
      Guide.jobs: 1,
      Guide.drives: 5,
      Guide.project: 2,
      Guide.resources: 4,
    };
    const menu = {
      'Dashboard': 3,
      'Jobs': 1,
      'Drives': 5,
      'Resources': 4,
      'Project': 2,
    };
    if (g == Guide.access) {
      openHub(_Hub.access, 0);
    }
    if (destinations[g] case final dest?) {
      if (dest != 2 || project != null) {
        navigate(dest);
        if (dest != 3) selectSection(0);
      }
    }
    void follow(String label) {
      if (!mounted) return;
      if (g == Guide.discover) {
        final dest = menu[label];
        if (dest != null && (dest != 2 || project != null)) {
          navigate(dest);
          if (dest == 1) selectSection(0);
        }
      } else if (g == Guide.access) {
        final i = _Hub.access.tabs.indexOf(label);
        if (i >= 0) openHub(_Hub.access, i);
      } else if (destinations[g] == tab) {
        final i = _sections[tab]?.indexOf(label) ?? -1;
        if (i >= 0) selectSection(i);
      }
    }

    Future<void> prepare(Lesson l) async {
      if (!mounted) return;
      final scaffold = guideScaffold.currentState;
      final drawer = scaffold?.hasDrawer == true;
      final useDrawer =
          g == Guide.discover && l.target != 'Details' ||
          g == Guide.project && l.target == 'Switch workspace';
      if (g == Guide.jobs &&
          tab == 1 &&
          section != 0 &&
          l.target != 'Applications') {
        selectSection(0);
      }
      if (g == Guide.discover &&
          l.target == 'Details' &&
          (tab != 1 || section != 0 || hub != null)) {
        follow('Jobs');
      }
      if (g == Guide.access && l.target == 'On this device') {
        openHub(_Hub.access, 0);
      }
      if (drawer && scaffold!.isDrawerOpen != useDrawer) {
        if (useDrawer) {
          scaffold.openDrawer();
        } else {
          scaffold.closeDrawer();
        }
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }

    await spotlight(
      context,
      guideBook,
      g,
      lessons: tours[g]!
          .where((lesson) => _visibleAt(lesson.target, detail))
          .map(
            (lesson) =>
                g == Guide.jobs &&
                    !workspaceDetail.full &&
                    lesson.target == 'Adjust time'
                ? const Lesson(
                    'Show details',
                    'More job actions',
                    'Expand a job to adjust time, clone it or view connection and queue information.',
                  )
                : lesson,
          )
          .toList(),
      prepare: prepare,
      navigate: follow,
      from: from,
    );
    if (!mounted) return;
    guideScaffold.currentState?.closeDrawer();
    if (tab != originalTab) navigate(originalTab);
    updateHome(() {
      hub = originalHub;
      accessTab = originalAccess;
      settingsTab = originalSettings;
      viewMemory.sections
        ..clear()
        ..addAll(originalSections);
      priorPages
        ..clear()
        ..addAll(originalHistory);
      laterPages
        ..clear()
        ..addAll(originalForward);
    });
  }
}

class _GuideLibrary extends StatefulWidget {
  const _GuideLibrary(this.home);
  final _HomeState home;
  @override
  State<_GuideLibrary> createState() => _GuideLibraryState();
}

class _GuideLibraryState extends State<_GuideLibrary> {
  _HomeState get home => widget.home;
  late Future<KeyReadiness> check = home.keyStatus();
  void pick(Guide g, [int? from]) =>
      Navigator.pop<_Selection>(context, (g, from));
  Widget row(Guide g) {
    final state = home.guideBook.state(g);
    final label = switch (state) {
      'done' => 'Completed · Replay',
      'dismissed' => 'Hidden · Open manually',
      _ when state.contains('/') =>
        'Resume at step ${home.guideBook.step(g) + 1}',
      _ =>
        g.tour ? '${tours[g]!.length} steps' : '${paths[g]?.length ?? 0} steps',
    };
    if (!g.tour) {
      return Card(
        child: ListTile(
          leading: Icon(g.icon),
          title: Text(g.title),
          subtitle: Text(label),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => pick(g),
        ),
      );
    }
    final lessons = tours[g]!;
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: Icon(g.icon),
            title: Text(g.title),
            subtitle: Text(label),
            trailing: const Icon(Icons.play_circle_outline),
            onTap: () => pick(g),
          ),
          ExpansionTile(
            title: const Text('Jump to step'),
            children: [
              for (final (i, l) in lessons.indexed)
                ListTile(
                  leading: Text('${i + 1}'),
                  title: Text(l.title),
                  onTap: () => pick(g, i),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget list(List<Widget> items) =>
      ListView(padding: const EdgeInsets.all(14), children: items);
  Widget status(Guide g, String title, bool? ready) => ListTile(
    leading: Icon(
      ready == true
          ? Icons.check_circle_outline
          : ready == false
          ? Icons.radio_button_unchecked
          : Icons.help_outline,
      color: ready == true ? Theme.of(context).colorScheme.primary : null,
    ),
    title: Text(title),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => pick(g),
  );
  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Help & guides'),
        actions: [
          IconButton(
            tooltip: 'Interface detail',
            icon: const Icon(Icons.tune),
            onPressed: home.chooseDetail,
          ),
        ],
        bottom: const TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(text: 'Getting started'),
            Tab(text: 'Wizards'),
            Tab(text: 'Tours'),
          ],
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: TabBarView(
              children: [
                list([
                  _caption('This device'),
                  if (home.api.demo)
                    const SettingNotice(
                      'Offline demo · Sign in to check device setup. You can try the guides here.',
                    )
                  else ...[
                    Card(
                      child: Column(
                        children: [
                          status(
                            Guide.login,
                            home.needsTokens
                                ? 'Review workspace tokens'
                                : home.signInMethod,
                            !home.needsTokens,
                          ),
                          FutureBuilder(
                            future: check,
                            builder: (c, s) {
                              final result =
                                  s.connectionState == ConnectionState.done
                                  ? s.data
                                  : null;
                              return status(
                                Guide.ssh,
                                result?.label ?? 'Checking SSH keys…',
                                result == null || result == KeyReadiness.unknown
                                    ? null
                                    : result == KeyReadiness.ready,
                              );
                            },
                          ),
                          status(
                            Guide.notifications,
                            home.alerts.enabled
                                ? 'System alerts enabled'
                                : 'System alerts off · Optional',
                            home.alerts.enabled,
                          ),
                        ],
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton(
                          onPressed: () => pick(Guide.setup),
                          child: const Text('Run setup wizard'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              setState(() => check = home.keyStatus()),
                          icon: const Icon(Icons.refresh),
                          label: const Text('Check again'),
                        ),
                      ],
                    ),
                  ],
                  _caption('Explore the app'),
                  row(Guide.discover),
                  for (final g in Guide.values.where(
                    (g) =>
                        g != Guide.setup &&
                        g != Guide.discover &&
                        home.guideBook.state(g).contains('/'),
                  ))
                    row(g),
                ]),
                list([
                  _caption('Access'),
                  for (final g in [Guide.login, Guide.ssh, Guide.pair]) row(g),
                  _caption('Jobs and resources'),
                  for (final g in [
                    Guide.launch,
                    Guide.connect,
                    Guide.transfer,
                    Guide.apply,
                    Guide.renew,
                  ])
                    row(g),
                  _caption('Notifications and Assistant'),
                  for (final g in [
                    Guide.notifications,
                    Guide.alerts,
                    Guide.model,
                    Guide.agent,
                  ])
                    row(g),
                ]),
                list([for (final g in tours.keys) row(g)]),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
