part of 'main.dart';

class Launch extends StatefulWidget {
  final String? sourceId, initialApp, initialFolder, initialFile;
  final bool rerun, openWith, guided;
  final InterfaceDetail detail;
  final VoidCallback? changeWorkspace;
  final String? archiveFormat;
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
    this.detail = InterfaceDetail.expert,
    this.initialApp,
    this.openWith = false,
    this.archiveFormat,
    this.initialFolder,
    this.initialFile,
    this.rerun = false,
    this.guided = false,
    this.changeWorkspace,
    this.proposal,
    this.authorized,
    super.key,
  });
  @override
  State<Launch> createState() => _LaunchState();
}

class _LaunchState extends State<Launch> with _DraftEditor<Launch> {
  bool extraTools = false;
  InterfaceDetail get editorDetail =>
      extraTools || cloning || widget.proposal != null
      ? InterfaceDetail.expert
      : widget.detail;
  late final delivery = _delivery(widget.api, widget.project, grant: false);
  bool uncertain = false;
  bool sending = false, accepted = false;
  String? rejected;
  late int? guideStep = widget.guided ? 1 : null;
  Future<KeyReadiness>? readiness;
  void showJobStep(int? step) {
    FocusScope.of(context).unfocus();
    setState(() {
      guideStep = step;
      if (step == 2) {
        readiness = _keyReadiness(widget.api, widget.project, () => mounted);
      }
    });
  }

  Widget guidedActions(bool enabled) => Wrap(
    spacing: 6,
    children: [
      if (guideStep! > 1)
        OutlinedButton(
          onPressed: busy ? null : () => showJobStep(guideStep! - 1),
          child: const Text('Back'),
        ),
      FilledButton(
        onPressed: !enabled
            ? null
            : guideStep == 3
            ? submit
            : () => showJobStep(guideStep! + 1),
        child: Text(switch (guideStep) {
          1 => 'Job access',
          2 => 'Folders',
          _ => 'Review launch',
        }),
      ),
    ],
  );

  @override
  Json? snapshot() {
    final meta = app?['metadata'];
    if (meta == null) return null;
    return {
      'name': name,
      'app': meta['name'],
      'version': meta['version'],
      'machine': product == null
          ? null
          : [
              product!['category']['provider'],
              product!['category']['name'],
              product!['name'],
            ],
      'hours': hours,
      'minutes': minutes,
      'seconds': seconds,
      'nodes': replicas,
      'ssh': ssh,
      'host': host,
      'openedFile': openedFile,
      'values': options.values,
      'resources': options.resources,
      'sources': storage.sources,
      'sourceNames': {
        for (final scope in storage.sources.values.toSet())
          if (storage.names.containsKey(scope)) scope: storage.names[scope],
      },
    };
  }

  Future<void> startEditor() async {
    if (cloning) await loadSource();
    if (!mounted || cloning && app == null) return;
    await offer(
      widget.api,
      widget.project,
      widget.title,
      cloning
          ? '${widget.rerun ? "Rerun" : "Clone"} #${widget.sourceId}'
          : 'New job',
    );
    if (mounted && app == null && widget.initialApp != null) {
      await search(widget.initialApp);
    }
  }

  void includePath() {
    final path = widget.initialFolder ?? widget.initialFile;
    if (path == null) return;
    if (widget.initialFile != null) {
      openedFile = path;
      if (widget.openWith) {
        final parent = path.lastIndexOf('/') > 0
            ? path.substring(0, path.lastIndexOf('/'))
            : path;
        if (!mountsAllowed) {
          error =
              'This application does not allow access to the parent folder.';
          return;
        }
        options.resources.add({
          'type': 'file',
          'path': parent,
          'readOnly': false,
        });
        if (widget.archiveFormat != null &&
            app?['metadata']?['name'] == 'archiver') {
          options.applyInputs({'format': widget.archiveFormat}, null);
        }
        hours = '3';
      }
    } else if (mountsAllowed) {
      options.resources.add({'type': 'file', 'path': path, 'readOnly': false});
    } else {
      error = 'This app does not support folder mounts.';
      return;
    }
    storage.choose(
      widget.project ?? '',
      path,
      file: widget.initialFile != null,
    );
  }

