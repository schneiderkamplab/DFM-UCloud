part of 'main.dart';

Future<void> _checkGrantRole(Cloud api, String? project) async {
  if (project == null) return;
  final data = await api.request(
    'projects/v2/retrieve',
    project: project,
    query: {'id': project},
  );
  if (!['PI', 'ADMIN'].contains(data['status']?['myRole'])) {
    throw Problem('Project administrator or PI access is required.');
  }
}

Future<List<_GrantGiver>> _grantOptions(
  Cloud api,
  String? project, {
  bool agent = false,
  String? newProject,
}) async {
  if (agent) await _checkGrantRole(api, project);
  final result = await api.request(
    'grants/v2/retrieveGrantGivers',
    project: project,
    body: newProject != null
        ? {'type': 'NewProject', 'title': newProject}
        : project == null
        ? {'type': 'PersonalWorkspace'}
        : {'type': 'ExistingProject', 'id': project},
  );

  if (result['grantGivers'] is! List) throw const FormatException();
  return rows(result['grantGivers'])
      .map(
        (v) => _GrantGiver.from(
          v,
          project == null,
          newProject: newProject != null,
        ),
      )
      .where((g) => g.categories.isNotEmpty)
      .toList();
}

class GrantApplication extends StatefulWidget {
  final Cloud api;
  final JobRequest? proposal;
  final bool guided;
  final ValueChanged<Json>? onPreview;
  final Json? revision, renewal;
  final String? project, newProject;
  final String title;
  final bool Function() current;
  const GrantApplication(
    this.api,
    this.project,
    this.title,
    this.current, {
    this.proposal,
    this.guided = false,
    this.newProject,
    this.revision,
    this.renewal,
    this.onPreview,
    super.key,
  });
  @override
  State<GrantApplication> createState() => _GrantApplicationState();
}

