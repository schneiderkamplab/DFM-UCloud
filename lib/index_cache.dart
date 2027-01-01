import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'cloud.dart';
import 'index_manifest.dart';
import 'job_index.dart';
import 'scan_journal.dart';
import 'storage_scan.dart';

/// One worker per signed-in app. Large desktop libraries never start an
/// unbounded set of simultaneous downloads when the drive list appears.
class IndexTransfers extends ChangeNotifier {
  IndexTransfers(this.api, this.allowed) : user = api.user;
  final Cloud api;
  final String user;
  final bool Function(String?) allowed;
  final _drives = <(String?, String), DriveCache>{};
  final _queue = <DriveCache>{};
  void Function(String?, String)? activated;
  late final _register = ScanJournal('index-list-v2:${api.origin}', user);
  final _known = <(String?, String)>{};
  Future<void>? _restoring;
  Future<void> restore() => _restoring ??= _restore();
  Future<void> _restore() async {
    try {
      final state = await _register.load();
      if (_closed || api.user != user || api.closed) return;
      for (final entry in rows(state?['items'])) {
        final project = entry['workspace'] as String?;
        final path = entry['drive'] as String;
        if (!path.startsWith('/') || !validStorageName(path.substring(1))) {
          continue;
        }
        _known.add((project, path));
        if (allowed(project)) {
          final cache = drive(project, path);
          unawaited(
            cache.open().then((_) {
              if (!_closed && cache.current != null && allowed(project)) {
                activated?.call(project, path);
              }
            }),
          );
        }
      }
    } catch (_) {
      /* Individual drive caches remain accessible by ID. */
    }
  }

  Future<void> _record(String? workspace, String path, bool keep) async {
    await restore();
    if (_closed || api.closed || api.user != user || !allowed(workspace)) {
      return;
    }
    final key = (workspace, path);
    if (keep ? !_known.add(key) : !_known.remove(key)) return;
    try {
      await _register.save({
        'items': [
          for (final (project, drive) in _known)
            {'workspace': project, 'drive': drive},
        ],
      });
    } catch (_) {
      /* Discover again from Files when device storage recovers. */
    }
  }

  Future<List<DriveCache>> saved(String? workspace) async {
    await restore();
    final list = <DriveCache>[];
    for (final key in _known.toList()) {
      if (_closed || !allowed(workspace)) break;
      if (key.$1 != workspace) continue;
      final item = drive(workspace, key.$2);
      await item.open();
      if (item.latest != null) list.add(item);
    }
    return list;
  }

  DriveCache? active;
  bool _closed = false;
  DriveCache drive(String? workspace, String path) => _drives.putIfAbsent(
    (workspace, path),
    () => DriveCache(
      api,
      workspace,
      path,
      valid: () =>
          !_closed && !api.closed && api.user == user && allowed(workspace),
      enqueue: _enqueue,
      record: (keep) => _record(workspace, path, keep),
    )..addListener(_cacheChanged),
  );
  void _cacheChanged() {
    if (!_closed) notifyListeners();
  }

  Iterable<DriveCache> get visible => _drives.values.where(
    (d) =>
        allowed(d.project) && (d.working || d.paused || d.warning.isNotEmpty),
  );
  void _enqueue(DriveCache cache) {
    if (_closed) return;
    _queue.add(cache);
    if (active == null) unawaited(_drain());
  }

  Future<void> _drain() async {
    while (!_closed && _queue.isNotEmpty) {
      final cache = active = _queue.first;
      _queue.remove(cache);
      notifyListeners();
      final prior = cache.current;
      await cache.transfer();
      if (!_closed && cache.current != prior) {
        activated?.call(cache.project, cache.drive);
      }
    }
    active = null;
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    for (final d in _drives.values) {
      d.dispose();
    }
    super.dispose();
  }
}