  @override
  Future<void> restoreDraft(Json data) async {
    setState(() => busy = true);
    try {
      final meta = app?['metadata'];
      final match =
          cloning &&
              meta?['name'] == data['app'] &&
              meta?['version'] == data['version']
          ? app!
          : (await catalogMatches(
              widget.api,
              widget.project,
              '${data["app"]}:${data["version"]}',
            )).single;
      final next = JobOptions();
      await next.load(widget.api, widget.project, match);
      if (next.warning.isNotEmpty) throw Problem(next.warning);
      await loadProducts();
      if (!mounted) return;
      final m = data['machine'];
      final chosen = m == null
          ? null
          : products
                .where((v) => machineKey(v) == (m[0], m[1], m[2]))
                .firstOrNull;
      storage.sources.addAll((data['sources'] as Map).cast<String, String>());
      storage.names.addAll((data['sourceNames'] as Map).cast<String, String>());
      next.values.addAll(data['values'] as Json);
      next.resources.addAll(rows(data['resources']));
      setState(() {
        app = match;
        product = chosen;
        options = next;
        name = data['name'];
        host = data['host'];
        openedFile = data['openedFile'];
        ssh = data['ssh'];
        replicas = data['nodes'];
        hours = data['hours'];
        minutes = data['minutes'];
        seconds = data['seconds'];
        if (m != null && chosen == null) {
          error = 'Saved machine unavailable. Choose a machine.';
        }
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<Json> apps = [], products = [];
  Json? app, product;
  String query = '', name = '', hours = '1', error = '';
  bool busy = false;
  bool ssh = false;
  String host = '', openedFile = '';
  String minutes = '0', seconds = '0', replicas = '1';
  JobOptions options = JobOptions();
  bool get cloning => widget.sourceId != null;
  CloneDraft? draft;
  @override
  void initState() {
    super.initState();
    if (widget.proposal != null) {
      prepare();
    } else {
      startEditor();
    }
    loadDrives();
    loadBalances();
    if (!cloning && widget.proposal == null) loadRecent();
  }

  late final storage = StorageSources(
    widget.api,
    widget.project,
    widget.title,
    widget.proposal != null,
  );
  bool get providerForm =>
      app?['invocation']?['tool']?['tool']?['description']?['backend'] == 'UCX';
  Widget providerFormNotice() {
    final meta = app!['metadata'];
    return _launchCard('Provider-managed form', [
      Text('${meta["name"]} · ${meta["version"]}', style: strong),
      const SettingNotice(
        'This app requires interactive provider controls that the standard job editor cannot validate. No job was submitted.',
      ),
      if (widget.proposal == null)
        FilledButton.icon(
          icon: const Icon(Icons.dynamic_form_outlined),
          label: const Text('Open interactive form'),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ProviderForm(
                api: widget.api,
                scope: widget.project,
                workspace: widget.title,
                name: meta['name'],
                version: meta['version'],
                products: products,
              ),
            ),
          ),
        ),
      if (widget.proposal == null && !widget.api.demo)
        OutlinedButton.icon(
          icon: const Icon(Icons.open_in_browser),
          label: const Text('Open provider form in UCloud'),
          onPressed: () async {
            if (!await confirm(
                  context,
                  'Continue in your browser?',
                  'Check the signed-in account and workspace (${widget.title}) before using the provider form. Local inputs will stay here.',
                ) ||
                !mounted ||
                widget.api.closed) {
              return;
            }
            final url = Uri.parse(widget.api.origin).replace(
              path: '/app/jobs/create',
              queryParameters: {
                'app': meta['name'],
                'version': ?meta['version'],
              },
            );
            try {
              await openWeb(url.toString());
            } catch (e) {
              if (mounted) notice(context, message(e));
            }
          },
        ),
      if (!cloning && widget.proposal == null)
        OutlinedButton(
          onPressed: changeApp,
          child: const Text('Change application'),
        ),
    ]);
  }

  bool get mountsAllowed {
    final inv = app?['invocation'];
    final backend = inv?['tool']?['tool']?['description']?['backend'];
    return inv?['allowAdditionalMounts'] ??
        (backend == null ||
            backend == 'DOCKER' && inv?['applicationType'] != 'BATCH');
  }

  Map<String, String> drives = {};
  Future<void> loadDrives() async {
    try {
      await storage.read(widget.project ?? '');
      if (mounted) {
        setState(() => drives = storage.titles(widget.project ?? ''));
      }
    } catch (_) {}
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
      if (providerForm) {
        throw Problem('A provider form requires manual review in UCloud.');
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
      if (mounted && widget.proposal!.automatic) {
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
          if (error.isEmpty && !invalid && options.warning.isEmpty) {
            await submit();
          }
          if (mounted &&
              ModalRoute.of(context)?.isCurrent == true &&
              widget.proposal!.state == 'pending_review') {
            widget.proposal!.state = 'failed';
            Navigator.pop(context);
          }
        });
      }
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
      final source = await _readJobSource(
        widget.api,
        widget.project,
        widget.sourceId!,
        rerun: widget.rerun,
        checkScope: widget.rerun || widget.proposal != null,
      );
      final d = await _cloneWithBindings(widget.api, widget.project, source);
      if (!mounted || !checkAccess()) return;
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
      host = d.hostname ?? '';
      openedFile = spec['openedFile'] ?? '';
      options = JobOptions(d);
      await options.load(widget.api, widget.project, app!);
      await loadProducts();
    } catch (e) {
      app = null;
      apps = [];
      error = message(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<List<Json>> usableMachines() => widget.api.list(
    'products/v2/browse',
    project: widget.project,
    query: {'filterProductType': 'COMPUTE', 'filterUsable': 'true'},
  );

  Future<void> loadProducts() async {
    products = await usableMachines();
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
        includePath();
      }
      await loadProducts();
    } catch (e) {
      app = null;
      apps = [];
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
        includePath();
        busy = false;
      });
    }
  }

  Future<bool> validateStorage(List<Json> files) async {
    setState(() => busy = true);
    try {
      await storage.validate(files, product!['category']['provider']);
      return mounted && checkAccess();
    } catch (e) {
      if (mounted) setState(() => error = 'Storage access · ${message(e)}');
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    if (busy || product == null || invalid || providerForm || !checkAccess()) {
      return;
    }
    final nodes = int.tryParse(replicas);
    if (nodes == null || nodes < 1 || runtimeSeconds == null) return;
    final h = int.parse(hours),
        min = int.parse(minutes),
        sec = int.parse(seconds);
    Json values;
    List<Json> attachments;
    try {
      if (openedFile.isNotEmpty) {
        JobOptions.checkPath({'path': openedFile}, 'file to open');
      }
      values = options.validated(product!);
      attachments = options.resources;
    } on Problem catch (e) {
      if (widget.proposal?.automatic != true) settingsController.expand();
      setState(() => error = e.text);
      return;
    }
    final files = <Json>[
      for (final v in [...values.values, ...attachments])
        if (v['type'] == 'file') v,
      if (openedFile.isNotEmpty) {'path': openedFile},
    ];
    if (!mountsAllowed && attachments.any((v) => v['type'] == 'file')) {
      setState(
        () => error = 'This application does not allow additional mounts.',
      );
      return;
    }
    final paths = attachments
        .where((a) => a['type'] == 'file')
        .map((a) => a['path'])
        .toList();
    if (paths.toSet().length != paths.length) {
      setState(() => error = 'Check duplicate folders before review.');
      return;
    }
    if (!await validateStorage(files)) return;
    if (!mounted) return;
    final missing = <String>{};
    if (drives.isNotEmpty) {
      for (final item in [
        ...values.values,
        ...attachments,
        if (openedFile.isNotEmpty) {'type': 'file', 'path': openedFile},
      ]) {
        if (item['type'] != 'file') continue;
        final path = item['path'] as String;
        if (!storage.sources.containsKey(path.split('/')[1]) &&
            !drives.containsKey(path.split('/')[1])) {
          missing.add(path);
        }
      }
    }
    final automatic = widget.proposal?.automatic == true;
    if (automatic && missing.isNotEmpty) return;
    if (missing.isNotEmpty &&
        !await confirm(
          context,
          'Unlisted drive',
          'These paths refer to drives outside the visible drive list. Check the paths or confirm to review them anyway.\n${missing.join("\n")}',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => error = '');
    final m = app!['metadata'], p = product!, category = p['category'];
    final archive = ArchiveTarget.fromSpec({
      'application': m,
      'openedFile': openedFile,
      'parameters': values,
    });
    final reviewAccount = widget.api.user;
    bool archiveActive() =>
        mounted && allowed && widget.api.user == reviewAccount;
    if (archive != null) {
      if (automatic && archive.extracting) {
        setState(
          () => error = 'Review the extraction destination before launching.',
        );
        return;
      }
      setState(() => busy = true);
      try {
        await archive.checkDestination(
          widget.api,
          widget.project,
          archiveActive,
        );
      } catch (e) {
        if (mounted) setState(() => error = 'No job submitted. ${message(e)}');
        return;
      } finally {
        if (mounted) setState(() => busy = false);
      }
      if (!archiveActive() || !mounted) return;
    }
    final label = name.trim().isEmpty
        ? m['name']
        : name == draft?.name
        ? name
        : name.trim();
    final hostname = host.trim().isEmpty ? null : host;
    FocusScope.of(context).unfocus();
    final action = automatic
        ? 'start'
        : await Navigator.push<String>(
            context,
            MaterialPageRoute(
              builder: (c) => _LaunchReview(
                storage: storage,
                workspace: widget.title,
                label: label,
                metadata: m,
                machine: p,
                nodes: nodes,
                time: durationLabel,
                impact: impact(p),
                ssh: ssh,
                host: hostname,
                openedFile: openedFile,
                values: values,
                attachments: attachments,
                origin: origin,
                agent: widget.proposal != null,
                omitted: draft?.omitted ?? const [],
                warning: [
                  options.warning,
                  options.creationNotice,
                  if (missing.isNotEmpty)
                    'Unverified paths · ${missing.join(", ")}',
                ].where((v) => v.isNotEmpty).join('\n'),
              ),
            ),
          );
    if (!mounted) return;
    if (action != 'start') {
      if (action != null) {
        if (guideStep != null) {
          showJobStep(switch (action) {
            'resources' => 1,
            'job' => 2,
            _ => 3,
          });
          return;
        }
        if (action == 'settings') {
          settingsController.expand();
        }
        final target = sections[action]?.currentContext;
        if (target != null && target.mounted) {
          await Scrollable.ensureVisible(
            target,
            alignment: 0,
            duration: const Duration(milliseconds: 220),
          );
        }
      }
      return;
    }
    if (!mounted || !checkAccess()) return;
    if (!await validateStorage(files) || !mounted) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      if (!widget.api.demo && m['version'] != null) {
        final latest = await widget.api.request(
          'hpc/apps/byNameAndVersion',
          project: widget.project,
          query: {'appName': m['name'], 'appVersion': m['version']},
        );
        final inv = latest['invocation'];
        if (latest['metadata']?['name'] != m['name'] ||
            latest['metadata']?['version'] != m['version'] ||
            inv?['tool']?['tool']?['description']?['backend'] == 'UCX' ||
            (app?['invocation']?['parameters'] != null &&
                !const DeepCollectionEquality().equals(
                  inv?['parameters'],
                  app?['invocation']?['parameters'],
                ))) {
          throw Problem(
            'Application controls changed. Reopen this application before launching.',
          );
        }
      }
      if (!mounted || !checkAccess()) return;
      if (!widget.api.demo) {
        final fresh = await usableMachines();
        if (!mounted || !checkAccess()) return;
        final match = refreshSelection(fresh);
        if (match == null) {
          throw Problem(
            'This machine is no longer available. Choose another machine.',
          );
        }
        if (!sameLaunchTerms(p, match)) {
          await loadBalances();
          throw Problem(
            'Machine specifications or pricing changed. Review the updated estimate.',
          );
        }
      }
      await _validateBindings(widget.api, widget.project, options, p, values);
      if (archive != null) {
        await archive.checkDestination(
          widget.api,
          widget.project,
          archiveActive,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'No job submitted. ${message(e)}';
        });
      }
      return;
    }
    if (!mounted || !checkAccess()) return;
    if (widget.api.closed) {
      setState(() => busy = false);
      return;
    }
    widget.proposal?.state = 'submitting';
    rejected = null;
    sending = true;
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
        if (openedFile.isNotEmpty) 'openedFile': openedFile,
        'replicas': nodes,
        'sshEnabled': ssh,
        'parameters': values,
        'resources': attachments,
        'timeAllocation': {'hours': h, 'minutes': min, 'seconds': sec},
      };
      final owner = widget.api.user;
      Future<Json> dispatch(Json request) => delivery.send(
        () => widget.api.bulk('jobs', widget.project, request),
        valid: () =>
            mounted &&
            !widget.api.closed &&
            widget.api.user == owner &&
            allowed,
        rejected: (e) => e is DuplicateJob || e is RejectedJob,
      );
      Json result;
      try {
        result = await dispatch(item);
      } on DuplicateJob {
        sending = false;
        if (!mounted) return;
        if (automatic) {
          widget.proposal!.state = "failed";
          Navigator.pop(context);
          return;
        }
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
        sending = true;
        setState(() => busy = true);
        result = await dispatch({...item, 'allowDuplicateJob': true});
      }
      if (result['id'] is! String || (result['id'] as String).trim().isEmpty) {
        throw Problem('No job ID returned.');
      }
      if (mounted) setState(() => accepted = true);
      if (saved) await persist(null);
      if (mounted && widget.proposal == null) await receipt(result['id']);
      if (mounted) Navigator.pop(context, result['id']);
    } on DeliveryBlocked catch (e) {
      if (!mounted) return;
      widget.proposal?.state = 'failed';
      if (automatic) {
        Navigator.pop(context);
        return;
      }
      setState(() {
        sending = false;
        busy = false;
        error = e.text;
      });
    } on RejectedJob catch (e) {
      if (!mounted) return;
      widget.proposal?.state = 'failed';
      if (automatic) {
        Navigator.pop(context);
        return;
      }
      setState(() {
        sending = false;
        busy = false;
        rejected = e.text;
        error = e.text;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          sending = false;
          widget.proposal?.state = 'outcome_unknown';
          invalid = true;
          uncertain = true;
          error = '${message(e)} Check Jobs before retrying.';
          busy = false;
        });
      }
    }
  }

  Future<void> receipt(String id) async {
    final view = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        content: _SubmissionReceipt(
          _Outcome.confirmed,
          '${widget.title} · $name · #$id',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Return to jobs'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('View job'),
          ),
        ],
      ),
    );
    if (view != true || !mounted) return;
    try {
      final job = await widget.api.request(
        'jobs/retrieve',
        project: widget.project,
        query: {
          'id': id,
          'includeApplication': 'true',
          'includeUpdates': 'true',
          'includeProduct': 'true',
        },
      );
      if (job['id'] != id) throw Problem('Job unavailable');
      if (mounted) {
        await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) => JobView(
              widget.api,
              widget.project,
              job,
              JobConnections(job, const []),
              widget.title,
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        notice(context, 'Submitted #$id. Refresh Jobs to see details.');
      }
    }
  }

  Future<void> checkJobs() async {
    setState(() => busy = true);
    try {
      final data = await widget.api.request(
        'jobs/browse',
        project: widget.project,
        query: {'itemsPerPage': '25'},
      );
      final jobs = rows(data['items']);
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            scrollable: true,
            title: Text('Recent jobs · ${widget.title}'),
            content: SelectableText(
              [
                'Look for $name. A missing job does not rule out a delayed submission.',
                for (final j in jobs)
                  '#${j["id"]} · ${j["specification"]?["name"] ?? ""} · ${j["status"]?["state"] ?? ""}',
              ].join('\n'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) notice(context, message(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  final settingsController = ExpansibleController();
  @override
  void dispose() {
    settingsController.dispose();
    super.dispose();
  }

  final sections = {
    for (final id in ['resources', 'job', 'settings']) id: GlobalKey(),
  };
  List<Allocation> balances = [];
  List<String> recent = [];
  Future<void> loadBalances() async {
    try {
      final wallets = await widget.api.list(
        'accounting/v2/browseWallets',
        project: widget.project,
      );
      final items = wallets.map(Allocation.from).toList();
      if (mounted) setState(() => balances = items);
    } catch (_) {
      /* Optional when the account cannot read wallets. */
    }
  }

  Future<void> loadRecent() async {
    try {
      final page = await widget.api.request(
        'jobs/browse',
        project: widget.project,
        query: const {'itemsPerPage': '30'},
      );
      final names = <String>{};
      for (final job in rows(page['items'])) {
        final ref = job['specification']?['application'];
        if (ref?['name'] is String) {
          names.add(
            [ref['name'], if (ref['version'] != null) ref['version']].join(':'),
          );
        }
      }
      if (mounted) setState(() => recent = names.take(5).toList());
    } catch (_) {
      /* App search remains available without job history access. */
    }
  }

  String get origin => cloning
      ? '${widget.rerun ? "Rerun" : "Clone"} of job ${widget.sourceId}'
      : '';
  String get durationLabel => '${hours}h ${minutes}m ${seconds}s';
  int? get runtimeSeconds {
    final h = int.tryParse(hours),
        m = int.tryParse(minutes),
        s = int.tryParse(seconds);
    if (h == null ||
        m == null ||
        s == null ||
        h < 0 ||
        m < 0 ||
        s < 0 ||
        m >= 60 ||
        s >= 60 ||
        h + m + s == 0) {
      return null;
    }
    return h * 3600 + m * 60 + s;
  }

  String impact(Json p) {
    final n = int.tryParse(replicas), time = runtimeSeconds;
    if (n == null || n < 1 || time == null) return 'Check nodes and duration.';
    final key = machineKey(p);
    final wallet = balances
        .where((a) => a.provider == key.$1 && a.name == key.$2)
        .firstOrNull;
    return launchImpact(p, n, time, wallet);
  }

  Future<void> changeVersion() async {
    final id = app!['metadata']['name'];
    final previous = app!['metadata']['version'];
    var version = '';
    final versions =
        (app!['versions'] as List?)
            ?.whereType<String>()
            .where((s) => s != previous)
            .toSet() ??
        <String>{};
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Change $id version'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Changing version reloads app settings. Your machine, time, job name, SSH and mounts stay in the draft.',
              ),
              for (final v in versions)
                ListTile(title: Text(v), onTap: () => Navigator.pop(c, v)),
              const SizedBox(height: 12),
              TextField(
                autofocus: versions.isEmpty,
                decoration: const InputDecoration(labelText: 'Exact version'),
                onChanged: (v) => version = v.trim(),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, version),
            child: const Text('Use version'),
          ),
        ],
      ),
    );
    if (!mounted || choice == null || choice.isEmpty || choice == previous) {
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final next = (await catalogMatches(
        widget.api,
        widget.project,
        '$id:$choice',
      )).single;
      final settings = JobOptions()
        ..resources.addAll(options.resources)
        ..createdResources.addAll(options.createdResources);
      await settings.load(widget.api, widget.project, next);
      if (mounted) {
        setState(() {
          options = settings;
          app = next;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = message(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> changeApp() async {
    if (!await confirm(
          context,
          'Change application?',
          'This discards the current draft. To keep the machine and access settings, use Change version instead.',
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      if (guideStep != null) guideStep = 1;
      query = app!['metadata']['name'];
      app = null;
      product = null;
      apps = [];
      products = [];
      options = JobOptions();
      error = '';
      name = '';
      host = '';
      ssh = false;
      hours = '1';
      minutes = '0';
      seconds = '0';
      replicas = '1';
    });
  }

  void updateEditor(VoidCallback change) => setState(change);
  @override
  Widget build(BuildContext context) {
    if (widget.proposal?.automatic == true &&
        widget.proposal!.state != 'outcome_unknown') {
      return const PopScope(
        canPop: false,
        child: Scaffold(body: Center(child: Text('MCP · Preparing job…'))),
      );
    }
    if (accepted) {
      return const PopScope(
        canPop: false,
        child: Scaffold(body: Center(child: Icon(Icons.check_circle))),
      );
    }
    if (sending) {
      return PopScope(
        canPop: false,
        child: Scaffold(
          body: SafeArea(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Submitting ${name.isEmpty ? app!["metadata"]["name"] : name} · ${widget.title}',
                  ),
                  const LinearProgressIndicator(),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return PopScope(
      canPop: widget.proposal != null || invalid || app == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy) leaveEditor();
      },
      child: editorPage(),
    );
  }

  Widget editorPage() {
    final p = product;
    final n = int.tryParse(replicas) ?? 0;
    final configured = app != null && !invalid && !preparing;
    final feedback = error.isNotEmpty
        ? error
        : n < 1
        ? 'Enter at least one node.'
        : runtimeSeconds == null
        ? 'Enter a positive duration with minutes and seconds between 0 and 59.'
        : '';
    return Scaffold(
      appBar: _launchBar(
        widget.rerun
            ? 'Review past job'
            : cloning
            ? 'Clone job'
            : configured
            ? 'Configure job'
            : 'Choose an app',
        widget.title,
        configured || cloning ? 1 : 0,
      ),
      bottomNavigationBar: !configured || providerForm
          ? null
          : _launchFooter(
              feedback.isNotEmpty
                  ? feedback
                  : p == null
                  ? 'Choose a machine'
                  : '${p["name"]} · $replicas node(s) · $durationLabel',
              guideStep != null
                  ? guidedActions(
                      !busy && p != null && n > 0 && runtimeSeconds != null,
                    )
                  : FilledButton(
                      onPressed:
                          busy || p == null || n < 1 || runtimeSeconds == null
                          ? null
                          : submit,
                      child: const Text('Review launch'),
                    ),
              warning: feedback.isNotEmpty,
            ),
      body: preparing
          ? const Center(child: CircularProgressIndicator())
          : invalid
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(error),
                      if (draftError != null)
                        SettingNotice(
                          'Draft not saved · $draftError',
                          warning: true,
                        ),
                      if (uncertain) ...[
                        _SubmissionReceipt(
                          _Outcome.unknown,
                          '${widget.title} · $name',
                          action: FilledButton(
                            onPressed: busy ? null : checkJobs,
                            child: const Text('Check Jobs'),
                          ),
                        ),
                        if (widget.proposal == null && store != null)
                          OutlinedButton(
                            onPressed: busy
                                ? null
                                : () async {
                                    setState(() => busy = true);
                                    final ok = await persist({
                                      ...?snapshot(),
                                      'unconfirmed': true,
                                    });
                                    if (mounted) {
                                      setState(() => busy = false);
                                      if (ok) {
                                        notice(
                                          context,
                                          'Settings saved. Check Jobs before submitting again.',
                                        );
                                      }
                                    }
                                  },
                            child: const Text('Save settings as draft'),
                          ),
                        TextButton(
                          onPressed: busy ? null : () => Navigator.pop(context),
                          child: const Text('Close'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            )
          : AbsorbPointer(
              absorbing: busy,
              child: KeyedSubtree(
                key: ObjectKey(options),
                child: _launchBody(
                  [
                    _PendingDelivery(
                      delivery,
                      widget.api,
                      widget.project,
                      widget.title,
                      grant: false,
                    ),
                    if (draftError != null)
                      draftStatus(busy: busy, automatic: false),
                    if (!cloning && widget.proposal == null && !providerForm)
                      _MoreTools(
                        widget.detail,
                        extraTools,
                        () => setState(() => extraTools = !extraTools),
                        app == null
                            ? 'Saved settings'
                            : 'Provider connections and modules',
                        app == null ? 'Parameter files' : 'Workflows and JSON',
                      ),
                    if (widget.proposal != null)
                      _launchNote(
                        'Agent request ${widget.proposal!.arguments["requestId"]} · Check hardware, scripts and shared files. Back cancels the request.',
                      ),
                    if (cloning) ...[
                      _launchNote(
                        '$origin · New job, no runtime state copied. Shared files reference their original paths.',
                      ),
                      if (draft != null && draft!.omitted.isNotEmpty)
                        _launchNote(
                          'Excluded bindings: ${draft!.omitted.join(", ")}. Review required resources before launch.',
                          warning: true,
                        ),
                      if (!busy && app == null)
                        OutlinedButton(
                          onPressed: loadSource,
                          child: const Text('Retry source lookup'),
                        ),
                    ],
                    if (busy && ModalRoute.isCurrentOf(context) == true)
                      const LinearProgressIndicator(),
                    if (rejected != null && error == rejected)
                      _SubmissionReceipt(
                        _Outcome.rejected,
                        '${widget.title} · $name',
                        note: rejected,
                      ),
                    if (error.isNotEmpty && app == null)
                      _launchNote(error, warning: true),
                    if (draftError != null)
                      draftStatus(busy: busy, automatic: false),
                    if (!cloning && widget.proposal == null && !providerForm)
                      if (guideStep == null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            onPressed: busy ? null : () => showJobStep(1),
                            icon: const Icon(Icons.auto_awesome_outlined),
                            label: const Text('Guided launch'),
                          ),
                        )
                      else
                        _FlowHeading(
                          configured ? guideStep! : 0,
                          _jobSteps,
                          switch (configured ? guideStep : 0) {
                            0 =>
                              '${widget.title} will pay for this run. Check the workspace before choosing an app.',
                            1 => 'Choose a machine, nodes and duration. Check the estimated usage against your quota.',
                            2 => 'Name the job and decide whether you need remote terminal access.',
                            _ => 'Attach only the folders the job needs. Check write access and required settings before review.',
                          },
                          exit: () => showJobStep(null),
                        ),
                    if (guideStep != null &&
                        app == null &&
                        widget.changeWorkspace != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: busy ? null : widget.changeWorkspace,
                          icon: const Icon(Icons.swap_horiz),
                          label: const Text('Change workspace'),
                        ),
                      ),
                    if (!cloning && app == null) ...discovery(),
                    if (providerForm)
                      providerFormNotice()
                    else if (app != null)
                      ...editor(),
                    if (guideStep == null &&
                        !providerForm &&
                        app != null &&
                        widget.proposal == null)
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: busy ? null : () => presets(true),
                            icon: const Icon(Icons.bookmark_add_outlined),
                            label: const Text("Save settings"),
                          ),
                          if (editorDetail.full)
                            OutlinedButton.icon(
                              onPressed: busy || product == null
                                  ? null
                                  : exportParameters,
                              icon: const Icon(Icons.file_download_outlined),
                              label: const Text("Export settings"),
                            ),
                        ],
                      ),
                  ],
                  scrollKey: ValueKey((configured, guideStep)),
                  summary: !configured
                      ? null
                      : _launchCard('Current request', [
                          Text(widget.title, style: strong),
                          Text(appLabel),
                          const Divider(),
                          if (p != null) ...[
                            Text(_productLabel(p)),
                            if (n > 0) Text(hardware(p, n)),
                            _launchNote(impact(p)),
                          ] else
                            const Text('Choose a machine'),
                          Text('$replicas node(s) · $durationLabel'),
                          Text('SSH ${ssh ? "on" : "off"}'),
                        ]),
                ),
              ),
            ),
    );
  }
}
