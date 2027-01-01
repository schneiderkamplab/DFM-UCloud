import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'cloud.dart';
import 'interactive.dart';
import 'index_manifest.dart';
import 'job_search.dart';
import 'scan_estimates.dart';
import 'storage_scan.dart';

const indexDirectory = '.ucloud_index';
const indexLimit = 4194304;
typedef IndexMount = ({String job, String name, String path, bool readOnly});

Future<List<Json>> runningIndexJobs(Cloud api, String? project) async {
  if (api.demo) return [];
  final jobs = await api.list(
    'jobs/browse',
    project: project,
    query: {
      'filterState': 'RUNNING',
      'includeParameters': 'true',
      'includeProduct': 'true',
    },
  );
  return jobs.where((job) {
    final owner = job['owner'];
    return job['specification']?['name']?.toString().startsWith(
              temporaryScanPrefix,
            ) !=
            true &&
        owner is Json &&
        owner.containsKey('project') &&
        owner['project'] == project;
  }).toList();
}

int jobCPUs(Json job) {
  final count = job['status']?['resolvedProduct']?['cpu'];
  return count is num && count.isFinite && count > 0 ? count.toInt() : 0;
}

List<IndexMount> indexMounts(Iterable<Json> jobs, String drive, String name) {
  final result = <IndexMount>[];
  final cpus = <String, int>{};
  for (final job in jobs) {
    if (job['status']?['state'] != 'RUNNING') continue;
    cpus['${job['id']}'] = jobCPUs(job);
    final spec = job['specification'];
    if (spec is! Json) continue;
    final exported = job["status"]?["jobParametersJson"]?["request"];
    final items = [
      for (final source in [spec, if (exported is Json) exported]) ...[
        ...rows(source['resources']),
        if (source['parameters'] case final Map params)
          ...params.values.whereType<Json>(),
      ],
    ];
    for (final item in items) {
      if (item['type'] != 'file' ||
          (item['path'] != drive && item['path'] != '$drive/')) {
        continue;
      }
      // Default mounts are serialized with an empty mountPath by UCloud.
      final explicit = item['mountPath'];
      final path = explicit == null || explicit == ''
          ? "/work/${name.replaceFirst('Member Files: ', '')}"
          : explicit;
      if (path is! String ||
          !path.startsWith('/') ||
          !path.substring(1).split('/').every(validStorageName)) {
        continue;
      }
      result.add((
        job: job['id'].toString(),
        name: jobName(job),
        path: path,
        readOnly: item['readOnly'] == true,
      ));
    }
  }
  return result.toSet().toList()..sort((a, b) {
    if (a.readOnly != b.readOnly) return a.readOnly ? 1 : -1;
    final order = cpus[b.job]!.compareTo(cpus[a.job]!);
    return order != 0 ? order : a.job.compareTo(b.job);
  });
}

/// Resolve the drive again because a failed request may be from an earlier
/// session, a different workspace, or an arbitrary subfolder of a drive.
Future<List<IndexMount>> fallbackMounts(
  Cloud api,
  String? project,
  String target,
  bool Function() current,
) async {
  if (api.demo ||
      !current() ||
      !target.startsWith('/') ||
      !target.substring(1).split('/').every(validStorageName)) {
    return [];
  }
  final id = target.split('/')[1];
  final drive = await writableIndexDrive(api, project, id);
  if (!current() || drive == null) return [];
  final name = drive['specification']['title'] as String;
  final jobs = await runningIndexJobs(api, project);
  if (!current()) return [];
  final mounts = indexMounts(jobs, '/$id', name);
  return mounts
      .where(
        (m) =>
            !m.readOnly &&
            !mounts.any(
              (other) =>
                  other.job == m.job && other.path == m.path && other.readOnly,
            ),
      )
      .toList();
}

const temporaryScanPrefix = 'dfm-scan-';

Future<Json?> writableIndexDrive(Cloud api, String? project, String id) async {
  final drive = await api.request(
    'files/collections/retrieve',
    project: project,
    query: {
      'id': id,
      'includeSupport': 'true',
      'includeOthers': 'true',
      'includePermissions': 'true',
    },
  );
  final owner = drive['owner'], name = drive['specification']?['title'];
  if (drive['id'] != id ||
      owner is! Json ||
      !owner.containsKey('project') ||
      owner['project'] != project ||
      name is! String ||
      name.isEmpty ||
      !canEditFile(drive)) {
    return null;
  }
  return drive;
}

