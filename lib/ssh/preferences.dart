import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ssh_target.dart';
import '../job_choices.dart';
import 'external.dart';

/// Device-local launcher choices. A different job must never inherit a custom
/// tmux session name. No SSH commands, endpoints or credentials belong here.
class TerminalPreferences {
  final String _prefix;
  final String jobId;
  final JobChoices choices;
  TerminalPreferences(String account, this.jobId)
    : choices = JobChoices(account, jobId, 'ssh'),
      _prefix = 'terminal.${sha256.convert(utf8.encode(account))}';

  String get suggested {
    final name = 'ucloud-$jobId';
    return SshTarget.validSession(name) ? name : '';
  }

  Map<String, String> _sessions(SharedPreferences store) {
    final raw = store.getString('$_prefix.sessions');
    if (raw == null) return {};
    try {
      final values = jsonDecode(raw);
      if (values is Map<String, dynamic>) {
        return {
          for (final entry in values.entries)
            if (entry.value is String && SshTarget.validSession(entry.value))
              entry.key: entry.value as String,
        };
      }
    } on FormatException {
      /* Ignore damaged preferences. */
    }
    return {};
  }

  Future<({SshApp? app, ShellMode mode, String session})> load({
    required List<SshApp> available,
    required SshApp? fallback,
  }) async {
    final defaults = (app: fallback, mode: ShellMode.plain, session: suggested);
    try {
      final store = await SharedPreferences.getInstance();
      final saved = choices.load(store)?.split('/');
      final name = saved?.first ?? store.getString('$_prefix.app');
      final app = name == 'embedded'
          ? null
          : available.where((a) => a.name == name).firstOrNull ?? fallback;
      final modeName = saved?.last ?? store.getString('$_prefix.mode');
      var mode =
          ShellMode.values.where((m) => m.name == modeName).firstOrNull ??
          ShellMode.plain;
      if (mode == ShellMode.integrated && app != null && app != SshApp.iTerm) {
        mode = ShellMode.tmux;
      }
      return (
        app: app,
        mode: mode,
        session: _sessions(store)[jobId] ?? suggested,
      );
    } catch (_) {
      return defaults;
    }
  }

  // Unusual server names stay out of commands. Match them only against
  // a fresh listing and attach using the parsed numeric session ID.
  JobChoices get _attached => JobChoices(_prefix, jobId, 'attached');
  String _digest(String name) => sha256.convert(utf8.encode(name)).toString();
  Future<String?> lastSession(Iterable<String> names) async {
    try {
      final store = await SharedPreferences.getInstance();
      final last = _attached.load(store);
      return names
          .where(
            (n) => last == null
                ? n == _sessions(store)[jobId]
                : _digest(n) == last,
          )
          .firstOrNull;
    } catch (_) {
      return null;
    }
  }

  Future<void> connected(ShellMode mode, String session) async {
    if (mode != ShellMode.plain) {
      try {
        await _attached.save(
          await SharedPreferences.getInstance(),
          _digest(session),
        );
      } catch (_) {}
    }
    await save(null, mode, session);
  }

  Future<void> save(SshApp? app, ShellMode mode, String session) async {
    try {
      final store = await SharedPreferences.getInstance();
      if (mode != ShellMode.plain && SshTarget.validSession(session)) {
        final sessions = _sessions(store)..remove(jobId);
        if (session != suggested) sessions[jobId] = session;
        while (sessions.length > 64) {
          sessions.remove(sessions.keys.first);
        }
        await store.setString('$_prefix.sessions', jsonEncode(sessions));
      }
      await choices.save(store, "${app?.name ?? 'embedded'}/${mode.name}");
      await store.setString('$_prefix.app', app?.name ?? 'embedded');
      await store.setString('$_prefix.mode', mode.name);
    } catch (_) {
      /* A preferences failure must not block a terminal launch. */
    }
  }
}
