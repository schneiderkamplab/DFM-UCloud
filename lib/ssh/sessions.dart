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
  const SessionPicker(this.sessions, {super.key});

  @override
  Widget build(BuildContext context) => SimpleDialog(
    title: const Text('Attach to tmux session'),
    children: [
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: Text('Most recently active first'),
      ),
      for (final session in sessions)
        ListTile(
          title: Text(session.name),
          subtitle: Text(
            '${session.windows} window${session.windows == 1 ? "" : "s"} · ${session.attached} attached',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.pop(context, session),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
    ],
  );
}