class DriveCache extends ChangeNotifier {
  DriveCache(
    this.api,
    this.project,
    this.drive, {
    required this.valid,
    required this.enqueue,
    this.record,
    Directory? directory,
    ScanJournal? storage,
    bool? desktop,
  }) : _directory = directory,
       full = desktop ?? !(Platform.isAndroid || Platform.isIOS) {
    final id = sha256
        .convert(
          utf8.encode(jsonEncode([api.origin, api.user, project, drive])),
        )
        .toString();
    _key = id;
    _journal = storage ?? ScanJournal('subtrees-v2', id, directory: directory);
  }
  final Cloud api;
  final String? project;
  final String drive;
  final bool Function() valid;
  final void Function(DriveCache) enqueue;
  final Future<void> Function(bool)? record;
  final Directory? _directory;
  late final String _key;
  late final ScanJournal _journal;
  late Directory _folder;
  Future<void>? _opening;
  bool _closed = false,
      ready = false,
      paused = false,
      full,
      automatic = true,
      working = false;
  bool get _valid => !_closed && valid();
  int _epoch = 0;
  bool _requested = false;
  int? _once;
  bool get oneTime => _once != null && latest?.at == _once;
  int get remaining => total - received;
  int get offlineParts =>
      current?.parts.where((p) => _present.contains(p.digest)).length ?? 0;
  bool get offlineComplete =>
      current != null && offlineParts == current!.parts.length;
  void dismissWarning() {
    warning = '';
    _changed();
  }

  String warning = '';
  IndexManifest? latest, current;
  final _present = <String>{};
  int get total => latest?.bytes ?? 0;
  int get received =>
      latest?.parts
          .where((p) => _present.contains(p.digest))
          .fold<int>(0, (n, p) => n + p.bytes) ??
      0;
  bool get complete =>
      current != null && current!.at == latest?.at && received == total;
  bool get hasLocal => _present.isNotEmpty;
  bool get _needed =>
      latest != null && (!complete && (full || current?.at != latest?.at));
  void _changed() {
    if (!_closed) notifyListeners();
  }

  Future<void> open() => _opening ??= _open();
  Future<void> _open() async {
    try {
      final support = _directory ?? await getApplicationSupportDirectory();
      _folder = Directory('${support.path}/drive-cache-v2/$_key');
      final state = await _journal.load();
      if (!_valid) return;
      if (state != null) {
        _once = state['once'] as int?;
        full = state['full'];
        automatic = state['automatic'];
        paused = state['paused'];
        if (state['latest'] case final Json data) latest = IndexManifest(data);
        if (state['current'] case final Json data) {
          current = IndexManifest(data);
        }
        if (await _folder.exists()) {
          await for (final f in _folder.list(followLinks: false)) {
            if (f is File) _present.add(f.uri.pathSegments.last);
          }
        }
      }
      ready = true;
      if (!paused && (automatic && _needed || oneTime)) {
        _requested = oneTime;
        enqueue(this);
      }
    } catch (_) {
      warning = 'Device cache unavailable. Check storage and device access.';
    }
    _changed();
  }

  Future<void> _save({IndexManifest? activate}) => _journal.save({
    if (activate == null) 'once': ?_once,
    'automatic': automatic,
    'full': full,
    'paused': paused,
    'latest': latest?.data,
    'current': (activate ?? current)?.data,
  });

  Future<void> observe(Json summary) async {
    try {
      if (!_valid) return;
      final manifest = IndexManifest({
        for (final key in [
          'at',
          'indexBytes',
          'reused',
          'pageVersion',
          'pages',
          'format',
        ])
          key: summary[key],
      });
      await open();
      if (!ready || !_valid || manifest.at <= (latest?.at ?? 0)) return;
      _epoch++;
      latest = manifest;
      warning = '';
      await _save();
      if (automatic && !paused && _valid) await record?.call(true);
      if (automatic && !paused && _valid) enqueue(this);
    } catch (_) {
      warning = 'Could not save this index. The last copy is still available.';
    }
    _changed();
  }

  Future<void> cancel() =>
      configure(keep: false, update: false, cancelled: true);
  Future<void> configure({
    bool cancelled = false,
    bool? keep,
    bool? update,
    bool? pause,
    bool download = false,
    bool remove = false,
  }) async {
    await open();
    if (!_valid || !ready) return;
    _epoch++;
    _requested = download || pause == false;
    automatic = remove ? false : update ?? automatic;
    if (download) _once = latest?.at;
    if (remove || cancelled || keep != null) _once = null;
    full = keep ?? full;
    paused = download || cancelled ? false : pause ?? paused;
    warning = '';
    try {
      if (remove) {
        current = null;
        paused = false;
        full = false;
      }
      await _save();
      if (remove) {
        if (await _folder.exists()) await _folder.delete(recursive: true);
        _present.clear();
        await record?.call(false);
      } else if (!paused &&
          (automatic || download || pause == false) &&
          latest != null) {
        await record?.call(true);
        enqueue(this);
      }
    } catch (_) {
      warning = 'Could not update the device cache.';
    }
    _changed();
  }

