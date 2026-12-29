part of 'main.dart';

class SyncMonitor extends StatefulWidget {
  final Cloud api;
  final String jobId, provider;
  final bool Function() valid;
  final Future<Json> Function() verify;
  const SyncMonitor({
    super.key,
    required this.api,
    required this.jobId,
    required this.provider,
    required this.valid,
    required this.verify,
  });
  @override
  State<SyncMonitor> createState() => _SyncMonitorState();
}

class _SyncMonitorState extends State<SyncMonitor> {
  ProviderChannel? feed;
  Timer? stale;
  int generation = 0;
  bool failed = false, busy = false;
  Json? snapshot;
  UcxSession session = UcxSession();
  bool get active => mounted && widget.valid() && !widget.api.closed;
  @override
  void initState() {
    super.initState();
    connect();
  }

  void close() {
    generation++;
    stale?.cancel();
    feed?.close();
    feed = null;
    session.disconnect();
  }

  @override
  void dispose() {
    close();
    super.dispose();
  }

  void disconnect(int run) {
    if (!mounted || generation != run) return;
    close();
    setState(() => failed = true);
  }

  Future<void> connect() async {
    close();
    final run = generation;
    session = UcxSession();
    setState(() {
      failed = false;
      snapshot = null;
    });
    void watchdog() {
      stale?.cancel();
      stale = Timer(const Duration(seconds: 60), () => disconnect(run));
    }

    watchdog();
    try {
      final job = await widget.verify();
      if (!active ||
          run != generation ||
          job['id'] != widget.jobId ||
          job['status']?['state'] != 'RUNNING') {
        throw const FormatException();
      }
      final channel = await widget.api.syncChannel(
        session.hello({'jobId': widget.jobId}),
      );
      if (!active || run != generation) {
        channel.close();
        return;
      }
      feed = channel;
      bool authorized = false;
      await for (final message in channel.events) {
        if (!active || run != generation) break;
        if (!authorized) {
          if (message != 'OK') throw const FormatException();
          authorized = true;
          continue;
        }
        final reply = session.receive(message);
        if (reply != null) {
          await channel.send(reply);
          continue;
        }
        if (!session.ready || ![18, 19].contains(message.first)) continue;
        final data = session.model;
        if (data['state.schemaVersion'] != 1 ||
            data['state.devices'] is! List ||
            data['state.folders'] is! List) {
          throw const FormatException();
        }
        for (final key in ['state.devices', 'state.folders']) {
          final seen = <String>{};
          for (final row in rows(data[key])) {
            if (row['id'] is! String ||
                row['id'] == '' ||
                !seen.add(row['id'])) {
              throw const FormatException();
            }
          }
        }
        watchdog();
        setState(() => snapshot = {...data});
      }
    } catch (_) {
      /* Preserve the last snapshot for comparison. */
    } finally {
      disconnect(run);
    }
  }

  Future<void> rescan(Json row) async {
    if (!active || failed || busy || feed == null) return;
    final run = generation;
    setState(() => busy = true);
    try {
      if (!await confirm(
        context,
        'Rescan folder?',
        _describe(['My workspace', widget.provider, row['label'], row['id']]),
      )) {
        return;
      }
      final job = await widget.verify();
      if (!active ||
          generation != run ||
          job['id'] != widget.jobId ||
          job['status']?['state'] != 'RUNNING' ||
          !rows(snapshot?['state.folders'])
              .any((f) => f['id'] == row['id'] && f['label'] == row['label'])) {
        throw const FormatException();
      }
      await feed!.send(session.click('syncthing.rescanFolder', row['id']));
      if (mounted && generation == run) {
        notice(
          context,
          'Rescan requested. Check the last scan time for progress.',
        );
      }
    } catch (_) {
      if (mounted) {
        notice(
          context,
          'Rescan not confirmed. Check server status before retrying.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = snapshot;
    return Scaffold(
      appBar: AppBar(title: Text('Syncthing · ${widget.provider}')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('My workspace · #${widget.jobId}', style: small),
            if (failed) ...[
              const SettingNotice(
                'Disconnected. Any status shown below may be out of date.',
              ),
              OutlinedButton(
                onPressed: busy ? null : connect,
                child: const Text('Reconnect'),
              ),
            ] else if (data == null)
              const LinearProgressIndicator(),
            if (data != null) ...[
              Text(
                _describe([
                  data['state.health.state'],
                  data['state.health.error'],
                  data['state.generatedAt'],
                ]),
                style: strong,
              ),
              SettingsSection('Devices', [
                if (rows(data['state.devices']).isEmpty)
                  const Text('No devices reported.'),
                for (final d in rows(data['state.devices']))
                  ListTile(
                    title: Text(d['label']?.toString() ?? d['id']),
                    subtitle: Text(
                      _describe([
                        if (d['paused'] == true)
                          'Paused'
                        else if (d['online'] == true)
                          'Online'
                        else if (d['online'] == false)
                          'Offline'
                        else
                          'Unknown',
                        if (d['completion']?['known'] == true &&
                            d['completion']?['percent'] is num)
                          '${d["completion"]["percent"]}% synced',
                        if (d['rateKnown'] == true)
                          for (final rate in {
                            'sendBytesPerSecond': '↑',
                            'receiveBytesPerSecond': '↓',
                          }.entries)
                            if (d[rate.key] is num)
                              '${rate.value} ${_driveSize(d[rate.key].round())}/s',
                        if (d['online'] != true) d['lastSeen'],
                        d['connectionError'],
                        d['completion']?['error'],
                      ]),
                    ),
                  ),
              ]),
              SettingsSection('Folders', [
                if (rows(data['state.folders']).isEmpty)
                  const Text('No folders reported.'),
                for (final f in rows(data['state.folders']))
                  ListTile(
                    title: Text(f['label']?.toString() ?? f['id']),
                    subtitle: Text(
                      _describe([
                        f['state'],
                        f['lastScan'],
                        if (f['outOfSyncItems'] is num)
                          '${f["outOfSyncItems"]} pending',
                        if (f['outOfSyncBytes'] is num)
                          _driveSize(f['outOfSyncBytes'].round()),
                        f['error'],
                        f['watchError'],
                        if ((f['errorCount'] ?? 0) > 0)
                          '${f["errorCount"]} errors',
                      ]),
                    ),
                    trailing: IconButton(
                      tooltip: 'Rescan folder',
                      onPressed: failed || busy ? null : () => rescan(f),
                      icon: const Icon(Icons.sync),
                    ),
                  ),
              ]),
            ],
          ],
        ),
      ),
    );
  }
}
