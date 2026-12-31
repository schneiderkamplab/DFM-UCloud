part of 'main.dart';

class _DeviceSharingStore implements SharingStore {
  const _DeviceSharingStore(this.account);
  final String account;
  Future<String?> _call(String method, [SavedSharing? grant]) =>
      loginChannel.invokeMethod<String>('${method}Sharing', {
        'account': account,
        if (grant != null) 'value': grant.encode(),
      });

  @override
  Future<SavedSharing?> restore() async {
    final raw = await _call('restore');
    return raw == null ? null : SavedSharing.decode(raw);
  }

  @override
  Future<void> remember(SavedSharing grant) async {
    await _call('remember', grant);
  }

  @override
  Future<void> forget() async {
    await _call('forget');
  }
}

extension _HomeSharing on _HomeState {
  Future<void> initializeSharing() async {
    if (sharing.store != null) await sharing.restore();
    if (mounted) await load();
  }

  Future<void> resumeSharing() async {
    if (dashboardReady) reportSharing(await sharing.resume(accountSpaces));
  }

  void reportSharing(SharingFailure? failure) {
    if (!mounted || failure == null) return;
    notice(context, switch (failure) {
      SharingFailure.start => 'Could not start local MCP.',
      SharingFailure.resume => 'MCP paused. Could not reopen its saved port.',
      SharingFailure.remember =>
        'Keychain could not save MCP access. Sharing is off.',
      SharingFailure.forget =>
        'Access stopped. Could not delete the saved key. Retry Stop access.',
    });
  }

  void submitted(String? scope, JobRequest request, String id) {
    if (!mounted) return;
    board.checked = null;
    notice(
      context,
      '${AgentJobs.actions[request.tool] ?? 'Resource application'} · Submitted #$id',
    );
    if (project == scope || tab == 3) load();
  }

  Future<AgentServer> openAgent(
    SharingChoice choice,
    SavedSharing? resume,
    VoidCallback expired,
  ) async {
    AgentServer? owner;
    final router = buildMcpRouter(
      context,
      api,
      choice.workspaces,
      details: choice.details,
      launches: choice.launches,
      stops: choice.stops,
      runtime: choice.runtime,
      grants: choice.grants,
      waived: choice.waived,
      live: () =>
          mounted &&
          owner != null &&
          agent == owner &&
          owner.active &&
          !loading &&
          !busy,
      onSubmitted: submitted,
    );
    final server = await AgentServer.start(
      () => null,
      expired,
      lifetime: choice.lifetime,
      resume: resume,
      projects: router,
    );
    owner = server;
    return server;
  }
}
