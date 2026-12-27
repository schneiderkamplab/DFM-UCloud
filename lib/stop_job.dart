part of 'main.dart';

Future<String?> reviewStop(
  BuildContext context,
  Cloud api,
  String? project,
  String workspace,
  String id, {
  required bool Function() authorized,
  JobRequest? request,
}) => showDialog<String>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _StopReview(api, project, workspace, id, authorized, request),
);

class _StopReview extends StatefulWidget {
  final Cloud api;
  final String? project;
  final String workspace, id;
  final bool Function() authorized;
  final JobRequest? request;
  const _StopReview(
    this.api,
    this.project,
    this.workspace,
    this.id,
    this.authorized,
    this.request,
  );
  @override
  State<_StopReview> createState() => _StopReviewState();
}

typedef _Target = ({String name, String state, String creator});

class _StopReviewState extends State<_StopReview> {
  late final initial = retrieve();
  @override
  void initState() {
    super.initState();
    if (widget.request?.automatic == true) {
      initial.then(
        (target) {
          if (mounted) {
            submit(target);
          }
        },
        onError: (Object _) {
          if (mounted) {
            widget.request!.state = 'failed';
            Navigator.pop(context);
          }
        },
      );
    }
  }

  bool busy = false, uncertain = false;
  String? checked;
  String? error;

  Future<_Target> retrieve({bool active = true}) async {
    if (!widget.authorized()) throw StateError('Expired');
    final job = await widget.api.request(
      'jobs/retrieve',
      project: widget.project,
      query: {'id': widget.id},
    );
    final owner = job['owner'];
    final state = job['status']?['state'];
    if (job['id'] != widget.id ||
        owner is! Json ||
        (!widget.api.demo &&
            (!owner.containsKey('project') ||
                owner['project'] != widget.project)) ||
        (active && !const ['IN_QUEUE', 'RUNNING'].contains(state)) ||
        !widget.authorized()) {
      throw StateError('Target unavailable');
    }
    return (
      name: jobName(job),
      state: state as String,
      creator: owner['createdBy'] as String,
    );
  }

  Future<void> submit(_Target reviewed) async {
    if (busy) return;
    setState(() => busy = true);
    var sent = false;
    try {
      final fresh = await retrieve();
      if (!mounted) return;
      if (fresh != reviewed ||
          !widget.authorized() ||
          ModalRoute.of(context)?.isCurrent != true) {
        throw StateError('Review expired');
      }
      widget.request?.state = 'submitting';
      sent = true;
      final data = await widget.api.request(
        'jobs/terminate',
        project: widget.project,
        body: {
          'items': [
            {'id': widget.id},
          ],
        },
      );
      final responses = data['responses'];
      if (responses is! List ||
          responses.length != 1 ||
          !(responses.single == null ||
              responses.single is Json && (responses.single as Json).isEmpty)) {
        throw const FormatException();
      }
      if (mounted) Navigator.pop(context, widget.id);
    } catch (_) {
      widget.request?.state = sent ? 'outcome_unknown' : 'failed';
      if (mounted) {
        setState(() {
          busy = false;
          uncertain = sent;
          error = sent
              ? 'Stop outcome unknown. Check the job before trying again.'
              : 'Job or access changed. Refresh and review again. Nothing was sent.';
        });
      }
    }
  }

  Future<void> check() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final target = await retrieve(active: false);
      if (mounted) {
        setState(() => checked = 'Current job state · ${target.state}');
      }
    } catch (_) {
      if (mounted) {
        setState(() => checked = 'Unable to verify this job. Check Jobs.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_Target>(
    future: initial,
    builder: (context, snapshot) {
      final t = snapshot.data;
      final queued = t?.state == 'IN_QUEUE', agent = widget.request != null;
      final id = widget.request?.arguments['requestId'];
      final verb = queued ? 'Cancel queued job' : 'Stop job';
      final failed = error != null || snapshot.hasError;
      return PopScope(
        canPop: !busy && (widget.request?.automatic != true || failed),
        child: AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.all(16),
          title: Text(
            agent
                ? 'Agent stop request'
                : t == null
                ? 'Review job'
                : queued
                ? 'Cancel this queued job?'
                : 'Stop this running job?',
          ),
          content: SizedBox(
            width: 390,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (agent)
                  SettingNotice(
                    'Agent access${id == null ? "" : " · Request $id"}',
                  ),
                if (snapshot.hasError)
                  const SettingNotice(
                    'Cannot verify an active job in this workspace. Nothing was sent.',
                    warning: true,
                  )
                else if (t == null)
                  const LinearProgressIndicator()
                else ...[
                  SettingsSection(t.name, [
                    SettingDetail('State', queued ? 'Queued' : 'Running'),
                    SettingDetail('Workspace', widget.workspace),
                    SelectableText('Job ${widget.id}', style: strong),
                    SettingDetail('Owner', t.creator),
                  ]),
                  if (!failed)
                    SettingNotice(
                      widget.api.demo
                          ? 'Demo only. Removes this job from the preview.'
                          : queued
                          ? 'This removes the job from the queue. If it starts during cancellation it may be terminated.'
                          : 'Unsaved work may be lost. Stopping this job cannot be undone.',
                      warning: true,
                    ),
                ],
                if (error != null) SettingNotice(error!, warning: true),
                if (checked != null) Text(checked!, style: strong),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(context),
              child: Text(
                failed
                    ? 'Close'
                    : agent
                    ? 'Decline'
                    : queued
                    ? 'Keep queued'
                    : 'Keep running',
              ),
            ),
            if (uncertain)
              OutlinedButton(
                onPressed: busy ? null : check,
                child: const Text('Check job'),
              ),
            if (t != null && !failed && widget.request?.automatic != true)
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: busy ? null : () => submit(t),
                child: Text(
                  busy
                      ? 'Submitting…'
                      : agent
                      ? (queued ? 'Approve cancellation' : 'Approve stop')
                      : verb,
                ),
              ),
          ],
        ),
      );
    },
  );
}
