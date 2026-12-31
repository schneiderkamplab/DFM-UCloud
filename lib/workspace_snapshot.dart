import 'package:collection/collection.dart';

import 'live_changes.dart';
import 'cloud.dart';
import 'connections.dart';
import 'allocation.dart';

/// One per signed-in session. Changing account invalidates outstanding results.
class DashboardSnapshot {
  final spaces = <String?, SpaceSnapshot>{};
  int _generation = 0;
  Object? _owner;
  String? _user;
  int begin(Cloud owner) {
    if (!identical(owner, _owner) || owner.user != _user) {
      _user = owner.user;
      spaces.clear();
      _lastScan = null;
      _pending = false;
      _owner = owner;
    }
    return ++_generation;
  }

  String? _lastScanUser;
  DateTime? _lastScan;
  bool _pending = false;

  bool mayAffect(LiveChanges changes, String? scope) {
    if (changes.allJobs) return true;
    final remaining = {...changes.jobIds};
    for (final space in spaces.values) {
      if (space.id == scope) continue;
      for (final row in space.running.followedBy(space.waiting)) {
        remaining.remove(row['id']);
      }
    }
    return remaining.isNotEmpty;
  }

  void allowDiscovery() => _lastScan = null;
  bool takeDeferred() {
    if (!_pending) return false;
    _pending = false;
    return true;
  }

  void invalidate() {
    _generation++;
  }

  Future<({List<Json>? directory, Object? error})> directory(Cloud api) async {
    try {
      return (directory: await api.workspaceProjects(), error: null);
    } catch (e) {
      return (directory: null, error: e);
    }
  }

  Future<void> refresh(
    Cloud api,
    Map<String?, String> directory,
    int ticket,
    void Function(bool) updated, {
    required bool wallets,
  }) async {
    bool valid() =>
        ticket == _generation &&
        identical(api, _owner) &&
        api.user == _user &&
        !api.closed;
    if (!valid()) return;
    spaces.removeWhere((k, _) => !directory.containsKey(k));
    final tasks = directory.entries.toList()
      ..sort(
        (a, b) =>
            (spaces[b.key]?.total ?? 0).compareTo(spaces[a.key]?.total ?? 0),
      );
    final pending = <String?, Future<SpaceSnapshot>>{};
    int next = 0;
    // Drain job requests first so even three delayed wallets cannot stall Jobs.
    Future<void> worker() async {
      while (valid() && next < tasks.length * 2) {
        final i = next++;
        final e = tasks[i % tasks.length];
        final resources = i >= tasks.length;
        if (resources) await pending[e.key];
        if (!valid()) return;
        final request = SpaceSnapshot.fetch(
          api,
          e.key,
          e.value,
          valid,
          activityFor: resources ? spaces[e.key] : null,
          wallets: wallets,
        );
        if (!resources) pending[e.key] = request;
        final result = await request;
        if (!valid()) return;
        spaces[e.key] = result;
        updated(resources);
      }
    }

    await Future.wait(List.generate(3, (_) => worker()));
  }
}

class SpaceSnapshot {
  final String? id;
  final String name;
  final List<Json> running, waiting, balances, addresses;
  final List<String> problems;
  SpaceSnapshot(
    this.id,
    this.name,
    this.running,
    this.waiting,
    this.balances,
    this.addresses,
    this.problems,
  );
  int get total => running.length + waiting.length;
  Iterable<Json> get low => balances.where((a) => Allocation.from(a).nearLimit);
  JobConnections connection(Json j) => JobConnections(
    j,
    addresses,
    unavailable: problems.contains('IPs') ? 'Lookup failed' : null,
  );

