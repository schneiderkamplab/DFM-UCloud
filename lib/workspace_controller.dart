import 'refresh_policy.dart';
import 'workspace_routes.dart';

enum WorkspaceSource {
  directory('Projects', null),
  running('Jobs', Feed.activity),
  queued('Queue', Feed.activity),
  addresses('Public IPs', Feed.activity),
  allocations('Allocations', Feed.allocations),
  members('Members', Feed.members);

  const WorkspaceSource(this.label, this.feed);
  final String label;
  final Feed? feed;
}

typedef RefreshScope = ({
  Object api,
  String user,
  String? project,
  WorkspacePage page,
  int section,
  bool global,
});

/// A request belongs to a single account and route. An older response cannot
/// finish a newer load, including when the same workspace is revisited.
class WorkspaceController {
  int generation = 0;
  RefreshScope? _scope;
  Future<void>? _pending;
  final failures = <WorkspaceSource, String>{};
  final successes = <WorkspaceSource, DateTime>{};
  final lastRows = <WorkspaceSource, List<String>>{};
  Future<void> run(
    RefreshScope scope, {
    required bool quiet,
    required bool loading,
    required Future<void> Function() fetch,
  }) {
    if (quiet && loading && _scope == scope && _pending != null) {
      return _pending!;
    }
    if (quiet && scope.page != _scope?.page) {
      failures.removeWhere(
        (k, _) =>
            k.feed != null &&
            !workspaceFeeds(scope.page.index, scope.section).contains(k.feed),
      );
    }
    if (!quiet ||
        scope.user != _scope?.user ||
        scope.project != _scope?.project ||
        scope.api != _scope?.api) {
      clear();
    }
    _scope = scope;
    return _pending = fetch();
  }

  void clear() {
    failures.clear();
    successes.clear();
    lastRows.clear();
  }

  void success(WorkspaceSource source, Iterable<String> rows) {
    failures.remove(source);
    successes[source] = DateTime.now();
    lastRows[source] = rows.take(20).toList(growable: false);
  }

  void fail(WorkspaceSource source, String message, {required bool transient}) {
    failures[source] = message;
    if (!transient) {
      lastRows.remove(source);
      successes.remove(source);
    }
  }

  List<String> get messages => [
    for (final e in failures.entries) '${e.key.label} • ${e.value}',
  ];
}
