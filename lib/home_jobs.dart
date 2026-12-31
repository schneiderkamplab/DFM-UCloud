part of 'main.dart';

extension _HomeJobs on _HomeState {
  void showSubmission(String? scope, String label, String id) {
    if (!mounted) return;
    board.checked = null;
    rememberView();
    updateHome(() {
      allJobs = false;
      directoryController.select(scope, label);
      navigation.page = WorkspacePage.jobs;
      restoreView();
      viewMemory.sections.remove(1);
      localSearch.clear();
      activeJobs.submittedJob(scope, id);
      rememberLocation();
    });
    notice(context, 'Submitted job $id');
    load();
  }

  bool get sideBySide => split && tab == 1 && section == 0 && paneFits;
  Widget detailPane() {
    final space = globalJobs ? board.spaces[activeJobs.selected?.scope] : null;
    final scope = globalJobs ? activeJobs.selected?.scope : project;
    final label = space?.name ?? title;
    final active = activeJobs.detail(
      scope,
      globalJobs ? space?.running ?? const [] : jobs,
      globalJobs ? space?.waiting ?? const [] : queue,
    );
    if (active == null) {
      return Center(
        child: Text(
          activeJobs.selected == null
              ? 'Select a job to view details'
              : loading
              ? 'Refreshing job…'
              : 'This job is no longer in the active list.',
        ),
      );
    }
    return JobView(
      api,
      scope,
      active,
      space?.connection(active) ?? connectionsFor(active),
      label,
      detail: workspaceDetail,
      key: ValueKey((scope, activeJobs.selected)),
      ask: (draft) => openChat(draft: draft),
      onSubmitted: (id) => showSubmission(scope, label, id),
      paneClose: (changed) {
        updateHome(activeJobs.closeDetails);
        if (changed) {
          board.checked = null;
          load(quiet: true);
        }
      },
    );
  }

  Future<void> openRun(
    String? scope,
    String label,
    Json job,
    JobConnections info,
  ) async {
    if (sideBySide && (globalJobs || scope == project)) {
      updateHome(() => activeJobs.select(scope, job['id']));
      return;
    }
    String? submitted;
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => JobView(
          api,
          scope,
          job,
          info,
          label,
          detail: workspaceDetail,
          ask: (draft) => openChat(draft: draft),
          onSubmitted: (id) => submitted = id,
        ),
      ),
    );
    if (submitted != null) {
      showSubmission(scope, label, submitted!);
      return;
    }
    if (created == true) board.checked = null;
    if (mounted &&
        (!loading || created == true) &&
        (tab != 3 ||
            board.checked == null ||
            refreshPolicy.stale(board.checked!))) {
      load(quiet: true);
    }
  }

  Future<void> startApp({
    bool guided = false,
    String? application,
    String? folder,
    String? file,
    bool openWith = false,
    String? archiveFormat,
  }) async {
    if (busy) return;
    final pick = !openWith && (tab == 3 || globalJobs);
    final destination = pick ? await chooseDestination() : null;
    if (!mounted || (pick && destination == null)) return;
    var selected = destination == null ? project : destination.id;
    var name = destination?.name ?? title;
    final owner = api.user;
    final id = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => StatefulBuilder(
          builder: (c, rebuild) {
            final spaces = accountSpaces;
            return Launch(
              api,
              selected,
              name,
              key: ValueKey(selected),
              initialApp: application,
              detail: workspaceDetail,
              guided: guided || workspaceDetail.basic && !openWith,
              openWith: openWith,
              archiveFormat: archiveFormat,
              initialFolder: folder,
              initialFile: file,
              changeWorkspace:
                  spaces.length < 2 ||
                      file != null ||
                      folder != null ||
                      openWith ||
                      application != null
                  ? null
                  : () async {
                      final choice = await _workspacePicker(
                        c,
                        spaces,
                        selected ?? personalId,
                        'Where should it run?',
                      );
                      if (!mounted ||
                          !c.mounted ||
                          choice == null ||
                          choice == (selected ?? personalId) ||
                          api.closed ||
                          api.user != owner ||
                          !accountSpaces.containsKey(choice)) {
                        return;
                      }
                      rebuild(() {
                        selected = choice == personalId ? null : choice;
                        name = accountSpaces[choice]!;
                        guided = true;
                      });
                    },
            );
          },
        ),
      ),
    );
    if (mounted && id != null) {
      showSubmission(selected, name, id);
    }
  }
}