  static Future<SpaceSnapshot> fetch(
    Cloud api,
    String? id,
    String name,
    bool Function() valid, {
    SpaceSnapshot? activityFor,
    bool wallets = true,
    bool addresses = true,
  }) async {
    final problems = <String>[];
    Future<List<Json>> read(String label, String path, [String? state]) async {
      if (!valid()) return [];
      try {
        final data = await api.list(
          path,
          project: id,
          query: state == null
              ? {}
              : {
                  'filterState': state,
                  'includeProduct': 'true',
                  'includeApplication': 'true',
                  if (state == 'RUNNING') 'includeUpdates': 'true',
                },
        );
        return data.where((r) {
          final owner = r['owner'];
          if (owner is Map &&
              owner.containsKey('project') &&
              owner['project'] != id) {
            return false;
          }
          return state == null || r['status']?['state'] == state;
        }).toList();
      } catch (_) {
        problems.add(label);
        return [];
      }
    }

    if (activityFor == null) {
      final activity = await Future.wait([
        read('Running', 'jobs/browse', 'RUNNING'),
        read('Queue', 'jobs/browse', 'IN_QUEUE'),
      ]);
      return SpaceSnapshot(
        id,
        name,
        activity.first,
        activity.last,
        [],
        [],
        problems,
      );
    }
    problems.addAll(
      activityFor.problems.where((p) => !wallets || p != 'Allocations'),
    );
    final resources = await Future.wait([
      if (wallets) read('Allocations', 'accounting/v2/browseWallets'),
      if (addresses && activityFor.running.isNotEmpty)
        read('IPs', 'networkips/browse'),
    ]);
    return SpaceSnapshot(
      id,
      name,
      activityFor.running,
      activityFor.waiting,
      wallets ? resources.first : [],
      addresses && activityFor.running.isNotEmpty ? resources.last : [],
      problems,
    );
  }
}

extension LiveSnapshot on DashboardSnapshot {
  /// Only refresh known workspaces. Unknown job IDs (such as new jobs) require
  /// checking activity across the directory, never trusting a scope from a packet.
  Future<void> patch(
    Cloud api,
    LiveChanges changes, {
    required bool wallets,
    required void Function() updated,
  }) async {
    final ticket = begin(api);
    bool valid() => ticket == _generation && api.user == _user && !api.closed;
    final missing = {...changes.jobIds};
    final affected = <String?>{};
    for (final s in spaces.values) {
      for (final job in s.running.followedBy(s.waiting)) {
        if (missing.remove(job['id'])) affected.add(s.id);
      }
    }
    final now = DateTime.now();
    final recent =
        _lastScanUser == api.user &&
        _lastScan != null &&
        now.difference(_lastScan!) < const Duration(seconds: 10);
    final all = (changes.allJobs || missing.isNotEmpty) && !recent;
    if (all) {
      _lastScanUser = api.user;
      _lastScan = now;
    } else if (changes.allJobs || missing.isNotEmpty) {
      _pending = true;
    }
    final balances = wallets && changes.wallets;
    final tasks = spaces.values
        .where((s) => balances || all || affected.contains(s.id))
        .toList()
        .iterator;
    Future<void> worker() async {
      while (valid() && tasks.moveNext()) {
        final s = tasks.current;
        final jobs = all || affected.contains(s.id);
        final data = jobs
            ? await SpaceSnapshot.fetch(api, s.id, s.name, valid)
            : s;
        if (!valid()) return;
        final refreshAddresses =
            jobs &&
            (s.problems.contains('IPs') ||
                !const SetEquality<String>().equals(
                  {for (final row in s.running) row['id'] as String},
                  {for (final row in data.running) row['id'] as String},
                ));
        final result = await SpaceSnapshot.fetch(
          api,
          s.id,
          s.name,
          valid,
          activityFor: data,
          wallets: balances,
          addresses: refreshAddresses,
        );
        if (!valid()) return;
        spaces[s.id] = SpaceSnapshot(
          s.id,
          s.name,
          result.running,
          result.waiting,
          balances ? result.balances : s.balances,
          refreshAddresses ? result.addresses : s.addresses,
          [
            ...result.problems,
            if (jobs && !balances && s.problems.contains('Allocations'))
              'Allocations',
          ],
        );
        updated();
      }
    }

    await Future.wait(List.generate(3, (_) => worker()));
  }
}
