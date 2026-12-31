import 'package:collection/collection.dart';

import 'cloud.dart' show Json;
import 'job_search.dart';
import 'workspace_snapshot.dart';

typedef _JobSource = ({
  String? id,
  String label,
  List<Json> running,
  List<Json> waiting,
  List<Json> addresses,
  bool ipFailure,
});
typedef ActiveRun = (SpaceSnapshot, Json);
typedef JobSelection = ({String? owner, int days, String order});
const JobSelection defaultJobSelection = (
  owner: null,
  days: 0,
  order: 'Default',
);
typedef JobIdentity = ({String? scope, String id});

/// Filters and detail selection are separate so a tap cannot invalidate the
/// whole list. Job IDs are always compared within their workspace.
class ActiveJobsController {
  ActiveJobsController({DateTime Function()? now}) : _now = now ?? DateTime.now;
  final DateTime Function() _now;
  JobSelection selection = defaultJobSelection;
  String? status;
  JobIdentity? _selected, _submitted;
  JobIdentity? get selected => _selected;
  JobIdentity? get submitted => _submitted;
  (String, int, JobSelection)? _key;
  List<_JobSource> _inputs = const [];
  List<ActiveRun> get rows => _rows;
  List<ActiveRun> _rows = const [];

  void select(String? scope, String id) => _selected = (scope: scope, id: id);
  void submittedJob(String? scope, String id) {
    select(scope, id);
    _submitted = _selected;
    status = null;
  }

  void clearSubmission() => _submitted = null;
  void closeDetails() => _selected = null;
  void resetFocus() {
    closeDetails();
    clearSubmission();
  }

  void enterWorkspace(String? current, String? next) {
    clearSubmission();
    if (current != next || _selected?.scope != next) closeDetails();
  }

  void retainScopes(Map<String?, String> directory) {
    if (_inputs.any((source) => !directory.containsKey(source.id))) {
      _key = null;
      _inputs = const [];
      _rows = const [];
    }
    if (!directory.containsKey(_selected?.scope)) closeDetails();
    if (!directory.containsKey(_submitted?.scope)) clearSubmission();
  }

  Iterable<ActiveRun> runs(Iterable<SpaceSnapshot> spaces) sync* {
    for (final space in spaces) {
      for (final job in space.running.followedBy(space.waiting)) {
        yield (space, job);
      }
    }
  }

  /// A rebuilt single-workspace wrapper can reuse its original row lists.
  /// Compare the actual sources rather than trusting a combined hash.
  List<ActiveRun> active(
    Iterable<SpaceSnapshot> spaces, {
    required String query,
    required int revision,
  }) {
    final key = (query, revision, selection);
    final inputs = <_JobSource>[
      for (final s in spaces)
        (
          id: s.id,
          label: s.name,
          running: s.running,
          waiting: s.waiting,
          addresses: s.addresses,
          ipFailure: s.problems.contains('IPs'),
        ),
    ];
    if (_key != key ||
        !const ListEquality<_JobSource>().equals(_inputs, inputs)) {
      _rows = List.unmodifiable(
        _filterSort([
          for (final run in runs(spaces))
            if (query.isEmpty ||
                jobMatches(
                  run.$2,
                  query,
                  run.$1.name,
                  run.$1.connection(run.$2),
                ))
              run,
        ]),
      );
      _inputs = inputs;
      _key = key;
    }
    return _rows;
  }

  List<ActiveRun> matches(List<ActiveRun> active) {
    final result = active
        .where(
          (r) =>
              status == null ||
              (r.$2['status']?['state'] == 'RUNNING') == (status == 'Running'),
        )
        .toList();
    if (_submitted != null) {
      final recent = result.indexWhere(
        (r) => r.$1.id == _submitted!.scope && r.$2['id'] == _submitted!.id,
      );
      if (recent > 0) result.insert(0, result.removeAt(recent));
    }
    return result;
  }

  Json? detail(String? scope, Iterable<Json> running, Iterable<Json> queued) {
    final job = _selected;
    if (job == null || job.scope != scope) return null;
    return running
        .followedBy(queued)
        .where((row) => row['id'] == job.id)
        .firstOrNull;
  }

  List<ActiveRun> _filterSort(List<ActiveRun> runs) {
    final s = selection;
    if (s == defaultJobSelection) return runs;
    final since = _now()
        .subtract(Duration(days: s.days))
        .millisecondsSinceEpoch;
    runs.removeWhere(
      (r) =>
          s.owner != null && s.owner != r.$2['owner']?['createdBy'] ||
          s.days > 0 && (r.$2['createdAt'] ?? 0) < since,
    );
    int time(ActiveRun r) => r.$2['createdAt'] ?? 0;
    int end(ActiveRun r) {
      final t = r.$2['status']?['expiresAt'];
      return t is int && t > 0 ? t : 0x7fffffffffffffff;
    }

    if (s.order != 'Default') {
      runs.sort(
        (a, b) => switch (s.order) {
          'Newest' => time(b).compareTo(time(a)),
          'Oldest' => time(a).compareTo(time(b)),
          'Expires first' => end(a).compareTo(end(b)),
          'Name' => jobName(
            a.$2,
          ).toLowerCase().compareTo(jobName(b.$2).toLowerCase()),
          _ => a.$1.name.compareTo(b.$1.name),
        },
      );
    }
    return runs;
  }
}
