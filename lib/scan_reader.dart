import 'dart:async';
import 'dart:io';

import 'cloud.dart' show Json, Problem, TemporaryFailure, ExpiredSession;

/// Only use known messages. External error bodies, URLs and credentials must
/// never be interpolated into the scan report.
String scanError(Object error) {
  if (error is Problem && error.statusCode != null) {
    final code = error.statusCode!;
    final reason = switch (code) {
      400 => 'Bad request',
      401 => 'Authentication required',
      403 => 'Access denied',
      507 => 'Insufficient storage',
      404 => 'Folder no longer available',
      408 => 'Request timeout',
      409 => 'Conflict',
      413 => 'Request too large',
      429 => 'Too many requests (rate limited)',
      500 => 'Internal server error',
      502 => 'Bad gateway',
      503 => 'Service unavailable',
      504 => 'Gateway timeout',
      _ => 'Request failed',
    };
    return 'HTTP $code · $reason';
  }
  final message = error is Problem ? error.text.toLowerCase() : '';
  return switch (error) {
    ExpiredSession() => 'Session expired',
    TimeoutException(:final duration) =>
      duration == null
          ? 'Request timed out'
          : 'Request timed out after ${duration.inSeconds} s',
    SocketException(osError: OSError(errorCode: -1009)) =>
      'Device offline (OS -1009)',
    SocketException(osError: OSError(errorCode: -1005)) =>
      'Connection lost (OS -1005)',
    SocketException(osError: OSError(errorCode: -1004)) =>
      'Could not connect to server (OS -1004)',
    SocketException(osError: OSError(errorCode: -1003)) =>
      'Server name not found (OS -1003)',
    SocketException(:final osError) =>
      osError == null
          ? 'Network connection failed'
          : 'Network connection failed (OS ${osError.errorCode})',
    HttpException() => 'Connection interrupted',
    HandshakeException() => 'Secure connection failed',
    FormatException() => 'Invalid folder listing',
    TemporaryFailure() => 'Temporary service failure',
    _ when message.contains('quota') || message.contains('no space left') =>
      'Storage quota or capacity reached',
    _ when message.contains('denied') => 'Access denied',
    _ when message.contains('404') => 'Folder no longer available',
    _ => 'Could not read folder',
  };
}

/// Shared by scans against the same storage provider in this session.
class ScanHealth {
  final _failures = <String, DateTime>{};
  DateTime? until;
  int? _limit;
  int _good = 0;
  void recoverSlowly() {
    _limit = 1;
    _good = 0;
  }

  int limit(int ceiling) => (_limit ?? ceiling).clamp(1, ceiling);

  bool failed(String path, DateTime now, int ceiling, bool reduce) {
    _good = 0;
    if (reduce) _limit = (limit(ceiling) + 1) ~/ 2;
    if (until?.isAfter(now) == true) return false;
    _failures.removeWhere((_, at) => now.difference(at).inSeconds >= 30);
    _failures[path] = now;
    if (_failures.length < 3) return false;
    _failures.clear();
    _limit = 1;
    until = now.add(const Duration(seconds: 30));
    return true;
  }

  bool succeeded(String path, int ceiling) {
    _failures.remove(path);
    if (_limit == null || _limit! >= ceiling || ++_good < 12) return false;
    _good = 0;
    _limit = _limit! + 1;
    if (_limit == ceiling) _limit = null;
    return true;
  }
}

/// Reduce the page size only at a listing boundary. Cursors may encode page
/// offsets so a failed continuation must restart the folder on the next pass.
class ScanPages {
  ScanPages(this.maximum, this.sizes);
  final int maximum;
  final Map<String, int> sizes;
  final transient = <String>{};

  int size(String path) => (sizes[path] ?? maximum).clamp(1, maximum);
  void reduce(String path) {
    final current = size(path);
    for (final n in const [500, 250, 100, 50]) {
      if (n < current) {
        sizes[path] = n;
        return;
      }
    }
  }
}

/// Shared across workers of one scan. Existing requests drain naturally when
/// the limit drops. No new page starts until the shared cooldown expires.
class ScanReader {
  ScanReader(
    this.ceiling,
    this._current,
    this._read,
    this._pause,
    this._report, {
    ScanHealth? health,
    this.pages,
    this.now = DateTime.now,
  }) : health = health ?? ScanHealth();
  final int ceiling;
  final ScanHealth health;
  final ScanPages? pages;
  final DateTime Function() now;
  int get _limit => health.limit(ceiling);
  final bool Function() _current;
  final Future<Json> Function(String, String?) _read;
  final Future<void> Function(Duration) _pause;
  final void Function(String)? _report;
  int _busy = 0;
  Completer<void>? _changed;
  Future<void>? _cooldown;
  static const _delays = [1, 2, 4];

  Future<Json?> page(
    String path,
    String? cursor,
    void Function(String) skip,
  ) async {
    for (var attempt = 0; ; attempt++) {
      while (_current() && (_busy >= _limit || _cooldown != null)) {
        await (_cooldown ?? (_changed ??= Completer<void>()).future);
      }
      if (!_current()) return null;
      final until = health.until;
      if (until != null && until.isAfter(now())) {
        _report?.call(
          'Provider cooldown · Retrying with one reader in ${until.difference(now()).inSeconds + 1} s',
        );
        await _pause(until.difference(now()));
        if (!_current()) return null;
        if (health.until == until) health.until = null;
        attempt--;
        continue;
      }
      _busy++;
      try {
        final result = await _read(path, cursor);
        if (_current() && health.succeeded(path, ceiling)) {
          _report?.call('Connection recovering · Parallel reads: $_limit');
        }
        return result;
      } on Exception catch (error) {
        if (!_current()) return null;
        if (error is! TemporaryFailure &&
            error is! TimeoutException &&
            error is! SocketException &&
            error is! HttpException) {
          rethrow;
        }
        final cooling = health.failed(path, now(), ceiling, _cooldown == null);
        if (cursor == null || attempt == _delays.length) pages?.reduce(path);
        if (attempt == _delays.length) {
          pages?.transient.add(path);
          skip('${scanError(error)} · ${attempt + 1} attempts');
          return null;
        }
        final seconds = _delays[attempt];
        if (cooling) {
          _report?.call(
            'Several folders unavailable · Provider cooldown for 30 s',
          );
        } else if (_cooldown == null) {
          _report?.call(
            '${scanError(error)} · Retry in $seconds s${pages != null && cursor == null ? " · ${pages!.size(path)} entries per page" : ""} · Parallel reads: $_limit',
          );
        }
        // Concurrent failures share one reduction, but each page must still
        // get its own full delay before this worker can send it again.
        final delay = _pause(Duration(seconds: seconds));
        final previous = _cooldown;
        final combined = previous == null
            ? delay
            : Future.wait([previous, delay]).then<void>((_) {});
        _cooldown = combined;
        unawaited(
          combined.then((_) {
            if (identical(_cooldown, combined)) _cooldown = null;
          }),
        );
      } finally {
        _busy--;
        _changed?.complete();
        _changed = null;
      }
    }
  }
}
