import 'dart:convert';

import 'cloud.dart';

/// JobViz sends newline-framed header, widget and body records. A follow
/// packet can end in the middle of any record.
class Initialization {
  String? stage, state;
  double? progress;
  String log = '', _pending = '';
  int? _action;
  Json? _widget;
  bool _skip = false;
  void receive(Json payload) {
    if (payload['initialJob'] is Json) {
      stage = state = null;
      progress = null;
      log = _pending = '';
      _skip = false;
      _reset();
    }
    final status = payload['newStatus'] ?? payload['initialJob']?['status'];
    if (status is Json && status['state'] is String) state = status['state'];
    if (payload['log'] is! List) return;
    for (final item in (payload['log'] as List).whereType<Json>()) {
      final text = item['stdout'] ?? item['stderr'];
      if (text is! String) continue;
      switch (item['channel']) {
        case 'ui':
        case 'data':
          _accept(text);
        case 'serial':
        case null:
          log += text;
          if (log.length > 32768) log = log.substring(log.length - 32768);
      }
    }
  }

  void _reset() {
    _action = null;
    _widget = null;
  }

  void _accept(String text) {
    int start = 0;
    while (start < text.length) {
      final end = text.indexOf('\n', start);
      final stop = end < 0 ? text.length : end;
      if (_pending.length + stop - start > 65536) {
        _reset();
        _skip = true;
        _pending = '';
      }
      if (!_skip) _pending += text.substring(start, stop);
      if (end < 0) return;
      if (!_skip) _line(_pending);
      _pending = '';
      _skip = false;
      start = end + 1;
    }
  }

  void _line(String line) {
    dynamic data;
    try {
      data = jsonDecode(line);
    } on FormatException {
      _reset();
      return;
    }
    if (data is! Json) {
      _reset();
      return;
    }
    if (data.length == 1 &&
        data['action'] is int &&
        [0, 1, 2].contains(data['action'])) {
      _reset();
      _action = data['action'];
      return;
    }
    if (_action == null) return;
    if (_action == 2) {
      if (data['id'] == 'ucloud-init-stage') stage = null;
      if (data['id'] == 'ucloud-init-progress') progress = null;
      _reset();
      return;
    }
    if (_widget == null) {
      _widget = data;
      return;
    }
    final w = _widget!;
    if (w['type'] == 0 &&
        w['id'] == 'ucloud-init-stage' &&
        data['text'] is String) {
      stage = data['text'];
    }
    if (w['type'] == 1 && w['id'] == 'ucloud-init-progress') {
      final value = data['progress'];
      progress = value is num && value.isFinite && value >= 0 && value <= 1
          ? value.toDouble()
          : null;
    }
    _reset();
  }
}

Future<void> waitForSuspension(
  Cloud api,
  String? scope,
  String id,
  bool Function() active, {
  Duration interval = const Duration(seconds: 2),
  int attempts = 15,
}) async {
  for (int i = 0; i < attempts; i++) {
    if (i > 0) await Future<void>.delayed(interval);
    if (!active() || api.closed) break;
    final fresh = await api.request(
      'jobs/retrieve',
      project: scope,
      query: {
        'id': id,
        'includeSupport': 'true',
        'includeApplication': 'true',
        'includePermissions': 'true',
      },
    );
    if (!active() ||
        api.closed ||
        fresh['id'] != id ||
        fresh['owner'] is! Json ||
        fresh['owner']['project'] != scope) {
      break;
    }
    final state = fresh['status']?['state'];
    if (state == 'SUSPENDED') {
      if (fresh['status']?['resolvedSupport']?['support']?['virtualMachine']?['suspension'] !=
              true ||
          !(fresh['permissions']?['myself'] is List &&
              (fresh['permissions']['myself'] as List).any(
                (x) => x == 'EDIT' || x == 'ADMIN',
              ))) {
        break;
      }
      return;
    }
    if (state != 'RUNNING') break;
  }
  throw Problem(
    'Suspension not confirmed. No power-on request was sent. Refresh machines before continuing.',
  );
}
