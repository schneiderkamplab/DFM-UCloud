part of 'main.dart';

Future<String?> cloneJob(
  BuildContext context,
  Cloud api,
  String? project,
  String title,
  Json source,
) async {
  final result = await Navigator.push<String>(
    context,
    MaterialPageRoute(
      builder: (_) => Launch(api, project, title, sourceId: source['id']),
    ),
  );
  if (context.mounted && result != null) {
    notice(context, 'Submitted job $result');
  }
  return result;
}

class Launch extends StatefulWidget {
  final String? sourceId;
  final Cloud api;
  final String? project;
  final String title;
  final JobRequest? proposal;
  final bool Function()? authorized;
  const Launch(
    this.api,
    this.project,
    this.title, {
    this.sourceId,
    this.proposal,
    this.authorized,
    super.key,
  });
  @override
  State<Launch> createState() => _LaunchState();
}

class _LaunchState extends State<Launch> {
  List<Json> apps = [], products = [];
  Json? app, product;
  String query = '', name = '', hours = '1', error = '';
  bool busy = false;
  bool ssh = false;
  String minutes = '0', seconds = '0', replicas = '1';
  JobOptions options = JobOptions();
  bool get cloning => widget.sourceId != null;
  CloneDraft? draft;
  @override
  void initState() {
    super.initState();
    if (widget.proposal != null) {
      prepare();
    } else if (cloning) {
      loadSource();
    }
    loadDrives();
  }

  Map<String, String> drives = {};
  Future<void> loadDrives() async {
    try {
      final list = await widget.api.list(
        'files/collections/browse',
        project: widget.project,
      );
      if (mounted) {
        setState(
          () => drives = {
            for (final d in list)
              if (d['id'] is String && d['specification']?['title'] is String)
                d['id']: d['specification']['title'],
          },
        );
      }
    } catch (_) {
      /* Absolute paths remain editable without drive listing permission. */
    }
  }

  bool preparing = false, invalid = false;
  bool get allowed =>
      widget.proposal == null || widget.authorized?.call() == true;
  Future<void> prepare() async {
    preparing = true;
    final args = widget.proposal!.arguments;
    try {
      if (cloning) {
        await loadSource();
      } else {
        final version = args['version'];
        await search(
          '${args["application"]}${version == null ? "" : ":$version"}',
        );
      }
      if (!mounted) return;
      if (app == null || products.isEmpty) {
        throw Problem(
          'Cannot load the requested app or machine. Close this request and check the app ID, version and workspace.',
        );
      }
      final ref = args['product'];
      if (ref != null) {
        final chosen = products
            .where(
              (p) =>
                  machineKey(p) ==
                  (ref['provider'], ref['category'], ref['id']),
            )
            .firstOrNull;
        if (chosen == null) {
          throw Problem(
            'The requested machine is unavailable in this workspace.',
          );
        }
        options.changeMachine(product, chosen);
        product = chosen;
        error = '';
      }
      name = args['name'] ?? name;
      replicas = '${args["nodes"] ?? replicas}';
      if (args.containsKey('hours') || args.containsKey('minutes')) {
        hours = '${args["hours"] ?? 0}';
        minutes = '${args["minutes"] ?? 0}';
        seconds = '0';
      }
      ssh = args['ssh'] ?? ssh;
      if (args['parameters'] != null) {
        options.applyInputs(args['parameters'], product);
      }
    } catch (e) {
      invalid = true;
      error = message(e);
    } finally {
      if (mounted) setState(() => preparing = false);
    }
  }

  bool checkAccess() {
    if (allowed) return true;
    setState(() {
      busy = false;
      invalid = true;
      error = 'Agent access ended. Close this draft and request a new review.';
    });
    return false;
  }

