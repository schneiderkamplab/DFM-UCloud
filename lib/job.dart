part of 'main.dart';

Future<Json> _readJobSource(
  Cloud api,
  String? project,
  String id, {
  required bool rerun,
  required bool checkScope,
}) async {
  final source = await api.request(
    'jobs/retrieve',
    project: project,
    query: {
      'id': id,
      'includeParameters': 'true',
      'includeApplication': 'true',
    },
  );
  if (source['id'] != id) {
    throw Problem('Unexpected source job.');
  }
  if (checkScope && !api.demo) {
    final owner = source['owner'];
    if (owner is! Json ||
        !owner.containsKey('project') ||
        owner['project'] != project) {
      throw Problem('Source job is outside the authorized workspace.');
    }
  }
  if (rerun && !pastJobStates.containsKey(source['status']?['state'])) {
    throw Problem('Job is no longer in history. Refresh the job list.');
  }
  return source;
}

Future<String?> cloneJob(
  BuildContext context,
  Cloud api,
  String? project,
  String title,
  Json source, {
  bool rerun = false,
}) async {
  final result = await Navigator.push<String>(
    context,
    MaterialPageRoute(
      builder: (_) =>
          Launch(api, project, title, sourceId: source['id'], rerun: rerun),
    ),
  );
  if (context.mounted && result != null) {
    notice(context, 'Submitted job $result');
  }
  return result;
}

// Older browse responses omit permissions. A fresh review still verifies access.
bool _readOnlyJob(Json job) =>
    job['permissions']?['myself'] is List && !_edits(job);

class JobView extends StatefulWidget {
  final Cloud api;
  final String? project;
  final Json job;
  final ValueChanged<String>? ask;
  final ValueChanged<bool>? paneClose;
  final ValueChanged<String>? onSubmitted;
  final JobConnections connections;
  final String title;
  final InterfaceDetail detail;
  const JobView(
    this.api,
    this.project,
    this.job,
    this.connections,
    this.title, {
    this.detail = InterfaceDetail.expert,
    this.paneClose,
    this.ask,
    this.onSubmitted,
    super.key,
  });
  @override
  State<JobView> createState() => _JobViewState();
}

class _JobViewState extends State<JobView> {
  JobFeed? socket;
  Timer? timer, ageTimer, repaint;
  Metrics metrics = Metrics();
  int? adjustedExpiry;
  String? renamed;
  bool renaming = false;
  Future<void> renameJob() async {
    final original = id, scope = widget.project;
    final value = await _input(
      context,
      'Rename job',
      'Job name',
      initial: renamed ?? jobName(widget.job),
    );
    if (!mounted ||
        value == null ||
        id != original ||
        renaming ||
        value == (renamed ?? jobName(widget.job))) {
      return;
    }
    if (!await confirm(
          context,
          'Rename job #$original',
          '${widget.title} · $value',
        ) ||
        !mounted ||
        id != original ||
        widget.api.closed) {
      return;
    }
    setState(() => renaming = true);
    try {
      final fresh = await _readJobSource(
        widget.api,
        scope,
        original,
        rerun: false,
        checkScope: true,
      );
      if (!mounted ||
          id != original ||
          !_edits(fresh) ||
          fresh['specification']?['name'] !=
              (renamed ?? widget.job['specification']?['name'])) {
        throw Problem('Job or access changed. Refresh first.');
      }
      await widget.api.bulk('jobs/rename', scope, {
        'id': original,
        'newTitle': value,
      });
      if (mounted && id == original) setState(() => renamed = value);
    } catch (e) {
      if (mounted) notice(context, message(e));
    } finally {
      if (mounted) setState(() => renaming = false);
    }
  }

  late String? outputPath = widget.job['output']?['outputFolder'];
  Future<void> browseOutput() {
    final folder = outputPath;
    return _browseOutput(
      context,
      widget.api,
      widget.project,
      widget.title,
      folder,
      () => folder == outputPath,
    );
  }

  final timeline = <(int, String), String>{};
  void recordEvents(dynamic list) {
    if (list is! List) return;
    for (final e in list.whereType<Json>()) {
      final t = e['timestamp'], state = e['state'];
      if (e['outputFolder'] case final String folder) {
        if (_validPath(folder)) outputPath = folder;
      }
      if (t is! int || state is! String || t < 0 || t > 8640000000000000) {
        continue;
      }
      timeline[(t, state)] = DateTime.fromMillisecondsSinceEpoch(t)
          .toLocal()
          .toString();
      if (timeline.length > 500) timeline.remove(timeline.keys.first);
    }
  }

