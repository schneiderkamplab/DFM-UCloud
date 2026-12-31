import 'cloud.dart';
import 'refresh_policy.dart';
import 'workspace_controller.dart';

/// Workspace requests without widget lifetimes or presentation state.
/// Only apply results while the caller still owns this request generation.
class WorkspaceLoader {
  WorkspaceLoader(
    this.api,
    this.project, {
    required this.current,
    required this.onError,
  });
  final Cloud api;
  final String? project;
  final bool Function() current;
  final void Function(WorkspaceSource, Object) onError;

  Future<void> read<T>(
    WorkspaceSource source,
    Future<T> Function() fetch,
    void Function(T) accept,
  ) async {
    if (!current()) return;
    try {
      final result = await fetch();
      if (current()) accept(result);
    } catch (error) {
      if (current()) onError(source, error);
    }
  }

  Future<void> load(
    Set<Feed> feeds, {
    required bool includeMembers,
    required void Function(WorkspaceSource, List<Json>) accept,
    required void Function(Json) members,
  }) async {
    Future<void> activity(WorkspaceSource source, String state) async {
      await read(
        source,
        () => api.list(
          'jobs/browse',
          project: project,
          query: {
            'filterState': state,
            'includeApplication': 'true',
            'includeProduct': 'true',
            'includeUpdates': 'true',
          },
        ),
        (items) => accept(
          source,
          items.where((j) {
            final owner = j['owner'];
            if (owner is Map &&
                owner.containsKey('project') &&
                owner['project'] != project) {
              return false;
            }
            return j['status']?['state'] == state;
          }).toList(),
        ),
      );
    }

    await Future.wait([
      if (feeds.contains(Feed.activity)) ...[
        activity(WorkspaceSource.running, 'RUNNING'),
        activity(WorkspaceSource.queued, 'IN_QUEUE'),
      ],
      if (feeds.contains(Feed.allocations))
        read(
          WorkspaceSource.allocations,
          () => api.list('accounting/v2/browseWallets', project: project),
          (rows) => accept(WorkspaceSource.allocations, rows),
        ),
      if (project != null && includeMembers)
        read(
          WorkspaceSource.members,
          () => api.request(
            'projects/v2/retrieve',
            project: project,
            query: {'id': project!, 'includeMembers': 'true'},
          ),
          members,
        ),
    ]);
  }
}
