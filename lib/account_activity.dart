part of 'main.dart';

extension _AccountActivity on _HomeState {
  List<String> get accountPages => [
    'Providers',
    if (api is! PlatformCloud) ...[
      'Job reports',
      'UCloud notifications',
      if (!api.demo) 'Sign-in security',
    ],
    'Background tasks',
    'News',
    if (api.personalAvailable) ...['Project invitations', 'Available gifts'],
    if (api is! PlatformCloud && !api.demo) ...[
      'Avatar',
      'Contact information',
      'Research profile',
    ],
    if (api is! PlatformCloud) 'Sign-in sessions',
  ];
  Future<void> securitySettings() async {
    final account = api;
    if (!await confirm(
          context,
          'Open account security?',
          'Use UCloud settings for local password and two-factor options. For institutional sign-in, manage security with your identity provider. Check the browser account before making changes.',
        ) ||
        !mounted ||
        api != account ||
        account.closed) {
      return;
    }
    try {
      await openWeb('${account.origin}/app/users/settings');
      if (!mounted || account != api || account.closed) return;
      if (!await confirm(
            context,
            'Check account status?',
            'Finish security setup in UCloud, then check ${account.user}.',
          ) ||
          !mounted ||
          account != api ||
          account.closed) {
        return;
      }
      await account.checkAccount();
      if (mounted && account == api) {
        notice(
          context,
          account.needsSecurity
              ? 'Two-factor setup is still required.'
              : 'Account refreshed. No required security setup was reported.',
        );
      }
    } catch (e) {
      if (mounted) notice(context, message(e));
    }
  }