  String get id => widget.job['id'];
  String get state => metrics.state ?? widget.job['status']['state'];
  int page = 0;
  int rank = 0, epoch = 0, retries = 0;
  static const delays = [2, 4, 8, 16, 30];
  bool disconnected = false;
  @override
  void initState() {
    super.initState();
    recordEvents(widget.job["updates"]);
    if (!widget.api.demo) {
      ageTimer = Timer.periodic(const Duration(seconds: 10), (_) {
        if (mounted && metrics.samples.isNotEmpty) setState(() {});
      });
    }
    connect();
  }

  @override
  void dispose() {
    epoch++;
    ageTimer?.cancel();
    repaint?.cancel();
    timer?.cancel();
    socket?.close();
    super.dispose();
  }

  Future<void> connect({bool automatic = false}) async {
    if (!automatic) retries = 0;
    var retry = true;
    repaint?.cancel();
    repaint = null;
    final current = ++epoch;
    socket?.close();
    timer?.cancel();
    setState(() {
      if (!automatic) metrics = Metrics();
      disconnected = false;
    });
    if (widget.api.demo) {
      void sample(int i) {
        metrics.receive({
          'log': [
            {
              'channel': 'utilization-data',
              'stdout':
                  '$i,${52 + 21 * math.sin(i / 6)},${(4 + math.sin(i / 11)) * 1073741824}',
            },
          ],
        }, 0);
      }

      for (var i = 1; i <= 55; i++) {
        sample(i);
      }
      timer = Timer.periodic(
        const Duration(seconds: 1),
        (t) => setState(() => sample(55 + t.tick)),
      );
      return;
    }
    try {
      final ws = await widget.api.follow(widget.project, id);
      if (!mounted || epoch != current) {
        ws.close();
        return;
      }
      socket = ws;
      final uptime = Stopwatch()..start();
      await for (final raw in ws.messages) {
        if (epoch != current) break;
        final packet = decodePacket(raw);
        if (packet == null) continue;
        if (packet['type'] == 'response') {
          final code = packet['status'];
          retry = code is int && (code >= 500 || code == 408 || code == 429);
          break;
        }
        if (packet['payload'] is Json) {
          final payload = packet['payload'];

          if (uptime.elapsed >= const Duration(seconds: 30)) retries = 0;
          if (payload['initialJob'] is Json) {
            outputPath =
                payload['initialJob']['output']?['outputFolder'] ?? outputPath;
            recordEvents(payload['initialJob']['updates']);
            widget.connections.updates(payload['initialJob']['updates']);
          }
          recordEvents(payload['updates']);
          widget.connections.updates(payload['updates']);
          metrics.receive(payload, rank);
          if (metrics.samples.isNotEmpty && payload['log'] != null) {
            Observations.of(widget.api)
                .capture(widget.project, id, rank, metrics.samples);
          }
          if (payload['log'] != null &&
              payload['newStatus'] == null &&
              payload['initialJob'] == null &&
              payload['updates'] == null) {
            repaint ??= Timer(const Duration(milliseconds: 80), () {
              repaint = null;
              if (mounted && current == epoch) setState(() {});
            });
          } else {
            setState(() {});
          }
        }
      }
    } on Problem {
      retry = false;
    } catch (_) {
      // Transport failures can be transient.
    } finally {
      if (mounted && current == epoch) {
        socket?.close();
        timer = null;
        if (retry &&
            !widget.api.closed &&
            retries < delays.length &&
            (state == 'RUNNING' || state == 'IN_QUEUE')) {
          timer = Timer(Duration(seconds: delays[retries++]), () {
            if (mounted && current == epoch && !widget.api.closed) {
              connect(automatic: true);
            }
          });
        }
        setState(() => disconnected = true);
      }
    }
  }

  JobConnections? currentConnections() =>
      mounted && state == 'RUNNING' && !widget.api.closed
      ? widget.connections
      : null;

