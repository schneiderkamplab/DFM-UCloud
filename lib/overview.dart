part of 'main.dart';

extension _Overview on _HomeState {
  Widget workspaceOverview() {
    final active = [...jobs, ...queue];
    final partial =
        failed(WorkspaceSource.running) || failed(WorkspaceSource.queued);
    final count = jobCount(active.length, partial);
    final stamp = workspaceStamp;
    Widget section(String name, String link, int dest) => Row(
      children: [
        Expanded(child: Text(name, style: strong.copyWith(fontSize: 18))),
        TextButton(
          onPressed: () {
            navigate(dest);
            if (tab == dest) {
              updateHome(() {
                viewMemory.sections.remove(dest);
                localSearch.clear();
                if (dest == 1) activeJobs.status = null;
                if (dest == 4) {
                  providerFilter = null;
                  balanceFilter = _BalanceFilter.all;
                }
              });
            }
          },
          child: Text(link),
        ),
      ],
    );
    final runs = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        section('Active jobs · $count', 'All jobs', 1),
        if (active.isEmpty && !loading)
          panel(
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                partial
                    ? 'Active job list incomplete'
                    : 'No active jobs. Start an app or review a past job.',
              ),
            ),
          ),
        for (final job in active.take(5)) activeJob(job),
        TextButton(
          onPressed: () {
            navigate(1);
            if (tab == 1) {
              updateHome(() {
                viewMemory.sections[1] = 1;
                localSearch.clear();
                viewMemory.history.outcome = 'All outcomes';
              });
            }
          },
          child: const Row(
            children: [
              Expanded(child: Text('View past jobs & rerun')),
              Icon(Icons.chevron_right),
            ],
          ),
        ),
      ],
    );
    final allocations = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        section('Allocations', 'View all', 4),
        for (final a in balances.take(3))
          InkWell(
            onTap: () {
              navigate(4);
              if (tab == 4) {
                updateHome(() {
                  viewMemory.sections.remove(4);
                  balanceFilter = _BalanceFilter.all;
                  providerFilter = a.provider;
                  localSearch.text = a.name;
                });
              }
            },
            child: _BalanceCard(a, this),
          ),
        if (balances.isEmpty && !loading)
          Text(
            failed(WorkspaceSource.allocations)
                ? 'Allocations unavailable'
                : 'No allocations to display',
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: groupTint,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            children: [
              if (MediaQuery.sizeOf(context).width < 760 && api.demo)
                Text('DEMO', style: strong),
              Text(stamp, style: small),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (_, c) => c.maxWidth >= 760
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: runs),
                    const SizedBox(width: 18),
                    Expanded(flex: 5, child: allocations),
                  ],
                )
              : Column(children: [runs, allocations]),
        ),
      ],
    );
  }
}
