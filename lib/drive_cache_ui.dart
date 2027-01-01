part of 'main.dart';

class _CacheMeter extends StatelessWidget {
  const _CacheMeter(this.cache);
  final DriveCache cache;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: cache,
    builder: (c, _) {
      final busy = cache.working && !cache.paused;
      if (!busy && !cache.paused) {
        if (cache.warning.isEmpty) return const SizedBox.shrink();
        return ListTile(
          title: Text(cache.warning),
          subtitle: Text('Drive ${cache.drive}'),
          trailing: IconButton(
            tooltip: 'Dismiss cache warning',
            onPressed: cache.dismissWarning,
            icon: const Icon(Icons.close),
          ),
        );
      }
      return Material(
        color: Theme.of(c).colorScheme.surfaceContainerHigh,
        child: ListTile(
          title: Text(
            'Drive ${cache.drive} · ${busy ? "Downloading index" : "Download paused"}',
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${_driveSize(cache.received)} / ${_driveSize(cache.total)}',
              ),
              LinearProgressIndicator(
                value: cache.total == 0 ? null : cache.received / cache.total,
              ),
            ],
          ),
          trailing: Wrap(
            children: [
              IconButton(
                tooltip: busy ? 'Pause download' : 'Resume download',
                onPressed: () => cache.configure(pause: busy),
                icon: Icon(busy ? Icons.pause : Icons.play_arrow),
              ),
              IconButton(
                tooltip: 'Cancel download',
                onPressed: cache.cancel,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _DriveCacheCard extends StatelessWidget {
  const _DriveCacheCard(this.cache);
  final DriveCache cache;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: cache,
    builder: (c, _) {
      final source = cache.latest;
      if (source == null) {
        return cache.warning.isEmpty
            ? const SizedBox.shrink()
            : Text(cache.warning);
      }
      final saved = cache.current;
      final time = DateTime.fromMillisecondsSinceEpoch(source.at)
          .toString()
          .substring(0, 16);
      return Card(
        child: ExpansionTile(
          title: const Text('Device cache'),
          subtitle: Text(
            '${cache.paused
                ? "Paused"
                : cache.complete
                ? "Up to date"
                : cache.working
                ? "Downloading"
                : saved == null
                ? "Available"
                : saved.at == source.at
                ? "On demand"
                : "Update available"} · ${_driveSize(cache.received)} / ${_driveSize(cache.total)}',
          ),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          children: [
            Text(
              saved == null
                  ? 'No offline index yet'
                  : cache.offlineComplete
                  ? 'All folders available offline'
                  : '${cache.offlineParts} of ${saved.parts.length} parts available offline',
              style: strong,
            ),
            if (saved != null)
              Text(
                'Local index · ${DateTime.fromMillisecondsSinceEpoch(saved.at).toString().substring(0, 16)}',
                style: small,
              ),
            if (cache.remaining > 0)
              Text(
                '${_driveSize(cache.remaining)} remaining for a complete copy',
              ),
            Text(
              'Published $time · ${source.parts.length} parts',
              style: small,
            ),
            if (cache.warning.isNotEmpty) Text(cache.warning),
            if (saved != null)
              OutlinedButton.icon(
                icon: const Icon(Icons.folder_open),
                label: const Text('Browse cached sizes'),
                onPressed: () => showDialog<void>(
                  context: c,
                  builder: (_) => _CachedFolders(cache),
                ),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Keep complete index'),
              subtitle: const Text(
                'For future updates. When off, fetch folders as you open them.',
              ),
              value: cache.full,
              onChanged: (v) => cache.configure(keep: v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Download newer indexes automatically'),
              value: cache.automatic,
              onChanged: (v) => cache.configure(update: v),
            ),
            Wrap(
              spacing: 8,
              children: [
                if (cache.working || cache.paused) ...[
                  OutlinedButton(
                    onPressed: () => cache.configure(pause: !cache.paused),
                    child: Text(
                      cache.paused ? 'Resume download' : 'Pause download',
                    ),
                  ),
                  TextButton(
                    onPressed: cache.cancel,
                    child: const Text('Cancel download'),
                  ),
                ] else if (!cache.complete)
                  FilledButton.tonal(
                    onPressed: () => cache.configure(download: true),
                    child: const Text('Download full index once'),
                  ),
                if (cache.hasLocal)
                  TextButton(
                    onPressed: () async {
                      if (await confirm(
                        c,
                        'Remove downloaded index?',
                        'Remove this offline copy and disable automatic downloads. Saved sizes, unfinished scans and the published drive index stay intact.',
                      )) {
                        await cache.configure(remove: true);
                      }
                    },
                    child: const Text('Remove offline copy'),
                  ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

class _CachedFolders extends StatefulWidget {
  const _CachedFolders(this.cache);
  final DriveCache cache;
  @override
  State<_CachedFolders> createState() => _CachedFoldersState();
}

class _CachedFoldersState extends State<_CachedFolders> {
  late String path = widget.cache.drive;
  Future<JobIndex?>? pending;
  void go(String next) => setState(() {
    path = next;
    pending = null;
  });
  @override
  Widget build(BuildContext context) {
    final cache = widget.cache;
    return AlertDialog(
      title: const Text('Cached folder sizes'),
      content: SizedBox(
        width: 480,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(path, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (path != cache.drive)
              TextButton.icon(
                onPressed: () => go(path.substring(0, path.lastIndexOf('/'))),
                icon: const Icon(Icons.arrow_upward),
                label: const Text('Parent folder'),
              ),
            Expanded(
              child: FutureBuilder<JobIndex?>(
                future: pending ??= cache.query(path, online: false),
                builder: (c, s) {
                  if (s.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final result = s.data;
                  if (result == null) {
                    return const Text(
                      'This folder is unavailable locally. Download the full index when connected.',
                    );
                  }
                  final list =
                      result.totals.entries.where((e) => e.key != path).toList()
                        ..sort(
                          (a, b) => b.value.bytes.compareTo(a.value.bytes),
                        );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_driveSize(result.totals[path]!.bytes)} · ${result.time.toLocal().toString().substring(0, 16)}',
                        style: small,
                      ),
                      Expanded(
                        child: ListView.builder(
                          itemCount: list.length,
                          itemBuilder: (context, i) {
                            final entry = list[i],
                                branch = entry.value.folders > 1;
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(entry.key.split('/').last),
                              subtitle: Text(_driveSize(entry.value.bytes)),
                              trailing: branch
                                  ? const Icon(Icons.chevron_right)
                                  : null,
                              onTap: branch ? () => go(entry.key) : null,
                            );
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
