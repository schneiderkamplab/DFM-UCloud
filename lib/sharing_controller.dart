import 'agent.dart';

typedef SharingChoice = ({
  Duration? lifetime,
  bool notifications,
  bool details,
  bool launches,
  bool stops,
  bool grants,
  bool runtime,
  Set<String> waived,
  Map<String, String> workspaces,
});

abstract interface class SharingStore {
  Future<SavedSharing?> restore();
  Future<void> remember(SavedSharing grant);
  Future<void> forget();
}

typedef OpenAgent = Future<AgentServer> Function(
  SharingChoice choice,
  SavedSharing? resume,
  void Function() expired,
);

enum SharingFailure { start, resume, remember, forget }

/// Owns one account's local sharing session. The router may serve requests
/// only after the new server has been committed to [server].
class SharingController {
  SharingController({required this.open, required this.changed, this.store});

  final SharingStore? store;
  final OpenAgent open;
  final void Function() changed;
  AgentServer? _server;
  SavedSharing? _saved;
  bool _restoreFailed = false, _busy = false, _disposed = false;
  int _epoch = 0;

  AgentServer? get server => _server;
  SavedSharing? get saved => _saved;
  bool get restoreFailed => _restoreFailed;
  bool get busy => _busy;
  bool get paused => _server == null && (_saved != null || _restoreFailed);

  Future<void> restore() async {
    if (_disposed || _busy || store == null || _server != null) return;
    final ticket = ++_epoch;
    _busy = true;
    try {
      final result = await store!.restore();
      if (ticket == _epoch) {
        _saved = result;
        _restoreFailed = false;
      }
    } catch (_) {
      if (ticket == _epoch) _restoreFailed = true;
    } finally {
      _busy = false;
    }
  }

  /// Never expand a saved selection to newly available workspaces.
  Future<SharingFailure?> resume(Map<String, String> available) async {
    final grant = _saved;
    if (grant == null || _restoreFailed) return null;
    final selected = {
      for (final id in grant.selection.keys)
        if (available.containsKey(id)) id: available[id]!,
    };
    if (selected.isEmpty) return null;
    return _start((
      details: grant.details,
      launches: grant.launches,
      stops: grant.stops,
      runtime: grant.runtime,
      grants: grant.grants,
      waived: grant.waived,
      lifetime: null,
      notifications: false,
      workspaces: selected,
    ), grant);
  }

  Future<SharingFailure?> start(SharingChoice choice) =>
      paused ? Future.value(null) : _start(choice, null);

  Future<SharingFailure?> _start(
    SharingChoice choice,
    SavedSharing? grant,
  ) async {
    if (_disposed || _busy || _server != null) return null;
    if (choice.workspaces.isEmpty) return SharingFailure.start;
    final ticket = ++_epoch;
    _busy = true;
    AgentServer? candidate;
    try {
      candidate = await open(choice, grant, () {
        if (ticket != _epoch) return;
        _epoch++;
        _server = null;
        changed();
      });
      if (ticket != _epoch || !candidate.active) return null;
      if (choice.lifetime == null && grant == null) {
        final first = choice.workspaces.entries.first;
        final record = SavedSharing(
          projectScope(first.key),
          first.value,
          candidate.port,
          candidate.token,
          choice.details,
          choice.launches,
          workspaces: choice.workspaces,
          stops: choice.stops,
          runtime: choice.runtime,
          grants: choice.grants,
          waived: choice.waived,
        );
        try {
          await store?.remember(record);
        } catch (_) {
          return SharingFailure.remember;
        }
        if (ticket != _epoch) return null;
        _saved = record;
      }
      _server = candidate;
      return null;
    } catch (_) {
      return grant == null ? SharingFailure.start : SharingFailure.resume;
    } finally {
      if (!identical(candidate, _server)) candidate?.stop();
      _busy = false;
      if (!_disposed) changed();
    }
  }

  void revoke() {
    _epoch++;
    _server?.stop();
    _server = null;
  }

  Future<SharingFailure?> stop() async {
    if (_busy || _disposed) return null;
    _busy = true;
    revoke();
    final remove = _saved != null || _restoreFailed;
    _saved = null;
    _restoreFailed = false;
    try {
      if (remove) await store?.forget();
      return null;
    } catch (_) {
      _restoreFailed = true;
      return SharingFailure.forget;
    } finally {
      _busy = false;
      if (!_disposed) changed();
    }
  }

  void dispose() {
    _disposed = true;
    revoke();
  }
}
