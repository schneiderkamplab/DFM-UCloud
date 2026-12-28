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
  if (rerun && !_pastStates.containsKey(source['status']?['state'])) {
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

class JobView extends StatefulWidget {
  final Cloud api;
  final String? project;
  final Json job;
  final ValueChanged<bool>? paneClose;
  final ValueChanged<String>? onSubmitted;
  final JobConnections connections;
  final String title;
  const JobView(
    this.api,
    this.project,
    this.job,
    this.connections,
    this.title, {
    this.paneClose,
    this.onSubmitted,
    super.key,
  });
  @override
  State<JobView> createState() => _JobViewState();
}

class _JobViewState extends State<JobView> {
  JobFeed? socket;
  Timer? timer, ageTimer;
  Metrics metrics = Metrics();
  int? adjustedExpiry;
  String get id => widget.job['id'];
  String get state => metrics.state ?? widget.job['status']['state'];
  int rank = 0, epoch = 0, retries = 0;
  static const delays = [2, 4, 8, 16, 30];
  bool disconnected = false;
  @override
  void initState() {
    super.initState();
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
    timer?.cancel();
    socket?.close();
    super.dispose();
  }

  Future<void> connect({bool automatic = false}) async {
    if (!automatic) retries = 0;
    var retry = true;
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
            widget.connections.updates(payload['initialJob']['updates']);
          }
          widget.connections.updates(payload['updates']);
          metrics.receive(payload, rank);
          if (metrics.samples.isNotEmpty && payload['log'] != null) {
            Observations.of(widget.api)
                .capture(widget.project, id, rank, metrics.samples);
          }
          setState(() {});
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
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            child: Row(
              children: [
                Expanded(child: Text('Connect', style: strong)),
                Flexible(
                  flex: 3,
                  child: Wrap(
                    spacing: 8,
                    children: jobActions(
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
                ),
              ],
            ),
          ),
          Divider(height: 1, color: line),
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

  Widget management(BuildContext context) => panel(
    Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ConnectionRow('Job ID', id),
          if ((widget.job['specification']['hostname'] ?? '')
              .toString()
              .isNotEmpty)
            _ConnectionRow('Hostname', widget.job['specification']['hostname']),
          const Divider(),
          Text('Manage job', style: strong),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            children: [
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
              if (state == 'RUNNING' || state == 'IN_QUEUE')
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: danger),
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: Text(
                    state == 'RUNNING' ? 'Stop job' : 'Cancel queued job',
                  ),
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
            ],
          ),
        ],
      ),
    ),
  );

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
              TextButton(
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
            ],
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
        const SizedBox(height: 12),
        if (running) connectPanel(),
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
    final monitor = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!queued) ...[
          Row(
            children: [
              Expanded(
                child: Text('Telemetry', style: strong.copyWith(fontSize: 17)),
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
          if (metrics.samples.isEmpty && !disconnected && running)
            Text('Waiting for provider metrics…', style: small)
          else if (metrics.samples.isNotEmpty && !widget.api.demo)
            Text(
              'Last sample · ${DateTime.fromMillisecondsSinceEpoch(metrics.samples.last.first.toInt()).toLocal()} · ${math.max(0, (DateTime.now().millisecondsSinceEpoch - metrics.samples.last.first) ~/ 1000)} s ago',
              style: small,
            ),
          TelemetryCharts(
            metrics.samples,
            key: ValueKey((id, rank)),
            preferences: widget.api.demo
                ? null
                : JobChoices(widget.api.user, id, 'gpu-view'),
          ),
        ],
        if (disconnected && (running || queued))
          OutlinedButton(
            onPressed: connect,
            child: Text(
              timer?.isActive == true
                  ? 'Retry scheduled • Reconnect now'
                  : 'Stream ended • Reconnect',
            ),
          ),
        const SizedBox(height: 12),
        panel(
          ExpansionTile(
            key: ValueKey(('logs', widget.project, id, rank)),
            leading: const Icon(Icons.terminal, size: 19),
            title: const Text('Recent output'),
            children: [
              Container(
                width: double.infinity,
                color: const Color(0xff122841),
                padding: const EdgeInsets.all(16),
                child: SelectableText(
                  metrics.logs.isEmpty ? 'No output yet' : metrics.logs.join(),
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    color: Colors.white,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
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
            Text(jobName(widget.job), overflow: TextOverflow.ellipsis),
            Text(
              '${widget.title} · #$id',
              style: small,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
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
      body: LayoutBuilder(
        builder: (_, constraints) {
          final wide = constraints.maxWidth >= 900 && running;
          final manage = running || queued
              ? management(context)
              : const SizedBox.shrink();
          return SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 350,
                            child: Column(
                              children: [
                                summary,
                                const SizedBox(height: 14),
                                manage,
                              ],
                            ),
                          ),
                          const SizedBox(width: 18),
                          Expanded(child: monitor),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          summary,
                          const SizedBox(height: 16),
                          monitor,
                          const SizedBox(height: 14),
                          manage,
                        ],
                      ),
              ),
            ),
          );
        },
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
