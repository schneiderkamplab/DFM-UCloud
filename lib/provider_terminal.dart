part of 'main.dart';

bool _jobInterface(Json job, String capability) {
  final status = job['status'];
  final support = status?['resolvedSupport']?['support'];
  final type =
      status?['resolvedApplication']?['invocation']?['tool']?['tool']?['description']?['backend'];
  final key = switch (type) {
    'DOCKER' => 'docker',
    'NATIVE' => 'native',
    'VIRTUAL_MACHINE' => 'virtualMachine',
    _ => null,
  };
  return key != null && support?[key]?[capability] == true;
}

Future<void> _openInteractive(
  BuildContext context,
  Cloud api,
  String? project,
  String title,
  bool Function() active, {
  String? folder,
  String? job,
  int rank = 0,
  bool desktop = false,
  String? target,
}) async {
  final label = desktop ? 'Remote desktop' : 'Provider terminal';
  final account = api.user;
  final source =
      folder ?? 'Job #$job · Rank $rank${target == null ? "" : " · $target"}';
  bool valid() => active() && !api.closed && api.user == account;
  if (api.demo ||
      !valid() ||
      !await confirm(
        context,
        'Open $label?',
        '$title\n$source\n${folder != null ? "The provider may start a billable terminal job. Closing the terminal does not stop that job." : "This opens an interactive session on the provider."}',
      ) ||
      !context.mounted ||
      !valid()) {
    return;
  }
  await Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => _InteractiveView('$label · $source', valid, () async {
        if (!valid()) throw const FormatException();
        final reply = await api.bulk(
          folder == null
              ? 'jobs/interactiveSession'
              : 'jobs/openTerminalInFolder',
          project,
          folder == null
              ? {
                  'id': job,
                  'rank': rank,
                  'sessionType': desktop ? 'VNC' : 'SHELL',
                  'target': ?target,
                }
              : {'folder': folder},
        );
        if (!valid()) throw const FormatException();
        if (desktop) return ProviderDesktop(reply, job!, rank, valid);
        return ProviderTerminal(
          ProviderShell(reply, project, account, job: job, rank: rank),
          valid,
        );
      }),
    ),
  );
}

class _InteractiveView extends StatefulWidget {
  final String label;
  final bool Function() active;
  final Future<Widget> Function() open;
  const _InteractiveView(this.label, this.active, this.open);
  @override
  State<_InteractiveView> createState() => _InteractiveState();
}

class _InteractiveState extends State<_InteractiveView> {
  late final Future<Widget> view = widget.open();
  late final Timer monitor;
  @override
  void initState() {
    super.initState();
    monitor = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!widget.active()) {
        timer.cancel();
        if (mounted) setState(() {});
      }
    });
  }

  @override
  void dispose() {
    monitor.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.label)),
    body: SafeArea(
      child: !widget.active()
          ? const Center(child: Text('Session no longer available.'))
          : FutureBuilder<Widget>(
              future: view,
              builder: (_, snapshot) => snapshot.hasError
                  ? const Center(
                      child: Text(
                        'The provider could not open this session. Check the job and permissions before retrying.',
                      ),
                    )
                  : snapshot.data ??
                        const Center(child: CircularProgressIndicator()),
            ),
    ),
  );
}

class ProviderTerminal extends StatefulWidget {
  final ProviderShell shell;
  final bool Function() active;
  final Future<InteractiveWire> Function(Uri) connect;
  const ProviderTerminal(
    this.shell,
    this.active, {
    super.key,
    this.connect = connectInteractive,
  });
  @override
  State<ProviderTerminal> createState() => _ShellState();
}

class _ShellState extends State<ProviderTerminal> {
  final terminal = ShellTerminal();
  InteractiveWire? wire;
  StreamSubscription<dynamic>? subscription;
  bool ended = false, connected = false;
  int cols = 90, lines = 25;
  @override
  void initState() {
    super.initState();
    terminal.resize(cols, lines);
    open();
  }

  Future<void> open() async {
    try {
      final channel = await widget.connect(widget.shell.uri);
      if (!mounted || !widget.active()) {
        channel.close();
        return;
      }
      wire = channel;
      subscription = channel.events.listen(
        (raw) {
          try {
            if (!mounted || !widget.active()) {
              finish();
              return;
            }
            final output = widget.shell.output(raw);
            if (output != null) terminal.write(output);
          } catch (_) {
            finish();
          }
        },
        onDone: finish,
        onError: (_) => finish(),
      );
      await channel.send(widget.shell.initialize(cols, lines));
      if (!mounted || ended) return;
      terminal.onOutput = (s) => send({'type': 'input', 'data': s});
      setState(() => connected = true);
    } catch (_) {
      finish();
    }
  }

  Future<void> send(Json payload) async {
    if (!mounted || !connected || ended || !widget.active()) return;
    try {
      await wire?.send(widget.shell.frame(payload));
    } catch (_) {
      finish();
    }
  }

  void finish() {
    if (ended) return;
    ended = true;
    subscription?.cancel();
    wire?.close();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (!ended) {
      subscription?.cancel();
      wire?.close();
    }
    terminal.onOutput = null;
    terminal.modifiers.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (ended)
        const SettingNotice(
          'Provider terminal closed. No input will be replayed.',
        )
      else if (!connected)
        const LinearProgressIndicator(),
      Expanded(
        child: TerminalViewport(
          terminal,
          minCols: 80,
          minRows: 24,
          resize: (w, h) {
            if (w == cols && h == lines) return;
            terminal.resize(cols = w, lines = h);
            send({'type': 'resize', 'cols': w, 'rows': h});
          },
        ),
      ),
      if (!ended && connected) KeyBar(terminal),
    ],
  );
}