extension IndexLookup on IndexManifest {
  /// Materialize only this directory, even when the partition spans a large tree.
  Future<JobIndex?> query(
    String drive,
    String relative,
    Future<List<int>?> Function(IndexPart) fetch,
  ) async {
    if (relative.isNotEmpty && !relative.split("/").every(validStorageName)) {
      return null;
    }
    final children = <dynamic>[];
    List? head;
    for (final p in covering(relative)) {
      final compressed = await fetch(p);
      if (compressed == null) return null;
      final rows = await p.read(compressed, relative);
      for (final row in rows) {
        if (head != null &&
            (head[1] != row[1] || head[2] != row[2] || head[3] != row[3])) {
          throw const FormatException();
        }
        head = row;
        children.addAll(row[4]);
      }
    }
    if (head == null) return null;
    final root = relative.isEmpty;
    return JobIndex.fromData(root ? drive : '$drive/$relative', {
      'format': data['format'],
      'pageVersion': data['pageVersion'],
      'at': at,
      'reused': data['reused'],
      'indexBytes': data['indexBytes'],
      'pages': data['pages'],
      'bytes': (head[1] as int) + (root ? data['indexBytes'] as int : 0),
      'files': (head[2] as int) + (root ? 2 + parts.length : 0),
      'folders': (head[3] as int) + (root ? 1 : 0),
      'children': children,
    });
  }
}

class JobIndex {
  JobIndex._(this.time, this.reused, this.overhead, this.totals);
  final DateTime time;
  final int reused, overhead;
  final Map<String, StorageScan> totals;

  factory JobIndex.decode(String path, List<int> bytes) {
    if (bytes.length > indexLimit) throw const FormatException();
    return JobIndex.fromData(path, jsonDecode(utf8.decode(bytes)) as Json);
  }

  factory JobIndex.fromData(String path, Json data) {
    int number(dynamic value) {
      if (value is! int || value < 0) throw const FormatException();
      return value;
    }

    final manifest = IndexManifest(data);
    if (data['children'] is! List) {
      throw const FormatException();
    }
    final time = DateTime.fromMillisecondsSinceEpoch(number(data['at']));
    if (time.isAfter(DateTime.now().add(const Duration(minutes: 2))) ||
        time.millisecondsSinceEpoch <= 0) {
      throw const FormatException();
    }
    final overhead = number(data['indexBytes']);
    StorageScan entry(dynamic size, dynamic files, dynamic dirs) => (
      bytes: number(size),
      files: number(files),
      folders: number(dirs),
      trashBytes: null,
    );
    final root = entry(data['bytes'], data['files'], data['folders']);
    final totals = <String, StorageScan>{path: root};
    var remaining = root.bytes, files = root.files, folders = root.folders - 1;
    void add(String name, StorageScan row) {
      if (!validStorageName(name) ||
          totals.containsKey('$path/$name') ||
          row.folders < 1) {
        throw const FormatException();
      }
      remaining -= row.bytes;
      files -= row.files;
      folders -= row.folders;
      totals['$path/$name'] = row;
    }

    if (path.lastIndexOf('/') == 0) {
      add(indexDirectory, entry(overhead, 2 + manifest.parts.length, 1));
    }
    for (final child in data['children'] as List) {
      if (child is! List || child.length != 4 || child.first is! String) {
        throw const FormatException();
      }
      add(child.first as String, entry(child[1], child[2], child[3]));
    }
    if (remaining < 0 || files < 0 || folders < 0) {
      throw const FormatException();
    }
    if (data.containsKey('ancestors')) {
      final ancestors = data['ancestors'];
      final parts = path.split('/');
      if (ancestors is! List || ancestors.length != parts.length - 2) {
        throw const FormatException();
      }
      var child = root;
      for (var i = ancestors.length - 1; i >= 0; i--) {
        final row = ancestors[i];
        if (row is! List || row.length != 3) throw const FormatException();
        final parent = entry(row[0], row[1], row[2]);
        if (parent.bytes < child.bytes ||
            parent.files < child.files ||
            parent.folders <= child.folders) {
          throw const FormatException();
        }
        totals[parts.take(i + 2).join('/')] = parent;
        child = parent;
      }
    }
    return JobIndex._(time, number(data['reused']), overhead, totals);
  }