class _GrantApplicationState extends State<GrantApplication>
    with _DraftEditor<GrantApplication> {
  @override
  Json snapshot() => {
    'name': 'Resource application',
    'start': start.toIso8601String(),
    'end': end.toIso8601String(),
    'months': months,
    'forms': [
      for (final g in givers ?? <_GrantGiver>[])
        if (g.selected || g.answers.isNotEmpty || g.amounts.isNotEmpty)
          {
            'id': g.id,
            'revision': g.revision,
            'selected': g.selected,
            'answers': {for (final e in g.answers.entries) '${e.key}': e.value},
            'amounts': {
              for (final e in g.amounts.entries)
                g.resourceKey(g.categories[e.key]): e.value,
            },
          },
    ],
  };
  @override
  Future<void> restoreDraft(Json data) async {
    final forms = rows(data['forms']);
    for (final f in forms) {
      final g = givers!.singleWhere(
        (v) => v.id == f['id'] && v.revision == f['revision'],
      );
      if (!(f['amounts'] as Json).keys.every(
        (k) => g.categories.any((c) => g.resourceKey(c) == k),
      )) {
        throw const FormatException();
      }
    }
    for (final f in forms) {
      final g = givers!.singleWhere((v) => v.id == f['id']);
      g.apply(f);
      g.selected = f['selected'];
    }
    start = DateTime.parse(data['start']);
    end = DateTime.parse(data['end']);
    months = data['months'];
  }

  bool get assistantDraft => widget.proposal?.tool == AgentProjects.draft;
  // Capture what the user actually reviewed. Never put edited answers into MCP history.
  void preview() {
    widget.onPreview?.call({
      'start': start.toIso8601String(),
      'end': end.toIso8601String(),
      'forms': [
        for (final g in givers!)
          if (g.selected)
            {
              'title': g.title,
              'resources': [
                for (final e in g.amounts.entries)
                  if (e.value.trim().isNotEmpty)
                    {
                      'name': g.resourceKey(g.categories[e.key]),
                      'amount': e.value,
                      'unit': AccountingScale.from(g.categories[e.key]).label,
                    },
              ],
              'answers': [
                for (final (i, f) in g.fields.indexed)
                  {
                    'title': f['title'] ?? 'Question ${i + 1}',
                    'answer': g.answers[i] ?? '',
                  },
              ],
            },
      ],
    });
  }

  Future<void> saveProposal() async {
    if (!assistantDraft || busy || !allowed) return;
    setState(() => busy = true);
    try {
      final target = _EditorDraft(widget.api, widget.project, 'Grant');
      final previous = await target.read();
      if (!mounted || !allowed) return;
      if (previous != null &&
          !await confirm(
            context,
            'Replace saved application draft?',
            'This replaces the local draft for ${widget.title}. Nothing is sent to UCloud.',
          )) {
        return;
      }
      if (!mounted || !allowed) return;
      await target.write(snapshot());
      widget.proposal!.state = 'saved locally';
      preview();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is Problem ? e.text : 'Could not save this draft.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  final form = GlobalKey<FormState>();
  late final account = widget.api.user;
  late final now = DateTime.now().toUtc();
  late DateTime start = DateTime.utc(now.year, now.month),
      end = DateTime.utc(now.year, now.month + 3, 0);
  List<_GrantGiver>? givers;
  final anchors = List.generate(3, (_) => GlobalKey());
  final collapsed = <String>{};
  int? months = 3;
  bool busy = false;
  void edit(VoidCallback update) {
    setState(() {
      error = null;
      update();
      autosave();
    });
  }

  late final delivery = _delivery(widget.api, widget.project, grant: true);
  String? error, receipt;
  Json? submittedDocument;
  String? receiptId;
  bool rejected = false;
  bool get allowed =>
      widget.current() && widget.api.user == account && !widget.api.closed;
  String date(DateTime d) =>
      MaterialLocalizations.of(context).formatShortDate(d);

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (!allowed) throw Problem('Workspace access changed.');
      final options = await _grantOptions(
        widget.api,
        widget.project,
        agent: widget.proposal != null,
        newProject: widget.newProject,
      );
      if (!mounted) return;
      final proposal = widget.proposal;
      if (proposal != null) {
        final args = proposal.arguments;
        final giver = options.singleWhere(
          (g) => g.id == args['giverId'] && g.revision == args['revision'],
        );
        giver.apply(args);
        months = args['months'];
        if (args['start'] != null) {
          start = DateTime.parse(args['start']).toUtc();
        }
        end = _periodEnd(start, months!);
      }
      final basis = widget.renewal;
      if (basis != null) {
        for (final group
            in basis['groups'] == null ? [basis] : rows(basis['groups'])) {
          final g = options.singleWhere(
            (g) =>
                g.id == group['giver']['giverId'] &&
                g.revision == group['giver']['revision'],
          );
          g.apply({
            'answers': <String, dynamic>{},
            'amounts': group['amounts'],
          });
        }
        months = basis['months'];
        start = DateTime.parse(basis['start']).toUtc();
        end = _periodEnd(start, months!);
      }
      if (widget.revision != null) {
        await checkRevision();
        if (!mounted) return;
        importRevision(options);
      }
      givers = options;
      if (proposal == null) {
        setState(() => busy = false);
        await offer(
          widget.api,
          widget.project,
          widget.title,
          basis != null
              ? basis['sourceId'] == null
                    ? 'Renewal'
                    : 'Renewal ${basis["sourceId"]} ${jsonEncode(basis["periods"])}'
              : widget.revision != null
              ? 'Revision ${widget.revision!["id"]} · ${widget.revision!["currentRevision"]["revisionNumber"]}'
              : widget.newProject == null
              ? 'Grant'
              : 'New project ${widget.newProject}',
        );
      }
    } catch (e) {
      error = e is Problem
          ? e.text
          : 'Could not load grant forms for this workspace.';
    } finally {
      if (mounted) setState(() => busy = false);
      if (mounted && (!assistantDraft && widget.proposal?.automatic == true)) {
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
          if (givers != null) await review();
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

  Future<void> changePeriod() async {
    final selected = await showDateRangePicker(
      context: context,
      firstDate: start.isBefore(DateTime.utc(now.year, now.month))
          ? DateTime(start.year, start.month, start.day)
          : DateTime(now.year, now.month),
      lastDate: DateTime(9999, 12, 31),
      initialDateRange: DateTimeRange(start: start, end: end),
      helpText: 'Allocation period (UTC)',
    );
    if (!mounted || selected == null) return;
    DateTime utc(DateTime d) => DateTime.utc(d.year, d.month, d.day);
    edit(() {
      months = null;
      start = utc(selected.start);
      end = utc(selected.end);
    });
  }

  final periodKey = GlobalKey();
  void warn(String text, [GlobalKey? anchor]) {
    setState(() {
      error = text;
      if (step != null && anchor != null) step = 2;
    });
    if (anchor != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final field = anchor.currentContext;
        if (field != null) {
          Scrollable.ensureVisible(
            field,
            alignment: .3,
            duration: const Duration(milliseconds: 200),
          );
        }
      });
    }
  }

  late int? step = widget.guided ? 1 : null;
  void jump(int? value) {
    FocusScope.of(context).unfocus();
    setState(() {
      step = value;
      error = null;
    });
  }

  (Json, List<Json>)? validateResources(List<_GrantGiver> chosen) {
    for (final g in chosen) {
      final max = termsFor(g).maxMonths;
      if (max != null && end.isAfter(_periodEnd(start, max))) {
        warn('Choose at most $max months for this request.', periodKey);
        return null;
      }
    }
    final period = {
      'start': start.millisecondsSinceEpoch,
      'end': end.add(const Duration(days: 1)).millisecondsSinceEpoch - 1,
    };
    if (period['end']! < DateTime.now().millisecondsSinceEpoch) {
      warn('Choose a period ending today or later.', periodKey);
      return null;
    }
    final requests = <Json>[];
    for (final g in chosen) {
      try {
        requests.addAll(g.requests(period));
      } on Problem catch (e) {
        final i = g.invalidAmount;
        if (i != null) collapsed.remove(g.categories[i]['provider']);
        warn(e.text, i == null ? anchors[1] : g.amountKey(i));
        return null;
      }
    }
    return (period, requests);
  }

  Future<void> review() async {
    if (busy || receipt != null) return;
    FocusScope.of(context).unfocus();
    final invalid = form.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      Scrollable.ensureVisible(invalid.first.context, alignment: .35);
      warn('Complete the required questions.');
      return;
    }
    final chosen = givers!.where((g) => g.selected).toList();
    if (chosen.isEmpty) {
      warn('Choose a grant giver.');
      return;
    }
    final validated = validateResources(chosen);
    if (validated == null) return;
    final (period, requests) = validated;
    final project = widget.project;
    final original = widget.revision;
    final doc = original?['currentRevision']?['document'];
    final comment = original == null
        ? 'Submitted the application'
        : await _input(
            context,
            'Describe changes',
            'Revision comment',
            lines: 3,
            action: 'Review',
          );
    if (comment == null || !mounted) return;
    final body = <String, dynamic>{
      'applicationId': ?original?['id'],
      'comment': comment,
      'revision': {
        if (doc != null) ...(doc as Json),
        'recipient': widget.newProject != null
            ? {'type': 'newProject', 'title': widget.newProject}
            : project == null
            ? {'type': 'personalWorkspace', 'username': account}
            : {'type': 'existingProject', 'id': project},
        'referenceIds': doc?['referenceIds'],
        'revisionComment': original == null ? null : comment,
        'parentProjectId': doc?['parentProjectId'] ?? chosen.first.id,
        'allocationPeriod': period,
        'allocationRequests': requests,
        'form': {
          if (doc != null) ...(doc['form'] as Json),
          'type': 'structured',
          'text': doc?['form']?['text'] ?? '',
          'subAllocator': false,
          'answerForms': [for (final g in chosen) g.form],
        },
      },
    };
    final confirmed =
        (!assistantDraft && widget.proposal?.automatic == true) ||
        await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                scrollable: true,
                title: const Text('Review grant application'),
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${widget.title} · $account', style: strong),
                    if (original != null)
                      Text('Revise #${original["id"]} · $comment'),
                    if (project != null) Text(project, style: small),
                    Text('${date(start)} – ${date(end)} (UTC)'),
                    for (final g in chosen) ...[
                      const Divider(),
                      Text(g.title, style: strong),
                      if (termsFor(g).notice.isNotEmpty)
                        Text(termsFor(g).notice),
                      for (final r in requests.where(
                        (r) => r['grantGiver'] == g.id,
                      ))
                        Text(requestSummary(g, r)),
                      for (final (i, f) in g.fields.indexed) ...[
                        const SizedBox(height: 8),
                        Text(f['title'], style: strong),
                        Text(g.answers[i] ?? '—'),
                      ],
                    ],
                    const Divider(),
                    Text(
                      widget.api.demo
                          ? 'Demo only. No application will be sent.'
                          : 'Submitting sends your answers and resource requests to UCloud for review.',
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Back to edit'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: Text(
                      widget.api.demo
                          ? 'Simulate submission'
                          : 'Submit application',
                    ),
                  ),
                ],
              ),
            ) ==
            true;
    if (!mounted || confirmed != true || busy) return;
    if (!allowed) {
      setState(() => error = 'Workspace access changed. Reopen Allocations.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (project != null) {
        try {
          await _checkGrantRole(widget.api, project);
        } catch (_) {
          error = 'Project access could not be verified. No application sent.';
          return;
        }
        if (!mounted || !allowed || ModalRoute.of(context)?.isCurrent != true) {
          error = 'Access ended. No application sent.';
          return;
        }
      }
      if (original != null) {
        try {
          await checkRevision();
        } catch (_) {
          error = 'Could not verify the current revision. Nothing sent. Reopen this application.';
          return;
        }
        if (!mounted || !allowed || ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
      }
      rejected = false;
      submittedDocument = jsonDecode(jsonEncode(body['revision'])) as Json;
      widget.proposal?.state = 'submitting';
      final result = await delivery.send(
        () => widget.api.request(
          'grants/v2/submitRevision',
          project: project,
          body: body,
        ),
        valid: () =>
            mounted && allowed && ModalRoute.of(context)?.isCurrent == true,
        rejected: (e) => e is Problem && e is! TemporaryFailure,
      );
      final id = result['id'];
      if (id is! String || id.trim().isEmpty) throw const FormatException();
      if (widget.proposal != null) {
        preview();
        if (mounted) Navigator.pop(context, id);
        return;
      }
      receiptId = id;
      if (store != null) await persist(null);
      receipt = widget.api.demo
          ? 'Demo complete · No application sent'
          : 'Application submitted · #$id';
    } catch (e) {
      if (e is DeliveryBlocked) {
        widget.proposal?.state = 'failed';
        rejected = true;
        error = e.text;
        if (mounted && widget.proposal?.automatic == true) {
          Navigator.pop(context);
        }
      } else if (widget.proposal != null) {
        widget.proposal!.state = 'outcome_unknown';
        receipt =
            'Submission unconfirmed. Check sent applications before retrying.';
      } else if (e is Problem && e is! TemporaryFailure) {
        rejected = true;
        error = e.text;
      } else {
        receipt = 'Submission unconfirmed. Check your sent grant applications in UCloud before trying again.';
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String requestSummary(_GrantGiver g, Json r) {
    final category = g.categories.firstWhere(
      (c) => c['provider'] == r['provider'] && c['name'] == r['category'],
    );
    final scale = AccountingScale.from(category);
    final amount = (r['balanceRequested'] as int) * scale.factor;
    return "${r['category']} · ${r['provider']} · ${amount == amount.roundToDouble() ? amount.toInt() : amount} ${scale.label}";
  }

  _GrantTerms termsFor(_GrantGiver g) => _GrantTerms.forRequest(g, {
    for (final e in g.amounts.entries)
      g.resourceKey(g.categories[e.key]):
          num.tryParse(e.value.replaceAll(',', '.')) ?? 0,
  });

  Widget get periodCard => panel(
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${widget.title} · $account', style: strong),
          const Divider(),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            children: [
              Text('Allocation period', style: strong),
              DropdownButtonHideUnderline(
                child: DropdownButton<int>(
                  value: months ?? 0,
                  style: strong.copyWith(color: blue),
                  items: [
                    for (final n in <int>{1, 3, 6, 12, 24, ?months, 0})
                      DropdownMenuItem(
                        value: n,
                        child: Text(
                          n == 0
                              ? 'Custom dates'
                              : n == 1
                              ? '1 month'
                              : '$n months',
                        ),
                      ),
                  ],
                  onChanged: (n) {
                    if (n == null) return;
                    if (n == 0) {
                      changePeriod();
                      return;
                    }
                    edit(() {
                      months = n;
                      end = _periodEnd(start, n);
                    });
                  },
                ),
              ),
            ],
          ),
          InkWell(
            onTap: changePeriod,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${date(start)} – ${date(end)} (UTC)',
                      style: small,
                    ),
                  ),
                  Icon(Icons.edit_calendar_outlined, size: 18, color: blue),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget footer(List<_GrantGiver> chosen) {
    int requests = 0, missing = 0;
    for (final g in chosen) {
      requests += g.amounts.values.where((v) => v.trim().isNotEmpty).length;
      for (final (i, f) in g.fields.indexed) {
        if (f['optional'] != true && (g.answers[i] ?? '').trim().isEmpty) {
          missing++;
        }
      }
    }
    return Material(
      color: surfaceCard,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (step == null &&
                chosen.isNotEmpty &&
                MediaQuery.viewInsetsOf(context).bottom == 0)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (i, label) in [
                      'Providers',
                      'Resources',
                      'Questions',
                    ].indexed)
                      TextButton(
                        onPressed: () {
                          final where = anchors[i].currentContext;
                          if (where != null) {
                            Scrollable.ensureVisible(
                              where,
                              alignment: 0,
                              duration: const Duration(milliseconds: 200),
                            );
                          }
                        },
                        child: Text(label),
                      ),
                    Text(
                      '${chosen.fold<int>(0, (n, g) => n + g.fields.length)} questions · $missing required left',
                      style: small,
                    ),
                  ],
                ),
              ),
            if (store != null) draftStatus(busy: busy),
            if (error != null)
              if (rejected)
                _SubmissionReceipt(_Outcome.rejected, widget.title, note: error)
              else
                Text(error!, style: strong.copyWith(color: amber)),
            Text(
              chosen.isEmpty
                  ? 'Select a grant giver to see available resources.'
                  : '$requests resource${requests == 1 ? '' : 's'} · ${missing == 0 ? 'Required answers complete' : '$missing required answer${missing == 1 ? '' : 's'} left'}',
              style: small,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (assistantDraft)
                  OutlinedButton(
                    onPressed: busy || chosen.isEmpty || !allowed
                        ? null
                        : saveProposal,
                    child: const Text('Save local draft'),
                  ),
                if (step != null && step! > 1)
                  OutlinedButton(
                    onPressed: busy ? null : () => jump(step! - 1),
                    child: const Text('Back'),
                  ),
                if (step == 1 || step == 2)
                  FilledButton(
                    onPressed: busy || chosen.isEmpty || !allowed
                        ? null
                        : () {
                            if (step == 2 &&
                                validateResources(chosen) == null) {
                              return;
                            }
                            jump(step! + 1);
                          },
                    child: Text(step == 1 ? 'Set amounts' : 'Answer questions'),
                  )
                else
                  FilledButton(
                    onPressed: busy || chosen.isEmpty || !allowed
                        ? null
                        : review,
                    child: Text(busy ? 'Working…' : 'Review application'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop:
        !busy &&
        (receipt != null ||
            (widget.proposal != null
                ? widget.proposal!.automatic != true
                : !changed)),
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !busy && widget.proposal == null) leaveEditor();
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(
          widget.revision == null
              ? 'Apply for resources'
              : 'Revise application #${widget.revision!["id"]}',
        ),
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              children: [
                if (busy) const LinearProgressIndicator(),
                Expanded(
                  child: SingleChildScrollView(
                    key: ValueKey(step),
                    padding: const EdgeInsets.all(16),
                    child: Form(
                      key: form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (receipt == null)
                            _PendingDelivery(
                              delivery,
                              widget.api,
                              widget.project,
                              widget.title,
                              grant: true,
                            ),
                          if (receipt != null) ...[
                            _SubmissionReceipt(
                              receiptId == null
                                  ? _Outcome.unknown
                                  : _Outcome.confirmed,
                              widget.title,
                              note: receipt,
                              action: OutlinedButton.icon(
                                icon: const Icon(Icons.fact_check_outlined),
                                label: const Text('Check sent applications'),
                                onPressed: () => _checkApplications(
                                  context,
                                  widget.api,
                                  widget.project,
                                  widget.title,
                                  () => mounted && allowed,
                                  submittedDocument!,
                                  receiptId ?? widget.revision?['id'],
                                ),
                              ),
                            ),
                            if (submittedDocument case final Json document)
                              ExpansionTile(
                                title: Text(
                                  receiptId == null
                                      ? 'Requested application'
                                      : widget.api.demo
                                      ? 'Simulated application'
                                      : 'Submitted application',
                                ),
                                children: [
                                  for (final entry in grantDocumentFields(
                                    document,
                                  ).entries)
                                    ListTile(
                                      title: Text(entry.key),
                                      subtitle: SelectableText(entry.value),
                                    ),
                                ],
                              ),
                            if (!widget.api.demo)
                              OutlinedButton.icon(
                                onPressed: () async {
                                  try {
                                    await openWeb(
                                      '${widget.api.origin}/app/grants/outgoing',
                                    );
                                  } catch (e) {
                                    if (context.mounted) {
                                      notice(context, message(e));
                                    }
                                  }
                                },
                                icon: const Icon(Icons.open_in_new),
                                label: const Text(
                                  'Sent applications in UCloud',
                                ),
                              ),
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Done'),
                            ),
                          ] else if (givers == null) ...[
                            if (!busy) ...[
                              Text(error ?? 'Could not load grant givers.'),
                              TextButton(
                                onPressed: load,
                                child: const Text('Retry'),
                              ),
                            ],
                          ] else if (givers!.isEmpty)
                            const Text(
                              'No eligible grant givers offer resources for this workspace.',
                            )
                          else
                            AbsorbPointer(
                              absorbing: busy,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (step != null)
                                    _FlowHeading(
                                      step!,
                                      _grantSteps,
                                      '${widget.title} · ${switch (step) {
                                        1 => 'Select one or more eligible grant givers and check the conditions.',
                                        2 => 'Choose dates and request totals for each grant giver.',
                                        _ => 'Complete the required answers. You can still edit before submitting.',
                                      }}',
                                      exit: () => jump(null),
                                    ),
                                  if (widget.renewal != null)
                                    renewalSummary(widget.renewal!),
                                  if (widget.proposal != null)
                                    SettingNotice(
                                      assistantDraft
                                          ? widget
                                                        .proposal!
                                                        .arguments['start'] !=
                                                    null
                                                ? 'Renewal draft · Based on active quotas and expiry. Check dates, progress and provider requirements before submitting.'
                                                : 'Assistant draft · Save locally or review before submitting.'
                                          : 'Agent application · ${widget.proposal!.arguments["requestId"]}',
                                    ),
                                  for (final g in givers!.where(
                                    (g) => g.selected,
                                  ))
                                    if (termsFor(g).notice.isNotEmpty)
                                      SettingNotice(
                                        termsFor(g).notice,
                                        warning: true,
                                      ),
                                  if (step == null || step == 2)
                                    KeyedSubtree(
                                      key: periodKey,
                                      child: periodCard,
                                    ),
                                  _GrantInputs(
                                    givers!,
                                    collapsed,
                                    edit,
                                    anchors,
                                    step: step,
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (receipt == null && givers?.isNotEmpty == true)
                  footer(givers!.where((g) => g.selected).toList()),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