  File _file(IndexPart p) => File('${_folder.path}/${p.digest}');
  final _pending = <String, Future<List<int>?>>{};
  Future<List<int>?> _fetch(IndexPart p, int ticket, bool network) async {
    if (!_valid || ticket != _epoch) return null;
    final file = _file(p);
    if (_present.contains(p.digest)) {
      try {
        final data = await _journal.openBytes(await file.readAsBytes());
        if (await _matches(data, p.digest)) return data;
      } catch (_) {
        /* Re-fetch corrupt data only when permitted. */
      }
      _present.remove(p.digest);
      _changed();
    }
    if (!network || !_valid || ticket != _epoch) return null;
    final running = _pending[p.digest];
    if (running != null) return running;
    final task = _download(p, ticket);
    _pending[p.digest] = task;
    try {
      return await task;
    } finally {
      _pending.remove(p.digest);
    }
  }

  static Future<bool> _matches(List<int> data, String digest) =>
      Isolate.run(() => sha256.convert(data).toString() == digest);
  Future<List<int>?> _download(IndexPart part, int ticket) async {
    final bytes = await api.fileBytes(
      project,
      '$drive/$indexDirectory/${part.filename}',
      limit: part.bytes,
    );
    if (!_valid || ticket != _epoch) return null;
    await part.read(bytes, null);
    final encrypted = await _journal.sealBytes(bytes);
    if (!_valid || ticket != _epoch) return null;
    await _folder.create(recursive: true);
    final file = _file(part);
    final stage = File('${file.path}.tmp');
    try {
      await stage.writeAsBytes(encrypted, flush: true);
      if (!_valid || ticket != _epoch) return null;
      await stage.rename(file.path);
      _present.add(part.digest);
      _changed();
      return bytes;
    } finally {
      if (await stage.exists()) await stage.delete();
    }
  }

  Future<void> transfer() async {
    final manifest = latest, ticket = _epoch;
    if (!_valid ||
        working ||
        paused ||
        manifest == null ||
        (!automatic && !_requested)) {
      return;
    }
    _requested = false;
    working = true;
    warning = '';
    _changed();
    try {
      final parts = full || oneTime ? manifest.parts : manifest.covering('');
      for (final p in parts) {
        if (await _fetch(p, ticket, true) == null) return;
      }
      if (!_valid || ticket != _epoch) return;
      // The encrypted pointer is the commit point. Failure leaves the previous
      // generation intact and verified chunks available to the next attempt.
      await _save(activate: manifest);
      if (!_valid || ticket != _epoch) return;
      _once = null;
      current = manifest;
      final keep = manifest.parts.map((p) => p.digest).toSet();
      for (final digest in _present.difference(keep)) {
        if (!_valid || ticket != _epoch) return;
        if (!RegExp(r'^[0-9a-f]{64}(\.tmp)?$').hasMatch(digest)) continue;
        final file = File('${_folder.path}/$digest');
        if (await file.exists()) await file.delete();
        _present.remove(digest);
      }
    } catch (_) {
      if (_valid && ticket == _epoch) {
        warning = 'Download interrupted. Retry to reuse verified parts.';
      }
    } finally {
      working = false;
      _changed();
    }
  }

  Future<JobIndex?> query(String path, {bool online = true}) async {
    await open();
    if (!_valid || !ready || !(path == drive || path.startsWith('$drive/'))) {
      return null;
    }
    final ticket = _epoch;
    final relative = path == drive ? '' : path.substring(drive.length + 1);
    final manifest = current;
    if (manifest == null) return null;
    try {
      final data = await manifest.query(
        drive,
        relative,
        (p) => _fetch(p, ticket, online && !paused),
      );
      if (!_valid || ticket != _epoch) return null;
      return data;
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
