import 'dart:async';

import 'package:flutter/foundation.dart';

import 'cloud.dart';
import 'job_index.dart';
import 'scan_journal.dart';
import 'temporary_scan.dart';

typedef ScheduleKey = (String?, String);

class ScanSchedule {
  ScanSchedule(this.project, this.drive, this.mount, this.interval, this.next);
  final String? project;
  final String drive;
  final IndexMount mount;
  final int interval;
  DateTime next;
  static const intervals = [15, 30, 60, 120, 240, 480, 720, 1440];
  ScheduleKey get key => (project, drive);
  Json encode() => {
    'project': project,
    'drive': drive,
    'job': mount.job,
    'path': mount.path,
    'name': mount.name,
    'interval': interval,
    'next': next.millisecondsSinceEpoch,
  };
  factory ScanSchedule.decode(Json row) => ScanSchedule(
    row['project'],
    row['drive'],
    (job: row['job'], path: row['path'], name: row['name'], readOnly: false),
    row['interval'],
    DateTime.fromMillisecondsSinceEpoch(row['next']),
  );
}

class ScanAutomation extends ChangeNotifier {
  ScanAutomation(
    this.api,
    this.available,
    this.busy,
    this.execute, {
    ScanJournal? storage,
  }) : account = api.user,
       journal =
           storage ?? ScanJournal('scan-automation-v1:${api.origin}', api.user);
  final Cloud api;
  final String account;
  final ScanJournal journal;
  final bool Function(String?) available;
  final bool Function() busy;
  final Future<bool> Function(ScanSchedule, bool Function()) execute;
  final _items = <ScheduleKey, ScanSchedule>{};
  ScanSchedule? schedule(String? project, String drive) =>
      _items[(project, drive)];
  Timer? _timer;
  Future<void>? _loaded;
  bool _closed = false, _working = false, _cancel = false, _temporary = false;
  bool get current =>
      !_closed &&
      !api.closed &&
      !api.demo &&
      api.user == account &&
      account.isNotEmpty;
  bool get canLaunch => current && !_working && _pending == null && !busy();
  ScanReceipt? _pending;
  String status = '';
  bool get cleanupPending => _pending != null;
  bool get unconfirmed => cleanupPending && !_temporary;
  String get message => unconfirmed
      ? 'Shutdown unconfirmed · Check temporary job #${_pending!.id} in Jobs. The app retries while open with workspace access.'
      : status;

  bool get cancellable => _temporary && !_cancel;
  VoidCallback? interrupt;
  void cancel() {
    _cancel = true;
    interrupt?.call();
    _report('Cancelling temporary scan…');
  }

  void dismiss() => _report('');
  void _report(String text) {
    status = text;
    if (!_closed) notifyListeners();
  }

  Future<void> start() => _loaded ??= _restore();
  Future<void> _restore() async {
    if (!current) return;
    try {
      final data = await journal.load();
      if (!current) return;
      if (data?['pending'] case final Json receipt) {
        _pending = ScanReceipt.decode(receipt);
      }
      for (final row in rows(data?['schedules'])) {
        final s = ScanSchedule.decode(row);
        if (ScanSchedule.intervals.contains(s.interval) &&
            !s.mount.name.startsWith(temporaryScanPrefix)) {
          _items[s.key] = s;
        }
      }
    } catch (_) {
      if (_closed) return;
      _closed = true;
      status = 'Unable to unlock scan schedules. Reopen the app to retry.';
      notifyListeners();
      return;
    }
    if (cleanupPending) notifyListeners();
    _timer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(tick(DateTime.now())),
    );
    await tick(DateTime.now());
  }

  Future<void> _save() => journal.save({
    'schedules': [for (final s in _items.values) s.encode()],
    'pending': ?_pending?.encode(),
  });
  Future<void> configure(
    String? project,
    String drive,
    IndexMount? mount,
    int interval,
  ) async {
    await start();
    if (!current || !available(project)) {
      throw Problem('Check workspace access.');
    }
    final key = (project, drive);
    final old = _items[key];
    if (mount == null) {
      _items.remove(key);
    } else {
      if (!ScanSchedule.intervals.contains(interval) ||
          mount.readOnly ||
          mount.name.startsWith(temporaryScanPrefix)) {
        throw Problem('Choose a running job with a writable drive.');
      }
      _items[key] = ScanSchedule(
        project,
        drive,
        mount,
        interval,
        DateTime.now().add(Duration(minutes: interval)),
      );
    }
    try {
      await _save();
    } catch (_) {
      if (old == null) {
        _items.remove(key);
      } else {
        _items[key] = old;
      }
      rethrow;
    }
    _report(
      mount == null
          ? 'Scan schedule removed.'
          : 'Scheduled every $interval min on ${mount.name} #${mount.job}.',
    );
  }

  Future<void> tick(DateTime now) async {
    if (!current || _working) return;
    _working = true;
    try {
      final pending = _pending;
      if (pending != null && available(pending.project)) {
        if (await pending.stop(api)) {
          _pending = null;
          await _save();
          _report('Temporary job #${pending.id} ended.');
        } else {
          _report(
            'Could not confirm cleanup. Check job #${pending.id} in Jobs.',
          );
        }
      }
      for (final s in _items.values.toList()) {
        bool valid() =>
            current && available(s.project) && identical(_items[s.key], s);
        if (!valid() || s.next.isAfter(now) || busy()) continue;
        final label = 'Scheduled scan · ${s.mount.name} #${s.mount.job}';
        try {
          final mounts = await fallbackMounts(api, s.project, s.drive, valid);
          if (!valid() || busy()) continue;
          s.next = now.add(Duration(minutes: s.interval));
          await _save();
          if (!valid() || busy()) continue;
          if (!mounts.contains(s.mount)) {
            _report('$label skipped. Job or writable mount unavailable.');
            continue;
          }
          if (!await execute(s, valid) && valid()) {
            _report('$label incomplete.');
          }
        } catch (_) {
          if (valid()) {
            s.next = now.add(Duration(minutes: s.interval));
            _report('$label skipped. Check workspace and drive access.');
          }
        }
      }
    } catch (_) {
      _report('Unable to save scan automation status.');
    } finally {
      _working = false;
    }
  }

  Future<void> launch(
    ScanLaunch plan,
    bool Function() approved,
    Future<bool> Function(IndexMount, bool Function()) scan,
  ) async {
    await start();
    if (!canLaunch || !approved()) {
      throw Problem('Check pending scans or temporary jobs first.');
    }
    _working = _temporary = true;
    _cancel = false;
    _report('Checking temporary job…');
    try {
      _report(
        await runTemporaryScan(
          api,
          plan,
          current: () =>
              current &&
              available(plan.project) &&
              (_pending != null || approved()),
          cancelled: () => _cancel,
          persist: (receipt) {
            _pending = receipt;
            return _save();
          },
          report: _report,
          scan: (mount) =>
              scan(mount, () => current && !_cancel && available(plan.project)),
        ),
      );
    } catch (_) {
      _report(
        'Temporary scan could not start. Review drive access and machine availability.',
      );
    } finally {
      _working = _temporary = false;
      if (!_closed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    super.dispose();
  }
}
