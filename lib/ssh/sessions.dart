import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../ssh_target.dart';

class TmuxSession {
  static const query =
      "tmux list-sessions -F 'uc-session #{session_id} #{session_activity} #{session_windows} #{session_attached} #{session_name}'";

  final int id, activity, windows, attached;
  final String name;
  const TmuxSession._(
    this.id,
    this.activity,
    this.windows,
    this.attached,
    this.name,
  );

  // Only a parsed server ID goes into the command, never the displayed name.
  String attach(ShellMode mode) =>
      "tmux ${mode == ShellMode.integrated ? '-CC ' : ''}attach-session -t '\$$id'";

  static Future<List<TmuxSession>> read(Stream<List<int>> output) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in output) {
      if (bytes.length + chunk.length > 256 * 1024) {
        throw const FormatException();
      }
      bytes.add(chunk);
    }
    final result = <TmuxSession>[];
    final pattern = RegExp(
      r'^uc-session \$(\d{1,10}) (\d{1,11}) (\d{1,8}) (\d{1,8}) ([^\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]{1,256})$',
    );
    for (final line in const LineSplitter().convert(
      utf8.decode(bytes.takeBytes(), allowMalformed: true),
    )) {
      final match = pattern.firstMatch(line);
      if (match == null) continue;
      result.add(
        TmuxSession._(
          int.parse(match[1]!),
          int.parse(match[2]!),
          int.parse(match[3]!),
          int.parse(match[4]!),
          match[5]!,
        ),
      );
    }
    result.sort((a, b) {
      final order = b.activity.compareTo(a.activity);
      return order == 0 ? b.id.compareTo(a.id) : order;
    });
    return result;
  }
}

class SessionPicker extends StatelessWidget {
  final List<TmuxSession> sessions;
  final String? last;
  final VoidCallback? create;
  const SessionPicker(this.sessions, {this.last, this.create, super.key});
  String activity(TmuxSession session) {
    final seconds =
        (DateTime.now().millisecondsSinceEpoch ~/ 1000 - session.activity);
    if (seconds < 60) return 'Just now';
    if (seconds < 3600) return '${seconds ~/ 60} min ago';
    if (seconds < 86400) return '${seconds ~/ 3600} h ago';
    return '${seconds ~/ 86400} d ago';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      sessions.isEmpty ? 'No tmux sessions' : 'Attach to tmux session',
    ),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (sessions.isEmpty)
              const Text(
                'Choose a name on the login screen, then connect to start a session.',
              )
            else
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                child: Text('Most recently active first'),
              ),
            for (final session in sessions)
              ListTile(
                title: Text(session.name),
                subtitle: Text(
                  '${session.windows} window${session.windows == 1 ? "" : "s"} · ${session.attached} attached · ${activity(session)}${last == session.name ? " · Last used" : ""}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(context, session),
              ),
          ],
        ),
      ),
    ),
    actions: [
      if (create != null)
        TextButton.icon(
          onPressed: create,
          icon: const Icon(Icons.add),
          label: Text(
            sessions.isEmpty ? 'Create first session' : 'New session',
          ),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
    ],
  );
}

class TmuxSessionField extends StatelessWidget {
  final String name;
  final bool enabled;
  final FocusNode? focusNode;
  final ValueChanged<String> onChanged;
  const TmuxSessionField({
    required this.name,
    required this.onChanged,
    this.enabled = true,
    this.focusNode,
    super.key,
  });

  @override
  Widget build(BuildContext context) => TextFormField(
    initialValue: name,
    enabled: enabled,
    focusNode: focusNode,
    selectAllOnFocus: true,
    autocorrect: false,
    enableSuggestions: false,
    decoration: InputDecoration(
      labelText: 'tmux session',
      helperText: 'Join this session or create it if missing.',
      helperMaxLines: 3,
      errorMaxLines: 4,
      errorText: SshTarget.validSession(name) ? null : 'Use 1–64 letters, digits, underscores or hyphens. Do not start with a hyphen.',
    ),
    onChanged: onChanged,
  );
}
