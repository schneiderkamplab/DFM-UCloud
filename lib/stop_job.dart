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
  bool busy = false;
  String? error;

  Future<_Target> retrieve() async {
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
        !const ['IN_QUEUE', 'RUNNING'].contains(state) ||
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
          error = sent
              ? 'Stop outcome unknown. Check the job before trying again.'
              : 'Job or access changed. Refresh and review again. Nothing was sent.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_Target>(
    future: initial,
    builder: (context, snapshot) {
      final target = snapshot.data;
      final queued = target?.state == 'IN_QUEUE';
      return PopScope(
        canPop: !busy,
        child: AlertDialog(
          scrollable: true,
          title: Text(
            widget.request == null ? 'Review stop' : 'Agent stop request',
          ),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.workspace),
              SelectableText('Job ${widget.id}', style: strong),
              if (snapshot.hasError)
                const Text(
                  'Cannot verify an active job in this workspace. Nothing was sent.',
                )
              else if (target == null)
                const LinearProgressIndicator()
              else ...[
                Text(
                  '${target.name} · ${target.creator} · ${queued ? "Queued" : "Running"}',
                ),
                const SizedBox(height: 12),
                Text(
                  widget.api.demo
                      ? 'Demo only. Removes this job from the preview.'
                      : queued
                      ? 'Cancel this queued job? If it starts during cancellation it may be terminated.'
                      : 'Stop this running job? Unsaved work may be lost. This cannot be undone.',
                ),
              ],
              if (error != null)
                Text(error!, style: const TextStyle(color: amber)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(context),
              child: Text(
                error != null || snapshot.hasError ? 'Close' : 'Keep job',
              ),
            ),
            if (target != null && error == null)
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: busy ? null : () => submit(target),
                child: Text(
                  busy
                      ? 'Submitting…'
                      : queued
                      ? 'Confirm cancellation'
                      : 'Confirm stop',
                ),
              ),
          ],
        ),
      );
    },
  );
}
