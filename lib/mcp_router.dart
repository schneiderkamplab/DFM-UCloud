part of 'main.dart';

AgentProjects buildMcpRouter(
  BuildContext context,
  Cloud api,
  Map<String, String> selected, {
  AgentProjects? linked,
  required bool details,
  required bool launches,
  required bool stops,
  required bool grants,
  bool runtime = false,
  bool assistant = false,
  required Set<String> waived,
  required bool Function() live,
  required void Function(String?, JobRequest, String) onSubmitted,
}) {
  final data = ProjectData(api, selected, details);
  return AgentProjects(
    selected,
    linked: linked,
    read: data.read,
    grantBrief: assistant && grants ? (id) => _grantBrief(api, id) : null,
    draftGrant: assistant && grants
        ? (id, args) async {
            final scope = projectScope(id);
            bool active() =>
                context.mounted &&
                !api.closed &&
                live() &&
                selected.containsKey(id);
            await _checkGrantRole(api, scope);
            if (!context.mounted ||
                !active() ||
                ModalRoute.of(context)?.isCurrent != true) {
              throw const FormatException();
            }
            final proposal = JobRequest(AgentProjects.draft, args);
            final result = await Navigator.push<String>(
              context,
              MaterialPageRoute(
                builder: (_) => GrantApplication(
                  api,
                  scope,
                  selected[id]!,
                  active,
                  proposal: proposal,
                ),
              ),
            );
            if (proposal.state == 'saved locally') {
              return {'state': proposal.state};
            }
            if (result == null) {
              return {
                'state': proposal.state == 'outcome_unknown'
                    ? 'outcome_unknown'
                    : 'discarded',
              };
            }
            if (context.mounted) onSubmitted(scope, proposal, result);
            return {'state': 'submitted', 'applicationId': result};
          }
        : null,
    grantForms: (id) async => [
      for (final g in await _grantOptions(api, projectScope(id), agent: true))
        g.schema,
    ],
    availability: data.availability,
    machines: data.machines,
    create: (id) {
      final scope = projectScope(id);
      bool active() =>
          context.mounted && !api.closed && live() && selected.containsKey(id);
      Future<String?>? open(JobRequest request) {
        if (!active() || ModalRoute.of(context)?.isCurrent != true) {
          return null;
        }
        final stopping = request.tool == AgentJobs.stop;
        final applying = request.tool == AgentJobs.apply;
        final review = AgentJobs.isRuntime(request.tool)
            ? reviewRuntime(
                context,
                api,
                scope,
                selected[id]!,
                request.arguments['jobId'],
                authorized: active,
                request: request,
              )
            : applying
            ? Navigator.push<String>(
                context,
                MaterialPageRoute(
                  builder: (_) => GrantApplication(
                    api,
                    scope,
                    '${selected[id]} · $id',
                    active,
                    proposal: request,
                  ),
                ),
              )
            : stopping
            ? reviewStop(
                context,
                api,
                scope,
                '${selected[id]} · $id',
                request.arguments['jobId'],
                authorized: active,
                request: request,
              )
            : Navigator.push<String>(
                context,
                MaterialPageRoute(
                  builder: (_) => Launch(
                    api,
                    scope,
                    '${selected[id]} · $id',
                    sourceId: request.arguments['jobId'],
                    proposal: request,
                    authorized: active,
                  ),
                ),
              );
        return review.then((jobId) {
          if (context.mounted && jobId != null) {
            onSubmitted(scope, request, jobId);
          }
          return jobId;
        });
      }

      return AgentJobs(
        details: details,
        open: launches ? open : null,
        stopReview: stops ? open : null,
        grantReview: grants && !assistant ? open : null,
        runtimeReview: runtime ? open : null,
        waived: Set.unmodifiable(waived),
        catalogVisible: true,
      );
    },
  );
}