  Future<bool> apply(String path, ScanEstimates store) {
    final run = ScanRun(ScanMode.full, jobIndex: true);
    if (reused > 0) run.estimated.addAll(totals.keys);
    for (final ancestor in totals.keys.where((v) => path.startsWith('$v/'))) {
      store.accept(ancestor, {ancestor: totals[ancestor]!}, time, run: run);
    }
    store.accept(path, totals, time, run: run);
    return store.save();
  }
}

/// Data and source are encoded together. No user text is interpolated into shell syntax.
({String command, String payload}) indexCommand(String source, Json options) {
  final args = base64Encode(utf8.encode(jsonEncode(options)));
  final payload = base64Encode(
    gzip.encode(
      utf8.encode(
        '$source\nimport base64\nrun_request(json.loads(base64.b64decode("$args")))\n',
      ),
    ),
  );
  final parts = [
    for (var i = 0; i < payload.length; i += 512)
      payload.substring(i, (i + 512).clamp(0, payload.length)),
  ];
  // Replace only our dedicated shell. Wait for Python to own the PTY before
  // sending the payload so bash cannot interpret or truncate a pasted script.
  return (
    command:
        " exec python3 -IB -c 'import gzip,base64;print(\"\\nUCINDEX READY\",flush=True);exec(gzip.decompress(base64.b64decode(\"\".join(input() for _ in range(${parts.length})))))'\r",
    payload: "${parts.join('\n')}\n",
  );
}

class JobIndexer extends ChangeNotifier {
  void Function(String? project, String drive, Json manifest)? onPublication;
  InteractiveWire? _wire;
  ProviderShell? _shell;
  bool _closed = false, _cancelled = false;
  bool running = false, canPause = false, succeeded = false;
  String status = '', title = '';
  void _update(String text) {
    if (_closed) return;
    status = text;
    notifyListeners();
  }

  void dismiss() {
    if (!running) _update('');
  }

  Future<void> cancel() async {
    if (!running || _cancelled) return;
    final wire = _wire;
    _cancelled = true;
    _update('Stopping the indexer…');
    try {
      if (_shell != null) {
        await wire?.send(_shell!.frame({'type': 'input', 'data': '\u0003'}));
        // Give the worker time to flush pending SQLite checkpoints before hangup.
        if (canPause && !_closed) {
          await Future<void>.delayed(const Duration(seconds: 2));
        }
      }
    } catch (_) {}
    if (identical(_wire, wire)) wire?.close();
  }

  @override
  void dispose() {
    _closed = true;
    unawaited(cancel());
    super.dispose();
  }

