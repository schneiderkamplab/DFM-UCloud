import 'dart:convert';
import 'dart:typed_data';

/// The subset of UCX used by the UCloud inference playground. UI nodes are
/// skipped. The client only renders known model fields and sends known events.
class UcxSession {
  final model = <String, dynamic>{};
  int _seq = 1;
  Uint8List _frame(int op, void Function(_Writer) body, {int reply = 0}) {
    final w = _Writer()
      ..byte(op)
      ..integer(_seq++)
      ..integer(reply);
    body(w);
    return w.out.takeBytes();
  }

  Uint8List hello() => _frame(1, (w) => w.text('{}'));
  Uint8List click(String node, [Object? value]) => _frame(
    17,
    (w) => w
      ..text(node)
      ..text('click')
      ..value(value),
  );
  Uint8List input(String path, Object value) => _frame(
    20,
    (w) => w
      ..integer(_seq)
      ..text(path)
      ..text(path)
      ..value(value),
  );
  bool ready = false;
  Uint8List? receive(List<int> data) {
    if (data.length > 32 * 1024 * 1024) throw const FormatException();
    final r = _Reader(data is Uint8List ? data : Uint8List.fromList(data));
    final op = r.byte(), seq = r.integer();
    r.integer();
    if (seq >= _seq) _seq = seq + 1;
    if (op == 2) return _frame(3, (_) {}, reply: seq);
    if (op == 18) {
      r.text();
      r.node(0);
      final initial = r.map(0);
      model
        ..clear()
        ..addAll(initial);
      ready = true;
    } else if (op == 19 && ready) {
      for (final e in r.map(0).entries) {
        if (e.value == null) {
          model.remove(e.key);
        } else {
          model[e.key] = e.value;
        }
      }
    }
    return null;
  }
}

class _Writer {
  final out = BytesBuilder();
  void byte(int n) => out.addByte(n);
  void count(int n) =>
      out.add((ByteData(4)..setUint32(0, n)).buffer.asUint8List());
  void integer(int n) =>
      out.add((ByteData(8)..setInt64(0, n)).buffer.asUint8List());
  void text(String s) {
    final bytes = utf8.encode(s);
    count(bytes.length);
    out.add(bytes);
  }

  void value(Object? v) {
    switch (v) {
      case null:
        byte(0);
      case bool b:
        byte(1);
        byte(b ? 1 : 0);
      case int i:
        byte(2);
        integer(i);
      case double d:
        byte(3);
        out.add((ByteData(8)..setFloat64(0, d)).buffer.asUint8List());
      case String s:
        byte(4);
        text(s);
      case List list:
        byte(5);
        count(list.length);
        for (final e in list) {
          value(e);
        }
      case Map map:
        byte(6);
        count(map.length);
        for (final e in map.entries) {
          text(e.key);
          value(e.value);
        }
      default:
        throw const FormatException();
    }
  }
}

class _Reader {
  final Uint8List bytes;
  late final data = ByteData.sublistView(bytes);
  _Reader(this.bytes);
  int pos = 0, remaining = 300000;
  int take(int n) {
    final start = pos;
    pos += n;
    if (pos > bytes.length) throw const FormatException();
    return start;
  }

  int byte() => data.getUint8(take(1));
  int integer() => data.getInt64(take(8));
  int length() => data.getUint32(take(4));
  Uint8List blob() {
    final n = length();
    final start = take(n);
    return Uint8List.sublistView(bytes, start, pos);
  }

  String text() => utf8.decode(blob());
  void guard(int depth) {
    if (depth > 64 || --remaining < 0) throw const FormatException();
  }

  Map<String, dynamic> map(int depth) {
    final count = length();
    return {for (int i = 0; i < count; i++) text(): value(depth + 1)};
  }

  dynamic value(int depth) {
    guard(depth);
    switch (byte()) {
      case 0:
        return null;
      case 1:
        return byte() != 0;
      case 2:
        return integer();
      case 3:
        return data.getFloat64(take(8));
      case 4:
        return text();
      case 5:
        final count = length();
        return [for (int i = 0; i < count; i++) value(depth + 1)];
      case 6:
        return map(depth);
      case 7:
        return blob();
      default:
        throw const FormatException();
    }
  }

  void node(int depth) {
    guard(depth);
    text();
    text();
    map(depth);
    text();
    byte();
    final count = length();
    for (int i = 0; i < count; i++) {
      node(depth + 1);
    }
  }
}

extension WorkspaceMessages on UcxSession {
  bool get generating =>
      model['chat.loading'] == true ||
      ((model['currentThreadId'] ?? '') != '' &&
          model['currentThreadId'] == model['chat.streamingThreadId']);
  List<Map<String, dynamic>> get messages {
    final history = List<Map<String, dynamic>>.from(
      model['chat.messages'] ?? [],
    );
    if (!generating ||
        model['currentThreadId'] != model['chat.streamingThreadId']) {
      return history;
    }
    final partial = (model['chat.streamingMessages'] as List?)?.lastOrNull;
    if (partial is! Map<String, dynamic>) return history;
    final index = history.indexWhere(
      (v) =>
          v['role'] == 'assistant' &&
          partial['messageIndex'] != null &&
          v['messageIndex'] == partial['messageIndex'],
    );
    if (index >= 0) {
      history[index] = partial;
    } else if (history.lastOrNull?['role'] == 'assistant' &&
        history.last['modelName'] == partial['modelName']) {
      history.last = partial;
    } else {
      history.add(partial);
    }
    return history;
  }
}