  Widget connectPanel() {
    final info = widget.connections;
    return panel(
      Column(
        children: [
          ExpansionTile(
            key: ValueKey(('connections', id)),
            tilePadding: const EdgeInsets.symmetric(horizontal: 12),
            title: Text('Connection details', style: strong),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 6, 12),
            children: connectionRows(
              context,
              widget.api,
              widget.project,
              widget.job,
              info,
              currentConnections,
              detail: true,
              rank: rank,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.job['specification'];
    final count = spec['replicas'] as int? ?? 1;
    final running = state == 'RUNNING', queued = state == 'IN_QUEUE';
    final headingColor = running
        ? sea
        : queued
        ? amber
        : muted;

    final connections = <Widget>[
      if (running)
        ...jobActions(
          context,
          widget.api,
          widget.project,
          widget.job,
          widget.connections,
          currentConnections,
          level: widget.detail,
          detail: true,
          rank: rank,
        ),
    ];
    final actions = <ButtonStyleButton>[
      if (running && !widget.api.demo) ...[
        if (_jobInterface(widget.job, 'terminal'))
          OutlinedButton.icon(
            icon: const Icon(Icons.terminal),
            label: const Text('Provider terminal'),
            onPressed: () => _openInteractive(
              context,
              widget.api,
              widget.project,
              widget.title,
              () => currentConnections() != null,
              job: id,
              rank: rank,
            ),
          ),
        for (final v in widget.connections.desktops.where(
          (v) => v.rank == rank,
        ))
          OutlinedButton.icon(
            icon: const Icon(Icons.desktop_windows),
            label: Text(v.target ?? 'Remote desktop'),
            onPressed: () => _openInteractive(
              context,
              widget.api,
              widget.project,
              widget.title,
              () => currentConnections()?.desktops.contains(v) == true,
              job: id,
              rank: v.rank,
              target: v.target,
              desktop: true,
            ),
          ),
      ],
      if (widget.ask != null)
        OutlinedButton.icon(
          icon: const Icon(Icons.chat_outlined),
          label: const Text('Ask Assistant'),
          onPressed: () => widget.ask!(
            'Explain this job in ${widget.title}.\n${renamed ?? jobName(widget.job)} · #$id · $state\n${machineLabel(widget.job)}',
          ),
        ),
      if (_edits(widget.job))
        OutlinedButton.icon(
          onPressed: renaming ? null : renameJob,
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Rename job'),
        ),
      if (running && !_readOnlyJob(widget.job))
        OutlinedButton(
          onPressed: () => reviewRuntime(
            context,
            widget.api,
            widget.project,
            widget.title,
            id,
            authorized: () =>
                mounted && state == 'RUNNING' && !widget.api.closed,
            onExpiry: (value) {
              if (mounted) setState(() => adjustedExpiry = value);
            },
          ),
          child: const Text('Adjust time'),
        ),
      if (state == 'RUNNING' || state == 'IN_QUEUE')
        OutlinedButton.icon(
          icon: const Icon(Icons.copy_all_outlined, size: 17),
          label: const Text('Clone job'),
          onPressed: () async {
            final result = await cloneJob(
              context,
              widget.api,
              widget.project,
              widget.title,
              widget.job,
            );
            if (context.mounted && result != null) {
              widget.onSubmitted?.call(result);
              if (widget.paneClose != null) {
                if (widget.onSubmitted == null) widget.paneClose!(true);
              } else {
                Navigator.pop(context, true);
              }
            }
          },
        ),
      if ((running || queued) && !_readOnlyJob(widget.job))
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: danger),
          icon: const Icon(Icons.stop_circle_outlined),
          label: Text(state == 'RUNNING' ? 'Stop job' : 'Cancel queued job'),
          onPressed: () async {
            final result = await reviewStop(
              context,
              widget.api,
              widget.project,
              widget.title,
              id,
              authorized: () => mounted && !widget.api.closed,
            );
            if (context.mounted && result != null) {
              notice(
                context,
                '${state == "IN_QUEUE" ? "Cancellation" : "Stop"} requested for job $id. Check Jobs for the final state.',
              );
              if (widget.paneClose != null) {
                widget.paneClose!(true);
              } else {
                Navigator.pop(context, true);
              }
            }
          },
        ),
    ];
    final details = SettingsSection('Configuration', [
      _ConnectionRow('Job ID', id),
      if ((widget.job['specification']['hostname'] ?? '').toString().isNotEmpty)
        _ConnectionRow('Hostname', widget.job['specification']['hostname']),

      _ConnectionRow('Nodes', count.toString()),
      if (spec['application']['version'] != null)
        _ConnectionRow('Version', spec['application']['version'].toString()),
    ]);
    final summary = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              "${spec['application']['name']} · ${machineLabel(widget.job)}",
              style: strong,
            ),
            if (running) ...[
              Text(
                remaining(
                  adjustedExpiry == null
                      ? widget.job
                      : {
                          ...widget.job,
                          'status': {
                            ...widget.job['status'],
                            'expiresAt': adjustedExpiry,
                          },
                        },
                ),
                style: small,
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        if (running) connectPanel(),
        const SizedBox(height: 12),
        details,
        if (state == 'IN_QUEUE') ...[
          heading('Queue'),
          Text(queuedHardware(widget.job)),
          VisibleQueue(
            api: widget.api,
            project: widget.project,
            machine: queuedMachine(widget.job),
            nodes: count,
            current: widget.job,
          ),
        ],
      ],
    );

    Widget content(int index, List<Widget> children) => SingleChildScrollView(
      key: ValueKey((widget.project, id, rank, index)),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: widget.paneClose == null,
        leading: widget.paneClose == null
            ? null
            : IconButton(
                tooltip: 'Close details',
                icon: const Icon(Icons.close),
                onPressed: () => widget.paneClose!(false),
              ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              renamed ?? jobName(widget.job),
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              '${widget.title} · #$id',
              style: small,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Job details tour',
            icon: const Icon(Icons.help_outline),
            onPressed: () => spotlight(
              context,
              GuideBook(widget.api.user),
              Guide.jobs,
              lessons: jobDetailLessons,
              detail: true,
            ),
          ),
          IconButton(
            tooltip: 'Copy job link',
            icon: const Icon(Icons.link),
            onPressed: () =>
                copyWorkspaceLink(context, widget.api, Destination.job, id),
          ),
          Container(
            margin: const EdgeInsets.only(right: 12),
            decoration: BoxDecoration(
              color: headingColor.withValues(alpha: .09),
              borderRadius: BorderRadius.circular(9),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Text(
              queued
                  ? 'Queued'
                  : running
                  ? 'Running'
                  : state,
              style: small.copyWith(
                fontWeight: FontWeight.bold,
                color: headingColor,
              ),
            ),
          ),
        ],
      ),

      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: Column(
              children: [
                if (connections.isNotEmpty || actions.isNotEmpty)
                  LayoutBuilder(
                    builder: (c, box) => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          ...connections,
                          if (box.maxWidth >= 760)
                            ...actions
                          else if (actions.isNotEmpty)
                            MenuAnchor(
                              menuChildren: [
                                for (final action in actions)
                                  MenuItemButton(
                                    onPressed: action.onPressed,
                                    style: action.style,
                                    child: action.child!,
                                  ),
                              ],
                              builder: (c, menu, _) => OutlinedButton.icon(
                                icon: const Icon(Icons.more_horiz),
                                label: const Text('Actions'),
                                onPressed: () =>
                                    menu.isOpen ? menu.close() : menu.open(),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                Row(
                  children: [
                    if (!queued)
                      Expanded(
                        child: Subtabs(
                          const ['Overview', 'Telemetry', 'Output'],
                          page,
                          (i) => setState(() => page = i),
                        ),
                      ),
                    if (running && count > 1)
                      DropdownButton<int>(
                        value: rank,
                        items: [
                          for (int i = 0; i < count; i++)
                            DropdownMenuItem(value: i, child: Text('Rank $i')),
                        ],
                        onChanged: (v) {
                          rank = v!;
                          connect();
                        },
                      ),
                  ],
                ),
                if (disconnected && (running || queued))
                  OutlinedButton(
                    onPressed: connect,
                    child: Text(
                      timer?.isActive == true
                          ? 'Retry scheduled • Reconnect now'
                          : 'Stream ended • Reconnect',
                    ),
                  ),

                Expanded(
                  child: IndexedStack(
                    index: queued ? 0 : page,
                    sizing: StackFit.expand,
                    children: [
                      content(0, [
                        summary,
                        if (ArchiveTarget.fromSpec(widget.job['specification'])
                            case final target?)
                          target.card(
                            context,
                            widget.api,
                            widget.project,
                            widget.title,
                            state,
                          ),
                        if (timeline.isNotEmpty)
                          ExpansionTile(
                            title: const Text('Provider status history'),
                            subtitle: const Text(
                              'Up to 500 reported state changes · local time',
                            ),
                            children: [
                              for (final k
                                  in (timeline.keys.toList()
                                    ..sort((a, b) => b.$1.compareTo(a.$1))))
                                ListTile(
                                  title: Text(k.$2),
                                  subtitle: Text(timeline[k]!),
                                ),
                            ],
                          ),
                      ]),
                      if (!queued)
                        content(1, [
                          if (Observations.of(widget.api)
                              .history(widget.project, id, rank)
                              .isNotEmpty)
                            ExpansionTile(
                              title: const Text('Local history'),
                              subtitle: Text(
                                'Rank $rank · Up to one hour observed during this sign-in',
                              ),
                              children: [
                                TelemetryCharts(
                                  Observations.of(widget.api)
                                      .history(widget.project, id, rank),
                                  simple: widget.detail.basic,
                                  key: ValueKey(('history', id, rank)),
                                ),
                              ],
                            ),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Metrics',
                                  style: strong.copyWith(fontSize: 17),
                                ),
                              ),
                              Text(
                                widget.api.demo
                                    ? 'Simulated data'
                                    : !running
                                    ? 'Final samples'
                                    : disconnected
                                    ? 'Disconnected'
                                    : metrics.samples.isEmpty
                                    ? 'Waiting'
                                    : 'Live',
                                style: small,
                              ),
                            ],
                          ),
                          if (metrics.samples.isEmpty &&
                              !disconnected &&
                              running)
                            Text('Waiting for provider metrics…', style: small)
                          else if (metrics.samples.isNotEmpty &&
                              !widget.api.demo)
                            Text(
                              'Last sample · ${DateTime.fromMillisecondsSinceEpoch(metrics.samples.last.first.toInt()).toLocal()} · ${math.max(0, (DateTime.now().millisecondsSinceEpoch - metrics.samples.last.first) ~/ 1000)} s ago',
                              style: small,
                            ),
                          TelemetryCharts(
                            metrics.samples,
                            simple: widget.detail.basic,
                            key: ValueKey((id, rank)),
                            preferences: widget.api.demo
                                ? null
                                : JobChoices(widget.api.user, id, 'gpu-view'),
                          ),
                        ]),
                      if (!queued)
                        content(2, [
                          if (outputPath != null && _validPath(outputPath!))
                            ListTile(
                              leading: const Icon(Icons.folder_open),
                              title: const Text('Browse output files'),
                              subtitle: Text(outputPath!),
                              onTap: browseOutput,
                              trailing: IconButton(
                                tooltip: 'Copy output folder link',
                                icon: const Icon(Icons.link),
                                onPressed: () => copyWorkspaceLink(
                                  context,
                                  widget.api,
                                  Destination.folder,
                                  outputPath!,
                                ),
                              ),
                            ),
                          Container(
                            width: double.infinity,
                            color: const Color(0xff122841),
                            padding: const EdgeInsets.all(16),
                            child: SelectableText(
                              metrics.logs.isEmpty
                                  ? 'No output yet'
                                  : metrics.logs.join(),
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ]),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectionRow extends StatelessWidget {
  final String label, value;
  final bool canCopy;
  final VoidCallback? action;
  const _ConnectionRow(
    this.label,
    this.value, {
    this.canCopy = true,
    this.action,
  });
  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: 84, child: Text(label, style: small)),
      Expanded(child: SelectableText(value, style: strong)),
      if (canCopy)
        IconButton(
          tooltip: 'Copy $label',
          icon: Icon(Icons.copy_outlined, size: 17, color: blue),
          onPressed:
              action ??
              () async {
                try {
                  await Clipboard.setData(ClipboardData(text: value));
                  if (context.mounted) notice(context, '$label copied');
                } catch (_) {
                  if (context.mounted) notice(context, 'Could not copy $label');
                }
              },
        )
      else
        const SizedBox(width: 48, height: 40),
    ],
  );
}