  Future<void> run(
    Cloud api,
    String? project,
    IndexMount mount,
    String path,
    String mode,
    int threads,
    ScanEstimates store,
    bool Function() active, {
    int minutes = 60,
    Future<InteractiveWire> Function(Uri) connect = connectInteractive,
  }) async {
    if (running ||
        _closed ||
        !active() ||
        api.demo ||
        threads < 1 ||
        threads > 256 ||
        minutes < 1 ||
        minutes > 10080 ||
        !['read', 'full', 'refresh', 'discard'].contains(mode) ||
        mode != 'read' && mount.readOnly) {
      return;
    }
    _cancelled = false;
    succeeded = false;
    running = true;
    canPause = mode == 'refresh' || mode == 'full';
    title = 'Drive index · ${mount.name}';
    _update('Connecting to the job…');
    bool valid() => !_closed && !_cancelled && active();
    try {
      final source = await rootBundle.loadString('assets/drive_index.py.txt');
      if (!valid()) return;
      final reply = await api.bulk('jobs/interactiveSession', project, {
        'id': mount.job,
        'rank': 0,
        'sessionType': 'SHELL',
      });
      if (!valid()) return;
      final shell = _shell = ProviderShell(
        reply,
        project,
        api.user,
        job: mount.job,
      );
      final wire = _wire = await connect(shell.uri);
      if (!valid()) return;
      final reader = StreamIterator(wire.events);
      try {
        await wire.send(shell.initialize(120, 30));
        final relative = path.split('/').skip(2).join('/');
        final input = indexCommand(source, {
          'mount': mount.path,
          'mode': mode,
          'workers': threads,
          'minutes': minutes,
          'relative': relative,
        });
        _update('Waiting for the provider shell…');
        // A login banner may read stdin. Wait for a prompt or a quiet PTY
        // before sending the one-shot command. Keep the pending read alive.
        var next = reader.moveNext();
        var banner = '';
        final startup = Stopwatch()..start();
        while (valid()) {
          final remaining = const Duration(seconds: 45) - startup.elapsed;
          if (remaining <= Duration.zero) throw TimeoutException('Shell');
          final quiet =
              banner.isNotEmpty && remaining > const Duration(seconds: 3);
          bool more;
          try {
            more = await next.timeout(
              quiet ? const Duration(seconds: 3) : remaining,
            );
          } on TimeoutException {
            if (!quiet) rethrow;
            break;
          }
          if (!more) throw const FormatException();
          final text = shell.output(reader.current) ?? '';
          next = reader.moveNext();
          if (text.isEmpty) continue;
          banner += text;
          if (banner.length > 1024) {
            banner = banner.substring(banner.length - 1024);
          }
          if (banner.contains('Unable to open a new terminal:')) {
            throw Problem(
              'The provider blocked terminal access. Check compute and storage credits, then retry on this device.',
            );
          }
          if (banner.contains('\x1b[?2004h') ||
              RegExp(r'[#$%>] $').hasMatch(banner)) {
            break;
          }
        }
        if (!valid()) return;
        await wire.send(shell.frame({'type': 'input', 'data': input.command}));
        _update('Waiting for Python 3 on the job…');
        var sent = false;
        var buffer = '';
        final data = StringBuffer();
        var timeout = const Duration(seconds: 60);
        while (valid() && await next.timeout(timeout)) {
          final output = shell.output(reader.current);
          next = reader.moveNext();
          if (output == null || output.isEmpty) continue;
          buffer += output;
          if (buffer.length > indexLimit * 2) throw const FormatException();
          while (buffer.contains('\n')) {
            final split = buffer.indexOf('\n');
            final line = buffer.substring(0, split).trim();
            buffer = buffer.substring(split + 1);
            if (!sent) {
              if (line == 'UCINDEX READY' && valid()) {
                sent = true;
                await wire.send(
                  shell.frame({'type': 'input', 'data': input.payload}),
                );
                _update(
                  mode == 'read'
                      ? 'Reading the indexed folder…'
                      : 'Starting the indexer…',
                );
              }
              continue;
            }
            if (!line.startsWith('UCINDEX {')) continue;
            final event = jsonDecode(line.substring(8)) as Json;
            if (event['discarded'] == true) {
              _update('Saved progress discarded. Published index preserved.');
              return;
            }
            if (event['error'] case final String error) throw Problem(error);
            timeout = const Duration(minutes: 10);
            if (event['chunk'] case final String text) {
              data.write(text);
              if (data.length > indexLimit * 1.4) throw const FormatException();
            } else if (event['complete'] == true) {
              if (!valid()) return;
              final raw = base64Decode(data.toString());
              final result = JobIndex.decode(path, raw);
              final saved = await result.apply(path, store);
              succeeded = true;
              if (valid() && onPublication != null) {
                final summary = jsonDecode(utf8.decode(raw)) as Json;
                onPublication!(project, '/${path.split('/')[1]}', summary);
              }
              _update(
                saved
                    ? 'Index loaded · ${result.totals[path]!.folders} folders · ${result.reused} reused'
                    : 'Index loaded in memory only',
              );
              return;
            } else if (event['folders'] is int) {
              _update(
                '${event["phase"] == "verifying" ? "Verifying" : "Indexing"} · ${event["folders"]} folders · ${event["files"]} files · ${event["reused"]} reused',
              );
            }
          }
        }
        throw const FormatException();
      } finally {
        await reader.cancel();
      }
    } on TimeoutException {
      _update('No response. Check Python 3 and the job’s terminal access.');
    } catch (e) {
      _update(
        e is Problem
            ? e.text
            : 'Index session interrupted. Refresh to resume saved progress.',
      );
    } finally {
      _wire?.close();
      _wire = null;
      _shell = null;
      running = false;
      _update(
        _cancelled
            ? (canPause
                  ? 'Stopped. Refresh on this job to resume from the last checkpoint.'
                  : 'Index request cancelled.')
            : status,
      );
    }
  }
}
