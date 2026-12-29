part of 'main.dart';

extension _NotificationTargets on _HomeState {
  Future<void> openNotification(Json item) async {
    final type = item['type'], meta = item['meta'];
    final source = api, scope = project, user = api.user;
    bool active() =>
        mounted &&
        source == api &&
        !source.closed &&
        user == source.user &&
        scope == project;
    if (!active() || busy || starting) return;
    if (type == 'PROJECT_INVITE' && api.personalAvailable) {
      accountPage('Project invitations');
      return;
    }
    if (type == 'SHARE_REQUEST' && api.personalAvailable) {
      if (scope != null &&
          !await confirm(
            context,
            'Open personal shares?',
            'Switch to My workspace to review this invitation.',
          )) {
        return;
      }
      if (active()) {
        goSpace(null, 'My workspace', 5);
        selectSection(2);
      }
      return;
    }
    if (meta is! Json) return;
    try {
      if (type is String && type.contains('GRANT')) {
        final id = meta['appId']?.toString();
        if (id == null || !RegExp(r'^\d+$').hasMatch(id)) {
          throw const FormatException();
        }
        final explicit = meta.containsKey('projectId');
        String? target = explicit ? meta['projectId'] as String? : scope;
        Future<Json> read(String? workspace) async {
          final name = accountSpaces[workspace ?? personalId];
          if (name == null || !active()) throw const FormatException();
          if (workspace != scope) {
            if (!await confirm(
                  context,
                  'Open in $name?',
                  'Review application #$id in $name. Closing it returns you to $title.',
                ) ||
                !active() ||
                name != accountSpaces[workspace ?? personalId]) {
              return {};
            }
          }
          final application = await source.request(
            'grants/v2/retrieve',
            project: workspace,
            query: {'id': id},
          );
          if (!active() ||
              application['id'] != id ||
              accountSpaces[workspace ?? personalId] != name) {
            throw const FormatException();
          }
          return application;
        }

        var application = await read(target);
        if (!mounted || !active() || application.isEmpty) return;
        if (!explicit && !_outgoingGrant(application, target, user)) {
          final recipient =
              application['currentRevision']?['document']?['recipient'];
          target = switch (recipient?['type']) {
            'newProject' => application['projectId'] as String?,
            'existingProject' => recipient['id'] as String,
            'personalWorkspace' => null,
            _ => throw const FormatException(),
          };
          if (target == scope || !_outgoingGrant(application, target, user)) {
            throw const FormatException();
          }
          application = await read(target);
          if (!mounted || !active() || application.isEmpty) return;
        }
        if (!_outgoingGrant(application, target, user)) {
          throw const FormatException();
        }
        if (type != 'GRANT' || target != scope) {
          await _details(
            context,
            '${accountSpaces[target ?? personalId]} · Application #$id',
            _grantSummary(application),
          );
        } else {
          await Navigator.push<void>(
            context,
            MaterialPageRoute(
              builder: (_) => Scaffold(
                appBar: AppBar(title: Text('$title · Application #$id')),
                body: SafeArea(child: grantList(only: id)),
              ),
            ),
          );
        }
        return;
      }
      if (meta.containsKey('projectId') && meta['projectId'] != scope) {
        throw const FormatException();
      }
      if (type == 'NETWORK_RECLAIM_PENDING') {
        navigate(4);
        selectSection(2);
        return;
      }
      final ids = (meta['jobIds'] as List)
          .map((e) => e.toString())
          .where((v) => RegExp(r'^\d+$').hasMatch(v))
          .toSet();
      if (ids.isEmpty) throw const FormatException();
      final id = ids.length == 1
          ? ids.first
          : await showDialog<String>(
              context: context,
              builder: (c) => SimpleDialog(
                title: Text('Choose job · $title'),
                children: [
                  for (final v in ids)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(c, v),
                      child: Text('#$v'),
                    ),
                ],
              ),
            );
      if (id == null || !active()) return;
      final job = await source.request(
        'jobs/retrieve',
        project: scope,
        query: {
          'id': id,
          'includeApplication': 'true',
          'includeProduct': 'true',
          'includeUpdates': 'true',
        },
      );
      if (!mounted || !active()) return;
      final owner = job['owner'];
      if (job['id'] != id ||
          owner is! Json ||
          !owner.containsKey('project') ||
          owner['project'] != scope ||
          scope == null && owner['createdBy'] != user) {
        throw const FormatException();
      }
      final workspace = title;
      await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => JobView(
            source,
            scope,
            job,
            JobConnections(job, ips),
            workspace,
            onSubmitted: (newId) {
              if (active()) showSubmission(scope, workspace, newId);
            },
          ),
        ),
      );
    } catch (_) {
      if (mounted && active()) {
        notice(
          context,
          'Cannot verify this item in $title. Check the workspace and your access.',
        );
      }
    }
  }
}

class _InboxLinks extends StatefulWidget {
  final _HomeState home;
  const _InboxLinks(this.home, {super.key});
  @override
  State<_InboxLinks> createState() => _InboxLinksState();
}

class _InboxLinksState extends State<_InboxLinks> {
  late final home = widget.home;
  late final scope = home.project;
  late final source = home.api;
  late Future<Map<String, int?>> counts = load();
  Future<Map<String, int?>> load() async {
    final totals = <String, int?>{};
    Future<void> read(
      String name,
      Future<List<Json>> Function() request,
    ) async {
      try {
        totals[name] = (await request()).length;
      } catch (_) {
        totals[name] = null;
      }
    }

    await Future.wait([
      if (source.personalAvailable) ...[
        read('Project invitations', home.incomingInvitations),
        read('Available gifts', home.availableGifts),
      ],
      read('Applications', () => home.workspaceApplications(scope)),
      read(
        'Providers',
        () async =>
            (await source.list('providers/integration/browse', project: scope))
                .where(
                  (p) =>
                      p['connected'] == false &&
                      p['unmanagedConnection'] != true,
                )
                .toList(),
      ),
    ]);
    return totals;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, int?>>(
    future: counts,
    builder: (c, s) {
      if (scope != home.project || source != home.api || source.closed) {
        return const SizedBox.shrink();
      }
      return Wrap(
        spacing: 8,
        children: [
          for (final e in {
            'Project invitations': Icons.mail_outline,
            'Available gifts': Icons.card_giftcard,
            'Providers': Icons.cloud_outlined,
            'Background tasks': Icons.pending_actions,
            'Applications': Icons.article_outlined,
          }.entries)
            if (home.accountPages.contains(e.key) || e.key == 'Applications')
              OutlinedButton.icon(
                onPressed: () {
                  if (e.key == 'Applications') {
                    home.navigate(4);
                    home.selectSection(5);
                  } else {
                    home.accountPage(e.key);
                  }
                },
                icon: Icon(e.value),
                label: Text(
                  _describe([
                    e.key == 'Providers' ? 'Providers to connect' : e.key,
                    if (e.key == 'Applications') home.title,
                    if (s.data?.containsKey(e.key) == true)
                      s.data?[e.key]?.toString() ?? 'Count unavailable',
                  ]),
                ),
              ),
          IconButton(
            tooltip: 'Refresh counts',
            onPressed: s.connectionState == ConnectionState.done
                ? () => setState(() {
                    counts = load();
                  })
                : null,
            icon: const Icon(Icons.refresh),
          ),
        ],
      );
    },
  );
}
