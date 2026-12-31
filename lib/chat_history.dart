part of 'main.dart';

typedef _Line = ({String role, String text});

class _Conversation {
  ContextUsage? usage;
  final lines = <_Line>[];
  final results = <int, ChatResult>{};
  String? name;
  String draft = '';
  DateTime updated = DateTime.now().toUtc();

  bool get empty => lines.isEmpty && draft.isEmpty && name == null;
  String get title {
    if (name != null) return name!;
    final prompt = lines.where((l) => l.role == 'You').firstOrNull?.text;
    if (prompt == null) return draft.isEmpty ? 'New chat' : 'Unsent draft';
    if (sensitiveSetting.hasMatch(prompt)) return 'Private chat';
    return prompt
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ')
        .characters
        .take(72)
        .toString();
  }

  void boundary(String text) {
    if (lines.isNotEmpty && lines.last.role != 'New context') {
      lines.add((role: 'New context', text: text));
    }
  }

  Json? cached;
  int encodedLength = -1;
  Json? encode() {
    if (encodedLength == lines.length &&
        cached?['name'] == name &&
        cached?['updated'] == updated.toIso8601String()) {
      return cached;
    }
    final data = _snapshot();
    encodedLength = lines.length;
    return cached = data == null ? null : TranscriptStore.record(data);
  }

  Json? _snapshot() {
    final safe = lines
        .where(
          (m) =>
              const ['You', 'Assistant', 'New context'].contains(m.role) &&
              !sensitiveSetting.hasMatch(m.text),
        )
        .toList();
    if (safe.every((m) => m.role == 'New context') && name == null) return null;
    return {
      'updated': updated.toIso8601String(),
      'name': ?name,
      'lines': [
        for (final m in safe.skip(math.max(0, safe.length - 100)))
          {'role': m.role, 'text': m.text},
      ],
    };
  }
}

class _ChatHistory {
  // Tie unsaved conversations to the signed-in Cloud instance, never a global user ID.
  static final _sessions = Expando<_ChatHistory>();
  static _ChatHistory forApi(Cloud api) =>
      _sessions[api] ??= _ChatHistory(api.user);
  final String key;
  _ChatHistory(String user) : key = '${ChatProfile.key(user)}.history';
  late final store = TranscriptStore(ChatProfile.storage, key);
  static Future<void>? queue;
  bool enabled = false, loaded = false;
  static const retention = Duration(days: 30);
  final chats = <_Conversation>[];
  _Conversation current = _Conversation();

  void rememberDraft(String text) {
    if (current.draft == text) return;
    current.draft = text;
    if (current.empty) {
      chats.remove(current);
    } else if (!chats.contains(current)) {
      touch(current);
    }
  }

  void touch(_Conversation chat) {
    chat.updated = DateTime.now().toUtc();
    chats.remove(chat);
    if (!chat.empty) chats.insert(0, chat);
  }

  Future<void> load() async {
    if (loaded) return;
    await queue;
    final data = await store.load();
    if (data == null) {
      loaded = true;
      return;
    }

    // The previous format stored one transcript at the root.
    final records = data.containsKey('chats') ? rows(data['chats']) : [data];
    final now = DateTime.now().toUtc();
    final restored = <_Conversation>[];
    _Conversation? selected;
    for (final (index, item) in records.indexed) {
      final updated = DateTime.parse(item['updated']).toUtc();
      if (now.difference(updated) >= retention) continue;
      final chat = _Conversation()
        ..updated = updated
        ..name = item['name'];
      for (final m in rows(item['lines'])) {
        chat.lines.add((role: m['role'], text: m['text']));
      }
      if (chat.empty) continue;
      chat.boundary(
        'Restored for viewing only. Earlier messages will not be sent.',
      );
      restored.add(chat);
      if (index == (data['selected'] ?? 0)) selected = chat;
    }
    chats.addAll(restored);
    current = selected ?? restored.firstOrNull ?? current;
    enabled = true;
    loaded = true;
    if (restored.length != records.length) await save();
  }

  Future<void> save() {
    final keep = enabled;
    final records = <Json>[];
    int? selected;
    if (keep) {
      for (final chat in chats) {
        final record = chat.encode();
        if (record == null) continue;
        if (chat == current) selected = records.length;
        records.add(record);
      }
    }
    final work = (queue ?? Future<void>.value()).then(
      (_) => store.save(keep ? records : null, selected),
    );
    final completion = work.catchError((Object _) {});
    queue = completion;
    completion.then((_) {
      if (identical(queue, completion)) queue = null;
    });
    return work;
  }
}
