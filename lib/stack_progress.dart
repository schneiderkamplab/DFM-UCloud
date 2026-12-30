part of 'main.dart';

class StackProgress extends StatefulWidget {
  final Cloud api;
  final String? scope;
  final List<Json> jobs;
  const StackProgress(this.api, this.scope, this.jobs, {super.key});
  @override
  State<StackProgress> createState() => _StackProgressState();
}

class _StackProgressState extends State<StackProgress> {
  final states = <String, Initialization>{};
  final feeds = <String, JobFeed>{};
  final closed = <String>{};
  final changed = <String, DateTime>{};
  late String selected;
  late Timer timer;
  @override
  void initState() {
    super.initState();
    selected = widget.jobs.first['id'];
    for (final job in widget.jobs) {
      final String id = job['id'];
      states[id] = Initialization()..state = job['status']?['state'];
      changed[id] = DateTime.now();
    }
    timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
    for (final id in states.keys) {
      follow(id);
    }
  }

  @override
  void dispose() {
    timer.cancel();
    for (final feed in feeds.values) {
      feed.close();
    }
    super.dispose();
  }

  Future<void> follow(String id) async {
    try {
      final feed = await widget.api.follow(widget.scope, id);
      if (!mounted || widget.api.closed) {
        feed.close();
        return;
      }
      feeds[id] = feed;
      await for (final raw in feed.messages) {
        if (!mounted || widget.api.closed) break;
        final msg = decodePacket(raw);
        if (msg?['type'] == 'response') break;
        final payload = msg?['payload'];
        if (payload is! Json) continue;
        final initial = payload['initialJob'];
        if (initial is Json &&
            (initial['id'] != null && initial['id'] != id ||
                initial['owner'] is Json &&
                    initial['owner']['project'] != widget.scope)) {
          break;
        }
        final state = states[id]!;
        final before = (state.state, state.stage, state.progress);
        state.receive(payload);
        if (before != (state.state, state.stage, state.progress)) {
          changed[id] = DateTime.now();
        }
        setState(() {});
      }
    } catch (_) {
      // Only an explicit reconnect opens another stream.
    } finally {
      if (mounted) {
        feeds.remove(id)?.close();
        setState(() => closed.add(id));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Initialization')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final entry in states.entries)
          Card(
            child: ListTile(
              selected: entry.key == selected,
              title: Text(
                'Machine #${entry.key} · ${entry.value.state ?? "Waiting"}',
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.value.stage ?? 'No stage reported'),
                  if (entry.value.progress != null) ...[
                    LinearProgressIndicator(value: entry.value.progress),
                    Text('${(entry.value.progress! * 100).round()}%'),
                  ],
                  if (closed.contains(entry.key))
                    const Text('Stream ended')
                  else if (entry.value.progress != 1 &&
                      DateTime.now()
                              .difference(changed[entry.key]!)
                              .inMinutes >=
                          2)
                    const Text('No progress change in two minutes'),
                ],
              ),
              onTap: () => setState(() => selected = entry.key),
              trailing: closed.contains(entry.key)
                  ? IconButton(
                      tooltip: 'Reconnect',
                      icon: const Icon(Icons.refresh),
                      onPressed: () {
                        setState(() => closed.remove(entry.key));
                        follow(entry.key);
                      },
                    )
                  : null,
            ),
          ),
        const Divider(),
        Text('Output · #$selected', style: strong),
        SelectableText(
          states[selected]!.log.isEmpty
              ? 'Waiting for output'
              : states[selected]!.log,
          style: const TextStyle(fontFamily: 'monospace'),
        ),
      ],
    ),
  );
}

extension _InfrastructureLaunch on _HomeState {
  Future<void> infrastructure(bool vm) async {
    final scope = project;
    final query = await _input(
      context,
      vm ? 'New virtual machine' : 'New stack',
      'Application name or search terms',
    );
    if (!mounted || query == null || scope != project) return;
    try {
      final matches = await catalogMatches(api, scope, query);
      if (!mounted || scope != project) return;
      final candidates = <String, String>{};
      for (final item in matches) {
        final m = item['metadata'];
        if (m?['name'] is! String || m?['version'] is! String) continue;
        final backend =
            item['invocation']?['tool']?['tool']?['description']?['backend'];
        if (backend != null && backend != (vm ? 'VIRTUAL_MACHINE' : 'UCX')) {
          continue;
        }
        candidates['${m["name"]}:${m["version"]}'] =
            '${m["title"] ?? m["name"]} · ${m["version"]}';
      }
      if (candidates.isEmpty) {
        throw Problem('No matching applications. Try another name.');
      }
      final choice = await showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
          title: Text(
            vm ? 'Choose VM application' : 'Choose provider application',
          ),
          children: [
            for (final e in candidates.entries)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, e.key),
                child: Text(e.value),
              ),
          ],
        ),
      );
      if (!mounted || scope != project || choice == null) return;
      final full = (await catalogMatches(api, scope, choice)).single;
      if (!mounted || scope != project) return;
      final backend =
          full['invocation']?['tool']?['tool']?['description']?['backend'];
      if (backend != (vm ? 'VIRTUAL_MACHINE' : 'UCX')) {
        throw Problem(
          'This application does not support the selected launch type.',
        );
      }
      await startApp(application: choice, openWith: true);
    } catch (e) {
      if (mounted) notice(context, message(e));
    }
  }
}
