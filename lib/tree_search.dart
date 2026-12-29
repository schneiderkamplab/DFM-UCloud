part of 'main.dart';

class _TreeSearch extends StatefulWidget {
  final Cloud api;
  final String? scope;
  final String folder, query;
  final bool hidden;
  const _TreeSearch(this.api, this.scope, this.folder, this.hidden, this.query);
  @override
  State<_TreeSearch> createState() => _TreeSearchState();
}

class _TreeSearchState extends State<_TreeSearch> {
  final results = <String, Json>{};
  final visited = <String>{};
  late final pending = [widget.folder];
  bool running = false, paused = false;
  int failures = 0;
  String? next;
  final cursors = <String>{};
  @override
  void initState() {
    super.initState();
    if (widget.api.demo) {
      scan();
    } else {
      searchIndex();
    }
  }

  JobFeed? feed;
  String? indexStatus;
  @override
  void dispose() {
    feed?.close();
    super.dispose();
  }

  Future<void> searchIndex() async {
    running = true;
    indexStatus = 'Searching the provider index';
    try {
      final channel = await widget.api.searchFiles(
        widget.scope,
        widget.folder,
        widget.query,
        widget.hidden,
      );
      if (!mounted || paused) {
        channel.close();
        return;
      }
      feed = channel;
      await for (final raw in channel.messages.timeout(
        const Duration(seconds: 25),
      )) {
        if (!mounted || paused) return;
        final msg = decodePacket(raw)?['payload'];
        if (msg is! Json) break;
        if (msg['type'] == 'end_of_results') {
          pending.clear();
          indexStatus = 'Provider index · results depend on indexing progress';
          return;
        }
        if (msg['type'] != 'result' || msg['batch'] is! List) break;
        for (final file in rows(msg['batch'])) {
          final id = file['id'];
          if (id is! String ||
              !_validPath(id) ||
              !id.startsWith('${widget.folder}/')) {
            continue;
          }
          final relative = id.substring(widget.folder.length + 1).split('/');
          if (!widget.hidden && relative.any((s) => s.startsWith('.'))) {
            continue;
          }
          if (!relative.last.toLowerCase().contains(
            widget.query.toLowerCase(),
          )) {
            continue;
          }
          results[id] = file;
          if (results.length >= 5000) return;
        }
        setState(() {});
      }
    } catch (_) {
      /* Offer a bounded scan instead of retrying automatically. */
    } finally {
      feed?.close();
      feed = null;
      if (mounted) {
        setState(() {
          running = false;
          if (pending.isNotEmpty) {
            indexStatus = 'Index incomplete · Continue to scan folders';
          }
        });
      }
    }
  }

  Future<void> scan() async {
    if (running) return;
    setState(() {
      running = true;
      paused = false;
      indexStatus = null;
    });
    final initial = results.length;
    int pages = 0;
    while (mounted &&
        pending.isNotEmpty &&
        !widget.api.closed &&
        !paused &&
        pages++ < 100 &&
        results.length - initial < 500) {
      final path = pending.last;
      try {
        final page = await _readFolder(
          widget.api,
          widget.scope,
          path,
          next,
          hidden: widget.hidden,
          requireComplete: true,
        );
        if (!mounted) return;
        final children = rows(page['items']);
        for (final item in children) {
          final String id = item['id'];
          if (id
              .split('/')
              .last
              .toLowerCase()
              .contains(widget.query.toLowerCase())) {
            results[id] = item;
          }
          if (item['status']?['type'] == 'DIRECTORY' &&
              item['status']?['icon'] != 'DIRECTORY_TRASH' &&
              visited.add(id)) {
            pending.insert(0, id);
          }
        }
        next = page['next'];
        if (next != null && next!.isNotEmpty) {
          if (!cursors.add(next!)) throw const FormatException();
          setState(() {});
          continue;
        }
      } catch (_) {
        failures++;
      }
      if (!mounted) return;
      next = null;
      cursors.clear();
      pending.removeLast();
      setState(() {});
    }
    if (mounted) setState(() => running = false);
  }

  @override
  Widget build(BuildContext context) {
    final matches = results.values.toList();
    return Scaffold(
      appBar: AppBar(title: Text('Find “${widget.query}”')),
      body: SafeArea(
        child: Column(
          children: [
            ListTile(
              title: Text(
                '${matches.length} matches · ${pending.isEmpty ? "Finished" : "Partial results"}',
              ),
              subtitle: Text(
                '${widget.folder} · ${indexStatus ?? "$failures skipped"}',
              ),
              trailing: pending.isEmpty
                  ? null
                  : TextButton(
                      onPressed: running
                          ? () {
                              setState(() => paused = true);
                              feed?.close();
                            }
                          : scan,
                      child: Text(running ? 'Pause' : 'Continue'),
                    ),
            ),
            if (running) const LinearProgressIndicator(),
            Expanded(
              child: ListView.builder(
                itemCount: matches.length,
                itemBuilder: (_, i) {
                  final item = matches[i],
                      folder = item['status']?['type'] == 'DIRECTORY';
                  return ListTile(
                    leading: Icon(
                      folder ? Icons.folder : Icons.insert_drive_file_outlined,
                    ),
                    title: Text(item['id'].split('/').last),
                    subtitle: Text(item['id']),
                    trailing: IconButton(
                      tooltip: 'Copy path',
                      icon: const Icon(Icons.copy),
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: item['id'])),
                    ),
                    onTap: () => Navigator.pop(context, item),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
