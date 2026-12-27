part of 'main.dart';

typedef _Line = ({String role, String text});

class _ChatHistory {
  final String key;
  _ChatHistory(String user) : key = '${ChatProfile.key(user)}.history';
  static Future<void> queue = Future.value();
  bool enabled = false;
  static const retention = Duration(days: 30);
  Future<List<_Line>> load() async {
    await queue;
    final raw = await ChatProfile.storage.read(key: key);
    if (raw == null) return [];
    enabled = true;
    final data = jsonDecode(raw) as Json;
    if (DateTime.now().toUtc().difference(DateTime.parse(data['updated'])) >=
        retention) {
      await save([]);
      return [];
    }
    return [
      for (final m in rows(data['lines']))
        (role: m['role'] as String, text: m['text'] as String),
    ];
  }

  Future<void> save(List<_Line> lines) {
    final keep = enabled;
    final safe = lines
        .where(
          (m) =>
              ['You', 'Assistant', 'New context'].contains(m.role) &&
              !_EditorDraft._sensitive.hasMatch(m.text),
        )
        .toList();
    final data = jsonEncode({
      'updated': DateTime.now().toUtc().toIso8601String(),
      'lines': [
        for (final m in safe.skip(math.max(0, safe.length - 100)))
          {'role': m.role, 'text': m.text},
      ],
    });
    final work = queue.then(
      (_) => keep
          ? ChatProfile.storage.write(key: key, value: data)
          : ChatProfile.storage.delete(key: key),
    );
    queue = work.catchError((Object _) {});
    return work;
  }
}