  Future<void> loadSource() async {
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final source = await widget.api.request(
        'jobs/retrieve',
        project: widget.project,
        query: {
          'id': widget.sourceId!,
          'includeParameters': 'true',
          'includeApplication': 'true',
        },
      );
      if (source['id'] != widget.sourceId) {
        throw Problem('Unexpected source job.');
      }
      if (widget.proposal != null && !widget.api.demo) {
        final owner = source['owner'];
        if (owner is! Json ||
            !owner.containsKey('project') ||
            owner['project'] != widget.project) {
          throw Problem('Source job is outside the authorized workspace.');
        }
      }
      final d = CloneDraft.from(source);
      final spec = d.spec, time = spec['timeAllocation'];
      draft = d;
      app = {
        'metadata': spec['application'],
        'invocation': source['status']?['resolvedApplication']?['invocation'],
      };
      name = d.name;
      replicas = '${spec["replicas"] ?? 1}';
      hours = '${time?["hours"] ?? 1}';
      minutes = '${time?["minutes"] ?? 0}';
      seconds = '${time?["seconds"] ?? 0}';
      ssh = d.sshEnabled;
      options = JobOptions(d);
      await options.load(widget.api, widget.project, app!);
      await loadProducts();
    } catch (e) {
      error = message(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> loadProducts() async {
    products = await widget.api.list(
      'products/v2/browse',
      project: widget.project,
      query: {'filterProductType': 'COMPUTE', 'filterUsable': 'true'},
    );
    product = cloning ? products.where(draft!.matches).firstOrNull : null;
    if (products.isEmpty) {
      error = 'No usable compute products in this workspace.';
    } else if (cloning && product == null) {
      error = 'Original product unavailable. Select another compute product.';
    }
  }

  Future<void> search([String? direct]) async {
    final text = direct ?? query.trim();
    if (busy || text.isEmpty) return;
    setState(() {
      busy = true;
      app = null;
      options = JobOptions();
      name = '';
      ssh = false;
      hours = '1';
      minutes = '0';
      seconds = '0';
      replicas = '1';
      error = '';
      apps = [];
      products = [];
      product = null;
    });
    try {
      apps = await catalogMatches(widget.api, widget.project, text);
      if (apps.isEmpty) {
        error = 'No matching apps.';
        return;
      }
      if (direct != null &&
          apps.first['metadata']['name'] == direct.split(':').first) {
        app = apps.first;
        await options.load(widget.api, widget.project, app!);
      }
      await loadProducts();
    } catch (e) {
      error = message(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> selectApp(Json selected) async {
    setState(() => busy = true);
    await options.load(widget.api, widget.project, selected);
    if (mounted) {
      setState(() {
        app = selected;
        busy = false;
      });
    }
  }

  Future<void> submit() async {
    if (busy || product == null || invalid || !checkAccess()) return;
    final h = int.tryParse(hours),
        min = int.tryParse(minutes),
        sec = int.tryParse(seconds),
        nodes = int.tryParse(replicas);
    Json values;
    List<Json> attachments;
    try {
      values = options.validated(product!);
      attachments = options.resources;
    } on Problem catch (e) {
      setState(() => error = e.text);
      return;
    }
    if (h == null ||
        h < 0 ||
        min == null ||
        min < 0 ||
        min >= 60 ||
        sec == null ||
        sec < 0 ||
        sec >= 60 ||
        h + min + sec == 0 ||
        nodes == null ||
        nodes < 1) {
      setState(
        () => error = 'Use a positive duration and replica count. Minutes and seconds must be 0–59.',
      );
      return;
    }
    final m = app!['metadata'], p = product!, category = p['category'];
    final label = name.trim().isEmpty
        ? m['name']
        : name == draft?.name
        ? name
        : name.trim();
    final hostname = draft?.hostname;
    final hostReview = hostname == null ? '' : 'Hostname · $hostname\n';
    final review = widget.proposal == null
        ? ''
        : [
            for (final entry in values.entries)
              if (entry.value['type'] == 'file')
                '${entry.key} · ${entry.value["path"]} (${entry.value['readOnly'] == true ? 'read only' : 'writable'})'
              else
                '${entry.key} · ${entry.value["value"] ?? entry.value["type"]}',
            for (final item in attachments)
              if (item['type'] == 'file')
                'Mount · ${item["path"]} (${item["readOnly"] == true ? "read only" : "writable"})'
              else
                'Resource · ${item["type"]}',
          ].join('\n');
    if (!await confirm(
      context,
      widget.proposal == null ? 'Start $label?' : 'Approve agent job “$label”?',
      '${widget.title} • ${m['name']} ${m['version'] ?? ''}\n${category['provider']} / ${p['name']} • $nodes node(s) • ${h}h ${min}m ${sec}s\n${hardware(p, nodes)}\n${hostReview}SSH ${ssh ? 'on' : 'off'} · ${values.length} parameters · ${attachments.length} resources\n$review\nThis creates a new job and uses your workspace allocation.',
    )) {
      return;
    }
    if (!mounted || !checkAccess()) return;
    widget.proposal?.state = 'submitting';
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final item = <String, dynamic>{
        'application': {'name': m['name'], 'version': m['version']},
        'product': {
          'id': p['name'],
          'provider': category['provider'],
          'category': category['name'],
        },
        'name': label,
        'hostname': ?hostname,
        'replicas': nodes,
        'sshEnabled': ssh,
        'parameters': values,
        'resources': attachments,
        'timeAllocation': {'hours': h, 'minutes': min, 'seconds': sec},
      };
      Json result;
      try {
        result = await widget.api.bulk('jobs', widget.project, item);
      } on DuplicateJob {
        if (!mounted) return;
        widget.proposal?.state = 'pending_review';
        setState(() => busy = false);
        if (!await confirm(
          context,
          'Start a duplicate job?',
          'UCloud found a matching job. Starting $label in ${widget.title} will use additional allocation and may write to the same files.',
        )) {
          return;
        }
        if (!mounted || !checkAccess()) return;
        widget.proposal?.state = 'submitting';
        setState(() => busy = true);
        result = await widget.api.bulk('jobs', widget.project, {
          ...item,
          'allowDuplicateJob': true,
        });
      }
      if (result['id'] == null) throw Problem('No job ID returned.');
      if (mounted) Navigator.pop(context, result['id']);
    } catch (e) {
      if (mounted) {
        setState(() {
          widget.proposal?.state = 'outcome_unknown';
          if (widget.proposal != null) invalid = true;
          error = '${message(e)} Check Jobs before retrying.';
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('${cloning ? 'Clone job' : 'Start app'} • ${widget.title}'),
    ),
    bottomNavigationBar: app == null || invalid || preparing
        ? null
        : Material(
            color: Colors.white,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        error.isNotEmpty
                            ? error
                            : product == null
                            ? 'Choose a compute product'
                            : "${product!['name']}  ·  $replicas node(s)  ·  ${hours}h ${minutes}m ${seconds}s",
                        style: error.isNotEmpty
                            ? const TextStyle(color: Colors.red)
                            : strong,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: busy || product == null ? null : submit,
                      child: const Text('Review launch'),
                    ),
                  ],
                ),
              ),
            ),
          ),
    body: preparing
        ? const Center(child: CircularProgressIndicator())
        : invalid
        ? Center(child: Text(error))
        : AbsorbPointer(
            absorbing: busy,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.proposal != null)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.smart_toy_outlined),
                          title: const Text(
                            'Agent request • Review before starting',
                          ),
                          subtitle: Text(
                            'Request ${widget.proposal!.arguments["requestId"]} · Check hardware, duration, scripts and shared files. Back cancels the request.',
                          ),
                        ),
                      if (cloning) ...[
                        Text(
                          'Source job ${widget.sourceId} • New job, no runtime state copied. Shared files still reference their original paths.',
                        ),
                        if (draft != null && draft!.omitted.isNotEmpty)
                          Text(
                            'Excluded bindings: ${draft!.omitted.join(", ")}. Review required resources before launch.',
                          ),
                        if (!busy && app == null)
                          OutlinedButton(
                            onPressed: loadSource,
                            child: const Text('Retry source lookup'),
                          ),
                      ] else if (widget.proposal == null && app == null) ...[
                        const Text(
                          'Choose an application',
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Search by name or enter an exact app ID and optional version.',
                          style: small,
                        ),
                        const SizedBox(height: 20),
                        TextField(
                          enabled: !busy,
                          autofocus: true,
                          onChanged: (v) => query = v,
                          onSubmitted: (_) => search(),
                          decoration: InputDecoration(
                            labelText: 'Search apps',
                            hintText: 'App name or name:version',
                            suffixIcon: IconButton(
                              onPressed: busy ? null : search,
                              icon: const Icon(Icons.search),
                            ),
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: busy
                                ? null
                                : () => search('terminal-ubuntu'),
                            icon: const Icon(Icons.terminal),
                            label: const Text(
                              'Terminal Ubuntu · terminal-ubuntu',
                            ),
                          ),
                        ),
                      ],
                      if (busy) const LinearProgressIndicator(),
                      if (error.isNotEmpty && app == null)
                        Text(error, style: const TextStyle(color: Colors.red)),
                      if (app == null)
                        for (final a in apps)
                          ListTile(
                            title: Text(
                              a['metadata']['title'] ?? a['metadata']['name'],
                            ),
                            subtitle: Text(
                              "${a['metadata']['name']} • ${a['metadata']['version'] ?? 'Default version'}",
                            ),
                            onTap: busy ? null : () => selectApp(a),
                          )
                      else ...[
                        if (!cloning && widget.proposal == null)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              icon: const Icon(Icons.arrow_back, size: 16),
                              label: const Text('Change application'),
                              onPressed: () async {
                                if (await confirm(
                                      context,
                                      'Change application?',
                                      'This discards the current draft.',
                                    ) &&
                                    mounted) {
                                  setState(() {
                                    app = null;
                                    product = null;
                                    options = JobOptions();
                                    name = '';
                                    ssh = false;
                                    hours = '1';
                                    minutes = '0';
                                    seconds = '0';
                                    replicas = '1';
                                    error = '';
                                    query = '';
                                  });
                                }
                              },
                            ),
                          ),
                        heading(
                          "${app!['metadata']['name']} • ${app!['metadata']['version'] ?? 'Default version'}",
                        ),
                        const Text(
                          'Reservation',
                          style: TextStyle(
                            color: sea,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 16),
                        MachinePicker(
                          key: ObjectKey(products),
                          api: widget.api,
                          project: widget.project,
                          products: products,
                          selected: product,
                          replicas: replicas,
                          onNodes: (v) => setState(() => replicas = v),
                          onSelected: (v) => setState(() {
                            options.changeMachine(product, v);
                            product = v;
                            error = '';
                          }),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          initialValue: name,
                          onChanged: (v) => name = v,
                          decoration: const InputDecoration(
                            labelText: 'Job name (optional)',
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                initialValue: hours,
                                keyboardType: TextInputType.number,
                                onChanged: (v) => setState(() => hours = v),
                                decoration: const InputDecoration(
                                  labelText: 'Hours',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                initialValue: minutes,
                                keyboardType: TextInputType.number,
                                onChanged: (v) => setState(() => minutes = v),
                                decoration: const InputDecoration(
                                  labelText: 'Minutes',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                initialValue: seconds,
                                keyboardType: TextInputType.number,
                                onChanged: (v) => setState(() => seconds = v),
                                decoration: const InputDecoration(
                                  labelText: 'Seconds',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Enable SSH'),
                          value: ssh,
                          onChanged: (v) => setState(() => ssh = v),
                        ),
                        if (product != null)
                          Configuration(
                            options,
                            product!,
                            drives: drives,
                            key: ObjectKey(options),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
  );
}

class JobView extends StatefulWidget {
  final Cloud api;
  final String? project;
  final Json job;
  final JobConnections connections;
  final String title;
  const JobView(
    this.api,
    this.project,
    this.job,
    this.connections,
    this.title, {
    super.key,
  });
  @override
  State<JobView> createState() => _JobViewState();
}

class _JobViewState extends State<JobView> {
  JobFeed? socket;
  Timer? timer;
  Metrics metrics = Metrics();
  String get id => widget.job['id'];
  String get state => metrics.state ?? widget.job['status']['state'];
  int rank = 0, epoch = 0, retries = 0;
  static const delays = [2, 4, 8, 16, 30];
  bool disconnected = false, opening = false;
  @override
  void initState() {
    super.initState();
    connect();
  }

  @override
  void dispose() {
    epoch++;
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

  Future<void> open() async {
    if (widget.api.demo) {
      notice(context, 'Demo jobs have no web interface.');
      return;
    }
    setState(() => opening = true);
    try {
      final reply = await widget.api.bulk(
        'jobs/interactiveSession',
        widget.project,
        {'id': id, 'rank': rank, 'sessionType': 'WEB'},
      );
      final session = reply['session'];
      if (session?['type'] != 'web' || session['jobId'] != id) {
        throw Problem('No web interface for this job.');
      }
      if (mounted) await openWeb(session['redirectClientTo']);
    } catch (e) {
      if (mounted) notice(context, message(e));
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  Widget chart(String name, int index, double scale, String unit) {
    final values = metrics.samples
        .where((v) => v.length > index && v[index].isFinite)
        .map((v) => v[index] / scale)
        .toList();
    if (values.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: panel(
        Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(name),
                  Text(
                    '${values.last.toStringAsFixed(2)} $unit',
                    style: const TextStyle(
                      color: sea,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 100,
                width: double.infinity,
                child: CustomPaint(painter: Trace(values)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.job['specification'];
    final count = spec['replicas'] as int? ?? 1;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(jobName(widget.job), overflow: TextOverflow.ellipsis),
            Text(widget.title, style: small, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1060),
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Chip(
                    avatar: Icon(
                      state == 'RUNNING' ? Icons.play_circle : Icons.schedule,
                      size: 17,
                      color: state == 'RUNNING' ? sea : amber,
                    ),
                    label: Text(switch (state) {
                      'IN_QUEUE' => 'Queued',
                      'RUNNING' => 'Running',
                      _ => state,
                    }),
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: line),
                  ),
                  Text(
                    "${spec['application']['name']}  ·  ${machineLabel(widget.job)}",
                    style: strong,
                  ),
                  if (state == 'RUNNING' && remaining(widget.job).isNotEmpty)
                    Text(remaining(widget.job), style: strong),
                  SelectableText('Job $id', style: small),
                  if (state == 'RUNNING' || state == 'IN_QUEUE')
                    OutlinedButton.icon(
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
                          notice(context, 'Stop submitted for job $id');
                          Navigator.pop(context, true);
                        }
                      },
                    ),
                ],
              ),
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
              if (state == 'RUNNING') ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: opening ? null : open,
                      icon: const Icon(Icons.open_in_new, size: 17),
                      label: Text(opening ? 'Opening…' : 'Open web interface'),
                    ),
                    if (widget.connections.target case final target?)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.terminal, size: 17),
                        label: const Text('SSH terminal'),
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => TerminalDialog(
                            account: widget.api.user,
                            target: target,
                            jobId: id,
                            demo: widget.api.demo,
                            current: () =>
                                mounted &&
                                !widget.api.closed &&
                                state == 'RUNNING' &&
                                widget.connections.target?.endpoint ==
                                    target.endpoint &&
                                widget.connections.target?.user == target.user,
                          ),
                        ),
                      ),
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
                          Navigator.pop(context, true);
                        }
                      },
                    ),
                    if (count > 1)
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
                heading('Connections'),
                panel(
                  Column(
                    children: [
                      for (final f in widget.connections.fields.entries)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 3,
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 86,
                                child: Text(f.key, style: small),
                              ),
                              Expanded(
                                child: SelectableText(f.value, style: strong),
                              ),
                              if (![
                                'Unavailable',
                                'Not reported',
                                'None reported',
                                'Lookup failed',
                                'Checking…',
                              ].contains(f.value))
                                IconButton(
                                  tooltip: 'Copy ${f.key}',
                                  icon: const Icon(
                                    Icons.copy_outlined,
                                    size: 16,
                                    color: blue,
                                  ),
                                  onPressed: () async {
                                    await Clipboard.setData(
                                      ClipboardData(text: f.value),
                                    );
                                    if (context.mounted) {
                                      notice(context, '${f.key} copied');
                                    }
                                  },
                                )
                              else
                                const SizedBox(height: 32),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 5),
                const Text(
                  'App ports are internal. Firewall rules alone cannot confirm a listening service.',
                  style: small,
                ),
              ],
              if (state != 'IN_QUEUE') ...[
                heading(
                  widget.api.demo ? 'Simulated telemetry' : 'Live telemetry',
                ),
                if (metrics.samples.isEmpty && !disconnected)
                  const Text('Waiting for provider metrics…', style: small)
                else if (metrics.samples.isNotEmpty && !widget.api.demo)
                  Text(
                    'Last sample · ${DateTime.fromMillisecondsSinceEpoch(metrics.samples.last.first.toInt()).toLocal()}',
                    style: small,
                  ),
                LayoutBuilder(
                  builder: (_, c) {
                    final cards = [
                      chart('CPU', 1, 1, '%'),
                      chart('Memory', 2, 1073741824, 'GiB'),
                      if (metrics.samples.isNotEmpty)
                        for (
                          int i = 7;
                          i + 1 < metrics.samples.last.length;
                          i += 2
                        ) ...[
                          chart('GPU ${(i - 7) ~/ 2 + 1}', i, 1, '%'),
                          chart(
                            'GPU ${(i - 7) ~/ 2 + 1} memory',
                            i + 1,
                            1073741824,
                            'GiB',
                          ),
                        ],
                    ];
                    return Wrap(
                      spacing: 12,
                      children: [
                        for (final card in cards)
                          SizedBox(
                            width: c.maxWidth >= 550
                                ? (c.maxWidth - 12) / 2
                                : c.maxWidth,
                            child: card,
                          ),
                      ],
                    );
                  },
                ),
              ],
              if (disconnected)
                OutlinedButton(
                  onPressed: connect,
                  child: Text(
                    timer?.isActive == true
                        ? 'Retry scheduled • Reconnect now'
                        : 'Stream ended • Reconnect',
                  ),
                ),
              const SizedBox(height: 16),
              panel(
                ExpansionTile(
                  key: ValueKey(('logs', widget.project, id, rank)),
                  leading: const Icon(Icons.terminal, size: 19),
                  title: const Text('Recent output'),
                  children: [
                    Container(
                      width: double.infinity,
                      color: navy,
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
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class Trace extends CustomPainter {
  final List<double> data;
  Trace(this.data);
  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = mist
      ..strokeWidth = 1;
    for (int i = 0; i <= 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final max = data.fold<double>(1, math.max) * 1.1;
    final points = [
      for (int i = 0; i < data.length; i++)
        Offset(
          i * size.width / math.max(1, data.length - 1),
          size.height * (1 - data[i] / max),
        ),
    ];
    final path = Path()..addPolygon(points, false);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = sea,
    );
    canvas.drawCircle(points.last, 3, Paint()..color = sea);
  }

  @override
  bool shouldRepaint(Trace oldDelegate) => true;
}
