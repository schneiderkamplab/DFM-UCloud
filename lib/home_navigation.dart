part of 'main.dart';

extension _HomeNavigation on _HomeState {
  void rememberView() {
    if (tab == 3) return;
    final v = viewMemory;
    v.search[tab] = localSearch.text;
    v.jobs = activeJobs.status;
    v.members = memberFilter;
    v.balance = balanceFilter;
    v.provider = providerFilter;
    v.tab = tab;
  }

  void restoreView() {
    final v = viewMemory;
    localSearch.text = v.search[tab] ?? '';
    activeJobs.selection = defaultJobSelection;
    activeJobs.status = v.jobs;
    memberFilter = v.members;
    balanceFilter = v.balance;
    providerFilter = v.provider;
  }

  void resetSearch() {
    activeJobs.status = null;
    activeJobs.selection = defaultJobSelection;
    memberFilter = _MemberFilter.all;
    balanceFilter = _BalanceFilter.all;
    providerFilter = null;
    localSearch.clear();
  }

  void selectWorkspace(String? id, String label, WorkspacePage page) {
    final dest = page.index;
    if (busy || starting || panelBusy) return;
    if (project != id) {
      navigation.resetHistory();
    } else if (tab != dest) {
      rememberPage();
    }
    hub = null;
    final changed = project != id || tab == 3 || allJobs;
    allJobs = false;
    rememberView();
    updateHome(() {
      activeJobs.enterWorkspace(project, id);
      directoryController.select(id, label);
      navigation.page = page;
      rememberLocation();
      restoreView();
    });
    if (changed || page == WorkspacePage.project) {
      load();
    } else if (page != WorkspacePage.drives) {
      load(quiet: true);
    }
  }

  void selectPage(WorkspacePage page) {
    final dest = page.index;
    if (busy || starting || panelBusy) return;
    if (hub != null) closeHub();
    if (dest == tab) return;
    if (page != WorkspacePage.dashboard) {
      goSpace(project, title, dest);
      return;
    }
    rememberPage();
    updateHome(() {
      rememberView();
      allJobs = false;
      navigation.page = WorkspacePage.dashboard;
      rememberLocation();
      resetSearch();
    });
    if (loading ||
        board.directoryError != null ||
        board.spaces.length != workspaceCount ||
        projects.any((p) => !board.spaces.containsKey(p['id'])) ||
        board.checked == null ||
        refreshPolicy.stale(board.checked!) ||
        errors.isNotEmpty) {
      load();
    }
  }
}