  Future<List<Json>> incomingInvitations() async => (await api.list(
    'projects/v2/browseInvites',
    query: const {'filterType': 'INGOING'},
  )).where((v) => v['recipient'] == api.user).toList();
  Future<List<Json>> availableGifts() async =>
      rows((await api.request('gifts/available'))['gifts']);
  void accountPage(String name) {
    final scope = project, account = api, user = api.user;
    if (name == 'Sign-in security') {
      if (api.demo || api is PlatformCloud) return;
      unawaited(securitySettings());
      return;
    }
    final page = switch (name) {
      'Job reports' ||
      'UCloud notifications' => _JobPreferences(api, name == 'Job reports'),
      'Avatar' => AccountAvatar(api),
      'Contact information' => profilePage(false),
      'Research profile' => profilePage(true),
      'News' => _Directory(
        name,
        () async {
          final posts = <Json>[];
          final now = DateTime.now().millisecondsSinceEpoch;
          for (int page = 0; page < 50; page++) {
            final result = await api.request(
              'news/list',
              project: scope,
              query: {
                'page': '$page',
                'itemsPerPage': '50',
                'withHidden': 'false',
              },
            );
            final items = rows(result['items']);
            posts.addAll(
              items.where(
                (p) =>
                    p['hidden'] != true &&
                    (p['showFrom'] ?? 0) <= now &&
                    (p['hideFrom'] == null || p['hideFrom'] > now),
              ),
            );
            if (items.isEmpty || (page + 1) * 50 >= (result['total'] ?? 0)) {
              break;
            }
          }
          return posts;
        },
        (p) => _describe([p['title'], p['category'], p['body'], p['postedBy']]),
        (p, _) => _entry(
          Icons.newspaper,
          p['title'],
          _describe([p['category'], _dateLabel(p['showFrom']), p['subtitle']]),
          open: () => _details(context, p['title'], {
            'Posted by': p['postedBy'],
            'Published': _dateLabel(p['showFrom']),
            'Details': p['body'],
          }),
        ),
      ),
      'Available gifts' => _Directory(
        name,
        availableGifts,
        (g) => _describe([g['title'], g['description']]),
        (g, reload) {
          final description = [
            g['description'],
            for (final r in rows(g['resources']))
              _describe([
                r['productProvider'],
                r['productCategory'],
                if (r['balanceRequested'] != null)
                  '${r["balanceRequested"]} raw units',
              ]),
          ].join('\n');
          return _entry(
            Icons.redeem,
            g['title'],
            description,
            trailing: OutlinedButton(
              onPressed: () async {
                if (scope != project || !api.personalAvailable) return;
                if (await reviewed(
                  'Claim gift',
                  '${g["title"]}\n$description',
                  () async {
                    await api.request('gifts/claim', body: {'giftId': g['id']});
                  },
                  scopeLabel: api.user,
                )) {
                  reload();
                  if (mounted) load();
                }
              },
              child: const Text('Claim'),
            ),
          );
        },
      ),
      'Providers' => ProviderConnections(
        api,
        scope,
        title,
        () => mounted && scope == project,
      ),
      'Project invitations' => _Directory(
        name,
        incomingInvitations,
        (v) => _describe([v['projectTitle'], v['invitedBy']]),
        (v, reload) {
          final label = v['projectTitle'] ?? v['invitedTo'];
          return _entry(
            Icons.mail_outline,
            label,
            _describe([v['invitedBy'], _dateLabel(v['createdAt'])]),
            trailing: _actions(['Accept', 'Decline'], (choice) async {
              final accept = choice == 'Accept';
              if (!api.personalAvailable || scope != project) return;
              if (await reviewed(
                '$choice invitation',
                _describe([label, v['invitedBy']]),
                () async {
                  await api.bulk(
                    accept
                        ? 'projects/v2/acceptInvite'
                        : 'projects/v2/deleteInvite',
                    null,
                    {
                      'project': v['invitedTo'],
                      if (!accept) 'username': api.user,
                    },
                  );
                },
                scopeLabel: api.user,
              )) {
                reload();
                if (mounted && accept) load();
              }
            }),
          );
        },
        actions: (reload) => _action(
          'Open invitation link',
          Icons.link,
          () => acceptLink(reload),
        ),
      ),
      'Sign-in sessions' => _Directory(
        name,
        api.userSessions,
        (v) => _describe([v['userAgent'], v['ipAddress']]),
        (v, _) => _entry(
          Icons.devices,
          v['userAgent'] ?? 'Session',
          _describe([v['ipAddress'], _dateLabel(v['createdAt'])]),
        ),
        actions: (_) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SettingNotice(
              'UCloud reports when each session started. This list does not identify the current device.',
            ),
            if (!api.demo)
              OutlinedButton.icon(
                icon: const Icon(Icons.logout),
                label: const Text('Revoke all sessions'),
                onPressed: () async {
                  final account = api;
                  if (!await reviewed(
                    'Revoke all sessions',
                    'This signs you out here and invalidates browser sessions on all devices. Workspace API tokens are managed separately.',
                    account.revokeBrowserSessions,
                    scopeLabel: '${account.user} · All workspaces',
                    showSuccess: false,
                  )) {
                    return;
                  }
                  if (!mounted || api != account || account.closed) return;
                  Navigator.of(context).popUntil((route) => route.isFirst);
                  widget.logout();
                },
              ),
          ],
        ),
      ),
      _ => _TaskList(api, scope, (task, action, accepted) async {
        final id = task['taskId'];
        if (account != api ||
            user != account.user ||
            project != scope ||
            task['createdBy'] != api.user ||
            id is! int) {
          return false;
        }
        if (action == 'View job' || action == 'Open application') {
          final destination = taskDestination(task);
          if (destination == null || !accepted()) return false;
          await findRemote(destination.$1, destination.$2, link: true);
          return false;
        }
        final target = {
          'Cancel': 'CANCELLED',
          'Pause': 'SUSPENDED',
          'Resume': 'RUNNING',
        }[action];
        if (target == null) return false;
        return reviewed(
          '$action task',
          _describe([task['status']?['title'], task['provider'], '#$id']),
          () async {
            if (api != account ||
                user != account.user ||
                project != scope ||
                !accepted()) {
              throw Problem('The task or its controls changed.');
            }
            await api.request(
              'tasks/pauseOrCancel',
              project: scope,
              body: {'id': id, 'requestedState': target},
            );
          },
        );
      }),
    };
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(name)),
          body: SafeArea(child: page),
        ),
      ),
    );
  }
}

