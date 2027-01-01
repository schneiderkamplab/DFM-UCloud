part of 'main.dart';

extension _QuickFind on _HomeState {
  Future<void> quickFind() async {
    if (busy || starting || panelBusy) return;
    final scope = project, account = api.user, connection = api;
    final targets = <(IconData, String, String, VoidCallback)>[
      (
        Icons.dashboard_outlined,
        'Dashboard',
        'Across workspaces',
        () => navigate(3),
      ),
      (Icons.chat_outlined, 'Assistant', 'Personal chat', () => openChat()),
      (Icons.home_outlined, 'Overview', title, () => navigate(0)),
      for (final entry in WorkspaceRoute.byPage.entries)
        if (entry.key != 2 || scope != null)
          for (final sub in entry.value)
            (
              switch (entry.key) {
                1 => Icons.terminal,
                2 => Icons.group_outlined,
                5 => Icons.folder_outlined,
                _ => Icons.pie_chart_outline,
              },
              sub.title,
              '${sub.parent.title} · $title',
              () {
                navigate(entry.key);
                selectSection(sub.section);
              },
            ),
      (
        Icons.tune,
        'Interface detail',
        'Beginner · Advanced · Expert',
        chooseDetail,
      ),
      (
        Icons.refresh,
        'Automatic refresh',
        'Settings · Appearance',
        () => openHub(_Hub.settings, 1),
      ),
      (
        Icons.folder_outlined,
        'Storage scans',
        'Settings · Appearance',
        () => openHub(_Hub.settings, 1),
      ),
      for (final name in accountPages)
        (Icons.person_outline, name, 'Account', () => accountPage(name)),
      for (final h in _Hub.values)
        for (final sub in h.tabs.indexed)
          (h.icon, sub.$2, h.title, () => openHub(h, sub.$1)),
      if (!globalJobs && tab != 3)
        for (final job in [...jobs, ...queue])
          (
            Icons.terminal,
            jobName(job),
            'Job #${job["id"]} · $title',
            () => openRun(scope, title, job, connectionsFor(job)),
          ),
      for (final path in viewMemory.drives.recent)
        (
          Icons.folder_open,
          path.split('/').last,
          'Recent · $path',
          () => findRemote(Destination.folder, path, link: true),
        ),
      for (final item in accountSpaces.entries)
        (
          Icons.swap_horiz,
          item.value,
          'Switch workspace',
          () =>
              goSpace(item.key == personalId ? null : item.key, item.value, 0),
        ),
    ];
    final aliases = {
      for (final route in WorkspaceRoute.values) route.title: route.aliases,
    };
    var query = '';
    var highlighted = 0;
    final rowKeys = <int, GlobalKey>{};

    final chosen = await showDialog<VoidCallback>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) {
          final link = workspaceLink(api.origin, query);
          final matches = targets
              .where(
                (v) => query
                    .split(' ')
                    .every(
                      (word) => '${v.$2} ${v.$3} ${aliases[v.$2] ?? ''}'
                          .toLowerCase()
                          .contains(word.toLowerCase()),
                    ),
              )
              .toList();
          if (query.contains('://')) {
            matches.clear();
            if (link != null) {
              matches.add((
                Icons.link,
                'Open ${link.$1.name}',
                title,
                () => findRemote(link.$1, link.$2, link: true),
              ));
            }
          } else if (query.isNotEmpty) {
            matches.addAll([
              (
                Icons.apps,
                'Search applications',
                title,
                () => findRemote(Destination.app, query),
              ),
              (
                Icons.folder_open,
                'Search within a folder',
                title,
                () => findRemote(Destination.folder, query),
              ),
            ]);
          } else {
            if (laterPages.isNotEmpty) {
              matches.insert(0, (
                Icons.arrow_forward,
                'Forward',
                'Alt + →',
                () => traverse(true),
              ));
            }
            if (priorPages.isNotEmpty) {
              matches.insert(0, (
                Icons.arrow_back,
                'Back',
                'Alt + ←',
                () => traverse(false),
              ));
            }
          }
          return Dialog(
            insetPadding: const EdgeInsets.all(14),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 580, maxHeight: 540),
              child: Column(
                children: [
                  Focus(
                    canRequestFocus: false,
                    onKeyEvent: (_, event) {
                      if (event is KeyUpEvent || matches.isEmpty) {
                        return KeyEventResult.ignored;
                      }
                      final delta = switch (event.logicalKey) {
                        LogicalKeyboardKey.arrowDown => 1,
                        LogicalKeyboardKey.arrowUp => -1,
                        _ => 0,
                      };
                      if (delta == 0) return KeyEventResult.ignored;
                      update(
                        () => highlighted = (highlighted + delta).clamp(
                          0,
                          matches.length - 1,
                        ),
                      );
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!c.mounted) return;
                        final row = rowKeys[highlighted]?.currentContext;
                        if (row != null) {
                          Scrollable.ensureVisible(
                            row,
                            alignmentPolicy: delta > 0
                                ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
                                : ScrollPositionAlignmentPolicy
                                      .keepVisibleAtStart,
                          );
                        }
                      });
                      return KeyEventResult.handled;
                    },
                    child: TextField(
                      autofocus: true,
                      onChanged: (v) => update(() {
                        query = v.trim();
                        highlighted = 0;
                      }),
                      onSubmitted: (_) {
                        if (matches.isNotEmpty) {
                          Navigator.pop(c, matches[highlighted].$4);
                        }
                      },
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: 'Find pages, jobs, folders…',
                        suffixIcon: IconButton(
                          onPressed: () => Navigator.pop(c),
                          tooltip: 'Close search',
                          icon: const Icon(Icons.close),
                        ),
                      ),
                    ),
                  ),
                  if (matches.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(18),
                      child: Text(
                        'Use a UCloud job, folder, application or grant link.',
                      ),
                    ),
                  Expanded(
                    child: ListView.builder(
                      key: ValueKey(query),
                      itemCount: matches.length,
                      itemBuilder: (_, i) {
                        final (icon, name, detail, go) = matches[i];
                        return ListTile(
                          key: rowKeys.putIfAbsent(i, () => GlobalKey()),
                          selected: highlighted == i,
                          selectedTileColor: Theme.of(c)
                              .colorScheme
                              .secondaryContainer,
                          selectedColor: Theme.of(c)
                              .colorScheme
                              .onSecondaryContainer,
                          leading: Icon(icon),
                          title: Text(name),
                          subtitle: Text(detail),
                          onTap: () => Navigator.pop(c, go),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (mounted &&
        project == scope &&
        connection == api &&
        api.user == account &&
        !api.closed &&
        !busy &&
        !starting &&
        !panelBusy) {
      chosen?.call();
    }
  }
}
