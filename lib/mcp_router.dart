part of 'main.dart';

AgentProjects buildMcpRouter(
  BuildContext context,
  Cloud api,
  Map<String, String> selected, {
  DeviceAlerts? device,
  ValueChanged<Json>? onGrantPreview,
  AgentProjects? linked,
  bool inherited = false,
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
    checkMount: !assistant || inherited || !details || !launches
        ? null
        : (id, args) async {
            final source = projectScope(args['sourceProjectId']) ?? '';
            final path = args['path'] as String;
            final mount = <String, dynamic>{
              'path': path,
              'readOnly': args['readOnly'],
            };
            JobOptions.checkPath(mount, 'folder');
            final storage = StorageSources(
              api,
              projectScope(id),
              selected[id]!,
              false,
            );
            storage.choose(source, path);
            try {
              if (source == (projectScope(id) ?? '')) {
                await storage.read(source);
              }
              await storage.validate([mount], args['provider']);
              return {
                'verified': true,
                'sourceProjectId': args['sourceProjectId'],
                'readOnly': args['readOnly'],
                'provider': args['provider'],
                'manualMountRequired': true,
              };
            } on Problem {
              return {
                'verified': false,
                'reason': 'Check path, provider and access from the compute workspace.',
              };
            }
          },
    inspectData: !assistant || inherited || !details
        ? null
        : (id, args) async {
            if (args['section'] != 'notices') return data.inspect(id, args);
            if (api.demo) return {'unavailable': true};
            final client = RequestClient();
            try {
              final events = await loadServiceEvents(client);
              return {
                'source': statusUrl,
                'events': [
                  for (final e in events)
                    {
                      'title': e.title,
                      'period': e.period,
                      'ongoing': e.ongoing,
                      'summary': e.summary,
                    },
                ],
              };
            } finally {
              client.close();
            }
          },
    rules: !assistant || device == null
        ? null
        : (id, args, active) async {
            bool current() =>
                active() &&
                device.mounted &&
                device.ready &&
                context.mounted &&
                !api.closed &&
                live() &&
                selected.containsKey(id);
            if (!current()) throw const FormatException();
            if (args.isEmpty) {
              return {
                'systemAlerts': device.enabled,
                'rules': [
                  for (final r in device.rules.all)
                    if (r.project == id) r.json,
                ],
              };
            }
            final result = await device.rules.change(id, args, (
              old,
              next,
            ) async {
              if (!current() || ModalRoute.of(context)?.isCurrent != true) {
                return false;
              }
              return device.review(context, selected, old, next);
            }, current);
            if (result['state'] != 'cancelled') device.reschedule();
            return {...result, 'systemAlerts': device.enabled};
          },
    renewalBrief: assistant && grants
        ? (id) => _renewalBrief(api, id, live)
        : null,
    grantBrief: assistant && grants
        ? (id) => _grantBrief(context, api, id, selected[id]!, live)
        : null,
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
                  onPreview: onGrantPreview,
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
                    rerun: request.rerun,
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