// Serialize both alert and activity feeds. Never persist output or action permissions.
final _taskWrites = Expando<Future<void>>();
Json? taskReference(Json task, String user) {
  final id = task['taskId'], time = task['modifiedAt'], status = task['status'];
  if (id is! int ||
      time is! int ||
      task['createdBy'] != user ||
      status is! Json) {
    return null;
  }
  final state = status['state'];
  if (!const {
    'IN_QUEUE',
    'RUNNING',
    'SUSPENDED',
    'CANCELLED',
    'SUCCESS',
    'FAILURE',
  }.contains(state)) {
    return null;
  }
  return {
    'taskId': id,
    'modifiedAt': time,
    'status': {'state': state},
  };
}

Future<List<Json>> recentTasks(Cloud api, String? project) async {
  await _taskWrites[api];
  try {
    return rows(
      (await _EditorDraft(
        api,
        project,
        'task-history',
      ).read())?['data']?['tasks'],
    );
  } catch (_) {
    return [];
  }
}

Future<void> recordTask(Cloud api, Json task) {
  final ref = taskReference(task, api.user), meta = task['meta'];
  if (ref == null || meta != null && meta is! Json) return Future.value();
  final scope = meta?['workspaceProject'];
  if (scope != null && scope is! String) return Future.value();
  final store = _EditorDraft(api, scope, 'task-history');
  return _taskWrites[api] = (_taskWrites[api] ?? Future<void>.value()).then((
    _,
  ) async {
    try {
      final latest = rows((await store.read())?['data']?['tasks']).toList();
      final previous = latest
          .where((e) => e['taskId'] == ref['taskId'])
          .firstOrNull;
      if (previous != null && previous['modifiedAt'] >= ref['modifiedAt']) {
        return;
      }
      latest.remove(previous);
      latest.add(ref);
      latest.sort(
        (a, b) => (b['modifiedAt'] as int).compareTo(a['modifiedAt']),
      );
      if (!api.closed) await store.write({'tasks': latest.take(24).toList()});
    } catch (_) {
      /* Local history is optional. */
    }
  });
}

WorkspaceLink? taskDestination(Json task) {
  final meta = task['meta'];
  if (meta is! Json) return null;
  final app = meta['application'];
  if (task['status']?['state'] == 'SUCCESS' &&
      app is Json &&
      app['name'] is String &&
      app['version'] is String &&
      [
        app['name'],
        app['version'],
      ].every((v) => RegExp(r'^[\w.+-]+$').hasMatch(v))) {
    return (Destination.app, '${app['name']}:${app['version']}');
  }
  final job = meta['jobId'];
  return job is String && RegExp(r'^\d+$').hasMatch(job)
      ? (Destination.job, job)
      : null;
}

class _TaskList extends StatefulWidget {
  final Cloud api;
  final Future<bool> Function(Json, String, bool Function()) change;
  final String? scope;
  const _TaskList(this.api, this.scope, this.change);
  @override
  State<_TaskList> createState() => _TaskListState();
}

class _TaskListState extends State<_TaskList> {
  final tasks = <int, Json>{};
  final pending = <int, String>{};
  late final identity = widget.api.user;
  Future<void> changeTask(Json task, String action) async {
    final id = task['taskId'] as int;
    bool valid() {
      final latest = tasks[id];
      return mounted &&
          !failed &&
          task['epoch'] == epoch &&
          latest?['epoch'] == epoch &&
          !widget.api.closed &&
          identity == widget.api.user &&
          latest?['status']?['state'] == task['status']['state'] &&
          latest?['status']?['title'] == task['status']['title'] &&
          latest?['provider'] == task['provider'] &&
          const DeepCollectionEquality().equals(
            latest?['specification'],
            task['specification'],
          ) &&
          const DeepCollectionEquality().equals(latest?['meta'], task['meta']);
    }

    if (!valid() || pending.containsKey(id)) return;
    await widget.change(task, action, () {
      if (!valid() || pending.containsKey(id)) return false;
      if (const ['Cancel', 'Pause', 'Resume'].contains(action)) {
        setState(() => pending[id] = task['status']['state']);
      }
      return true;
    });
  }

