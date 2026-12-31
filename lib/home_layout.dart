part of 'main.dart';

extension _HomeLayout on _HomeState {
  Widget homeLayout() => LayoutBuilder(
    builder: (context, c) {
      paneFits = c.maxWidth >= 1200;
      final wide = c.maxWidth >= 760;
      final compact = c.maxWidth - (wide ? 206 : 0) < 650;
      final global = navigation.page == WorkspacePage.dashboard;
      final pinned =
          pinDrives &&
          c.maxWidth >= 360 &&
          MediaQuery.textScalerOf(context).scale(14) <= 17;
      final moreIndex = pinned ? 4 : 3;
      final smallHeader =
          c.maxWidth < 360 ||
          (compact && MediaQuery.textScalerOf(context).scale(16) > 20);
      final labelled = !global;
      const tabs = [
        'Overview',
        'Jobs',
        'Project',
        'Dashboard',
        'Resources',
        'Drives',
      ];
      const icons = [
        Icons.home_outlined,
        Icons.terminal,
        Icons.group_outlined,
        Icons.dashboard_outlined,
        Icons.pie_chart_outline,
        Icons.folder_open_outlined,
      ];
      final admin = canManageMembers;
      void closeMenu() {
        if (!wide) Navigator.pop(context);
      }

      Widget navItem(int n) => GuideAnchor(
        tabs[n],
        ListTile(
          dense: true,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          selected: hub == null && tab == n,
          selectedTileColor: selectionTint,
          selectedColor: blue,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          horizontalTitleGap: 8,
          minLeadingWidth: 20,
          leading: Icon(
            icons[n],
            size: 18,
            color: hub == null && tab == n ? blue : muted,
          ),
          title: Text(
            tabs[n],
            style: TextStyle(
              fontSize: 14,
              color: hub == null && tab == n ? blue : ink,
              fontWeight: hub == null && tab == n
                  ? FontWeight.w600
                  : FontWeight.w400,
            ),
          ),
          onTap: () {
            closeMenu();
            navigate(n);
          },
        ),
      );
      Widget spacePicker() => _WorkspaceHeading(
        null,
        name: title,
        sidebar: true,
        change: busy || starting ? null : () => switchWorkspace(closeMenu),
      );
      final pageTitle = Text(
        wide && tab == 0 ? 'Workspace overview' : tabs[tab],
        style: TextStyle(
          fontSize: wide ? 22 : 17,
          color: ink,
          fontWeight: FontWeight.w700,
          letterSpacing: -.5,
        ),
        overflow: TextOverflow.ellipsis,
      );
      final pinTools = c.maxHeight >= 670;
      final nav = ListTileTheme(
        data: ListTileThemeData(
          minTileHeight: _hitHeight(context, 38),
          dense: true,
          minVerticalPadding: 1,
        ),
        child: Material(
          color: groupTint,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(10, pinTools ? 10 : 4, 10, 6),
                  children: [
                    Padding(
                      padding: EdgeInsets.only(
                        left: 9,
                        bottom: pinTools ? 10 : 2,
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.cloud_rounded, size: 29, color: blue),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'UCloud',
                              style: TextStyle(
                                color: ink,
                                fontSize: 21,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -.6,
                              ),
                            ),
                          ),
                          if (c.maxWidth < 480 && hub == null)
                            guideButton(close: closeMenu),
                          IconButton(
                            tooltip: 'Quick find',
                            icon: const Icon(Icons.search),
                            onPressed: () {
                              closeMenu();
                              quickFind();
                            },
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(left: 8, bottom: 4),
                      child: Text('Across workspaces', style: small),
                    ),
                    navItem(3),
                    ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                      ),
                      horizontalTitleGap: 8,
                      minLeadingWidth: 20,
                      leading: const Icon(Icons.chat_bubble_outline, size: 18),
                      title: const Text('Assistant'),
                      onTap: busy || starting
                          ? null
                          : () {
                              closeMenu();
                              openChat();
                            },
                    ),
                    Divider(height: pinTools ? 14 : 6),
                    Padding(
                      padding: EdgeInsets.only(left: 8),
                      child: Text('Workspace', style: small),
                    ),
                    if (!wide || tab != 1) spacePicker(),
                    for (final n in [0, 1, 5, if (project != null) 2, 4])
                      navItem(n),
                    if (!pinTools) ...hubItems(closeMenu),
                  ],
                ),
              ),
              const Divider(height: 1),
              if (pinTools) ...hubItems(closeMenu),
            ],
          ),
        ),
      );
      final shortcut = Platform.isMacOS;
      return PopScope(
        canPop: hub == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && hub != null) closeHub();
        },
        child: CallbackShortcuts(
          bindings: hub != null
              ? {const SingleActivator(LogicalKeyboardKey.escape): closeHub}
              : {
                  const SingleActivator(
                    LogicalKeyboardKey.arrowLeft,
                    alt: true,
                  ): () =>
                      traverse(false),
                  const SingleActivator(
                    LogicalKeyboardKey.arrowRight,
                    alt: true,
                  ): () =>
                      traverse(true),
                  SingleActivator(
                    LogicalKeyboardKey.keyK,
                    meta: shortcut,
                    control: !shortcut,
                  ): quickFind,
                  if (sideBySide && activeJobs.selected != null)
                    const SingleActivator(LogicalKeyboardKey.escape): () =>
                        updateHome(activeJobs.closeDetails),
                  SingleActivator(
                    LogicalKeyboardKey.keyR,
                    meta: shortcut,
                    control: !shortcut,
                  ): () {
                    refreshWorkspace();
                  },
                  SingleActivator(
                    LogicalKeyboardKey.keyF,
                    meta: shortcut,
                    control: !shortcut,
                  ): () {
                    if (tab == 0) navigate(1);
                    (tab == 3 ? board.focus : localFocus).requestFocus();
                  },
                  SingleActivator(
                    LogicalKeyboardKey.digit1,
                    meta: shortcut,
                    control: !shortcut,
                  ): () =>
                      navigate(3),
                  SingleActivator(
                    LogicalKeyboardKey.digit2,
                    meta: shortcut,
                    control: !shortcut,
                  ): () =>
                      navigate(1),
                },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              key: guideScaffold,
              bottomNavigationBar:
                  wide || MediaQuery.sizeOf(context).height < 560
                  ? null
                  : Builder(
                      builder: (c) => NavigationBar(
                        height: 64,
                        selectedIndex: hub != null
                            ? moreIndex
                            : switch (navigation.page) {
                                WorkspacePage.dashboard => 0,
                                WorkspacePage.jobs => 1,
                                WorkspacePage.drives when pinned => 3,
                                _ => moreIndex,
                              },
                        onDestinationSelected: busy || starting
                            ? null
                            : (i) {
                                switch (i) {
                                  case 0:
                                    navigate(3);
                                  case 1:
                                    navigate(1);
                                  case 2:
                                    openChat();
                                  case 3 when pinned:
                                    selectPage(WorkspacePage.drives);
                                  default:
                                    Scaffold.of(c).openDrawer();
                                }
                              },
                        destinations: [
                          NavigationDestination(
                            icon: Icon(Icons.dashboard_outlined),
                            label: 'Dashboard',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.terminal),
                            label: 'Jobs',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.chat_bubble_outline),
                            label: 'Assistant',
                          ),
                          if (pinned)
                            const NavigationDestination(
                              icon: Icon(Icons.folder_outlined),
                              label: 'Drives',
                            ),
                          NavigationDestination(
                            icon: const Icon(Icons.more_horiz),
                            tooltip: hub == null && !global && tab != 1
                                ? 'More · ${tabs[tab]}'
                                : 'More destinations',
                            label: 'More',
                          ),
                        ],
                      ),
                    ),
              drawer: wide ? null : Drawer(child: SafeArea(child: nav)),
              body: withScans(
                child: Row(
                  children: [
                    if (wide) SizedBox(width: 206, child: nav),
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Offstage(
                            offstage: hub != null,
                            child: ExcludeFocus(
                              excluding: hub != null,
                              child: Column(
                                children: [
                                  Material(
                                    color: surfaceCard,
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: wide ? 22 : 6,
                                        vertical: 9,
                                      ),
                                      child: Row(
                                        children: [
                                          if (!wide)
                                            Builder(
                                              builder: (ctx) => IconButton(
                                                icon: const Icon(Icons.menu),
                                                tooltip: 'Navigation',
                                                onPressed: () =>
                                                    Scaffold.of(ctx)
                                                        .openDrawer(),
                                              ),
                                            ),
                                          Expanded(
                                            child: !wide && !global && tab != 1
                                                ? _WorkspaceHeading(
                                                    pageTitle,
                                                    name:
                                                        api.demo &&
                                                            c.maxWidth < 360
                                                        ? 'DEMO · $title'
                                                        : title,
                                                    change: busy || starting
                                                        ? null
                                                        : () => switchWorkspace(
                                                            () {},
                                                          ),
                                                  )
                                                : Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      pageTitle,
                                                      if (tab == 1 &&
                                                          api.demo &&
                                                          c.maxWidth < 360)
                                                        Text(
                                                          'DEMO',
                                                          style: small,
                                                        ),
                                                    ],
                                                  ),
                                          ),
                                          if (api.demo &&
                                              tab != 0 &&
                                              (!labelled || c.maxWidth >= 360))
                                            Padding(
                                              padding: EdgeInsets.only(
                                                right: 6,
                                              ),
                                              child: Text(
                                                'DEMO',
                                                style: TextStyle(
                                                  color: sea,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          if (!wide &&
                                              (c.maxWidth >= 450 ||
                                                  (!labelled &&
                                                      c.maxWidth >= 360)) &&
                                              (Platform.isMacOS ||
                                                  Platform.isLinux ||
                                                  Platform.isWindows))
                                            IconButton(
                                              icon: const Icon(
                                                Icons.hub_outlined,
                                                size: 19,
                                              ),
                                              tooltip:
                                                  'Agent access · $agentLabel',
                                              onPressed: () =>
                                                  openHub(_Hub.access, 3),
                                            ),
                                          if (c.maxWidth >= 1200 &&
                                              tab == 1 &&
                                              section == 0)
                                            IconButton(
                                              tooltip: split
                                                  ? 'Single pane'
                                                  : 'Split view',
                                              isSelected: split,
                                              onPressed: () => updateHome(
                                                () => split = !split,
                                              ),
                                              icon: const Icon(
                                                Icons.vertical_split_outlined,
                                              ),
                                            ),
                                          if (c.maxWidth >= 480) guideButton(),
                                          if (tab == 0) sectionMenu(),
                                          IconButton(
                                            tooltip: shortcut
                                                ? 'Refresh  ⌘R'
                                                : 'Refresh',
                                            onPressed: loading || busy
                                                ? null
                                                : refreshWorkspace,
                                            icon: const Icon(
                                              Icons.refresh,
                                              size: 20,
                                            ),
                                          ),
                                          if (tab == 2 &&
                                              admin &&
                                              section == 0 &&
                                              !workspaceDetail.basic)
                                            ConstrainedBox(
                                              constraints: BoxConstraints(
                                                maxWidth: c.maxWidth < 360
                                                    ? 128
                                                    : 180,
                                              ),
                                              child: FilledButton.icon(
                                                style: FilledButton.styleFrom(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                      ),
                                                ),
                                                icon: const Icon(
                                                  Icons.add,
                                                  size: 17,
                                                ),
                                                label: const Text(
                                                  'Invite member',
                                                ),
                                                onPressed: busy || loading
                                                    ? null
                                                    : invite,
                                              ),
                                            ),
                                          if (tab < 4 &&
                                              tab != 2 &&
                                              smallHeader)
                                            IconButton.filled(
                                              tooltip: 'Start app',
                                              onPressed:
                                                  busy || directoryUnavailable
                                                  ? null
                                                  : startApp,
                                              icon: const Icon(Icons.add),
                                            )
                                          else if (tab < 4 && tab != 2)
                                            ConstrainedBox(
                                              constraints: BoxConstraints(
                                                maxWidth: c.maxWidth < 360
                                                    ? 112
                                                    : compact
                                                    ? 150
                                                    : 250,
                                              ),
                                              child: Tooltip(
                                                message: global
                                                    ? 'Choose launch workspace'
                                                    : 'Start app in $title',
                                                child: FilledButton.icon(
                                                  onPressed:
                                                      busy ||
                                                          directoryUnavailable
                                                      ? null
                                                      : startApp,
                                                  icon: const Icon(
                                                    Icons.add,
                                                    size: 18,
                                                  ),
                                                  label: Text(
                                                    'Start app',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (loading || busy)
                                    const LinearProgressIndicator(minHeight: 2)
                                  else
                                    const SizedBox(height: 2),
                                  Expanded(
                                    child: Row(
                                      children: [
                                        Expanded(
                                          flex: 5,
                                          child: directoryUnavailable
                                              ? directoryRecovery()
                                              : global
                                              ? activity(compact)
                                              : workspacePage(
                                                  wide && !sideBySide,
                                                  admin,
                                                ),
                                        ),
                                        if (sideBySide &&
                                            !directoryUnavailable) ...[
                                          const VerticalDivider(width: 1),
                                          Expanded(
                                            flex: 6,
                                            child: detailPane(),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (hub != null) hubPage(wide),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