  JobFeed? feed;
  bool failed = false, finished = false;
  int epoch = 0;
  @override
  void initState() {
    super.initState();
    recentTasks(widget.api, widget.scope).then((entries) {
      if (mounted) {
        setState(() {
          for (final t in entries) {
            tasks.putIfAbsent(t['taskId'], () => t);
          }
        });
      }
    });
    listen();
  }

  @override
  void dispose() {
    epoch++;
    feed?.close();
    super.dispose();
  }

  Future<void> listen() async {
    final run = ++epoch;
    feed?.close();
    try {
      final next = await widget.api.notifications();
      if (!mounted || run != epoch) {
        next.close();
        return;
      }
      feed = next;
      await for (final raw in next.messages) {
        if (!mounted ||
            run != epoch ||
            widget.api.closed ||
            identity != widget.api.user) {
          return;
        }
        for (final e in rows(decodePacket(raw)?['messages'])) {
          if (e['type'] != 'TASK') continue;
          final t = e['task'];
          if (t is! Json ||
              t['taskId'] is! int ||
              t['status'] is! Json ||
              t['createdBy'] != widget.api.user) {
            continue;
          }
          final scope = t['meta']?['workspaceProject'];
          if (scope != widget.scope ||
              taskReference(t, widget.api.user) == null) {
            continue;
          }
          if ((tasks[t['taskId']]?['modifiedAt'] ?? -1) > t['modifiedAt']) {
            continue;
          }
          recordTask(widget.api, t);
          setState(() {
            if (pending[t['taskId']] != t['status']['state']) {
              pending.remove(t['taskId']);
            }
            tasks[t['taskId']] = {...t, 'epoch': run};
          });
        }
      }
    } catch (_) {
      /* Keep last known state until retry. */
    }
    if (mounted && epoch == run) setState(() => failed = true);
  }

  @override
  Widget build(BuildContext context) {
    final items =
        tasks.values
            .where(
              (t) =>
                  [
                    'CANCELLED',
                    'SUCCESS',
                    'FAILURE',
                  ].contains(t['status']['state']) ==
                  finished,
            )
            .toList()
          ..sort(
            (a, b) => (b['modifiedAt'] ?? 0).compareTo(a['modifiedAt'] ?? 0),
          );
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Subtabs(
          const ['Active', 'Finished'],
          finished ? 1 : 0,
          (i) => setState(() => finished = i == 1),
        ),
        if (failed)
          OutlinedButton(
            onPressed: () {
              setState(() => failed = false);
              listen();
            },
            child: const Text('Disconnected · Retry'),
          ),
        if (items.isEmpty)
          const Text('No matching updates received in this view.'),
        for (final t in items)
          Builder(
            builder: (_) {
              final status = t['status'],
                  spec = t['specification'],
                  progress = status['progressPercentage'];
              final destination = taskDestination(t);
              final menu = [
                if (destination != null)
                  destination.$1 == Destination.job
                      ? 'View job'
                      : 'Open application',
                if (!finished && spec?['canPause'] == true)
                  status['state'] == 'SUSPENDED' ? 'Resume' : 'Pause',
                if (!finished && spec?['canCancel'] == true) 'Cancel',
              ];
              return ExpansionTile(
                title: Text(status['title'] ?? 'Task #${t['taskId']}'),
                subtitle: Text(
                  _describe([
                    if (t['epoch'] != epoch || failed) 'Last known',
                    status['state'],
                    status['progress'],
                    if (progress is num && progress >= 0) '$progress%',
                  ]),
                ),
                children: [
                  SelectableText(
                    _describe([
                      t['provider'],
                      _dateLabel(t['modifiedAt']),
                      status['body'],
                    ]),
                  ),
                  if (pending.containsKey(t['taskId']))
                    const Text(
                      'Change unconfirmed. Waiting for a new task state.',
                    )
                  else if (!failed && t['epoch'] == epoch && menu.isNotEmpty)
                    Wrap(
                      children: [
                        for (final option in menu)
                          OutlinedButton(
                            onPressed: () => changeTask(t, option),
                            child: Text(option),
                          ),
                      ],
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}
