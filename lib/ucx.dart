import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

part 'ucx_tables.dart';

class UcxNode {
  final String id, kind, path;
  final Map<String, dynamic> props;
  final bool optimistic;
  final List<UcxNode> children;
  UcxNode(
    this.id,
    this.kind,
    this.props,
    this.path,
    this.optimistic,
    this.children,
  );
  Iterable<UcxNode> get tree sync* {
    yield this;
    for (final child in children) {
      yield* child.tree;
    }
  }
}

typedef UcxCall = ({int sequence, String method, Map<String, dynamic> args});

class UcxSession {
  final bool forms;
  UcxSession({this.forms = false});
  UcxNode? root;
  final tables = <String, UcxTable>{};
  UcxCall? incoming;
  int revision = 0;
  final model = <String, dynamic>{};
  int _seq = 1;
  int _lastModelSequence = 0;
  Uint8List _frame(int op, void Function(_Writer) body, {int reply = 0}) {
    final w = _Writer()
      ..byte(op)
      ..integer(_seq++)
      ..integer(reply);
    body(w);
    return w.out.takeBytes();
  }

  Uint8List hello([Map<String, dynamic> args = const {}]) =>
      _frame(1, (w) => w.text(jsonEncode(args)));
  Uint8List respond(
    int seq,
    int status, [
    Map<String, dynamic> result = const {},
  ]) => _frame(33, (w) {
    w.byte(status);
    w.count(result.length);
    for (final entry in result.entries) {
      w.text(entry.key);
      w.value(entry.value);
    }
  }, reply: seq);
  Uint8List click(String node, [Object? value]) => event(node, 'click', value);
  Uint8List event(String node, String event, Object? value) => _frame(
    17,
    (w) => w
      ..text(node)
      ..text(event)
      ..value(value),
  );
  Uint8List input(String path, Object value, {String? node}) => _frame(
    20,
    (w) => w
      ..integer(_seq)
      ..text(node ?? path)
      ..text(path)
      ..value(value),
  );
  final _requests = <int, Completer<Map<String, dynamic>>>{};
  Future<Map<String, dynamic>> rpc(
    String name,
    Map<String, dynamic> args,
    Future<void> Function(List<int>) send,
  ) async {
    if (!ready) throw StateError('Disconnected');
    final seq = _seq;
    final frame = _frame(32, (w) {
      w.text(name);
      w.count(args.length);
      for (final entry in args.entries) {
        w.text(entry.key);
        w.value(entry.value);
      }
    });
    final request = _requests[seq] = Completer<Map<String, dynamic>>();
    try {
      unawaited(
        Future.sync(() => send(frame)).catchError((Object error) {
          if (!request.isCompleted) request.completeError(error);
        }),
      );
      return await request.future.timeout(const Duration(seconds: 150));
    } finally {
      _requests.remove(seq);
    }
  }

  void disconnect() {
    ready = false;
    for (final request in _requests.values) {
      if (!request.isCompleted) {
        request.completeError(StateError('Disconnected'));
      }
    }
    _requests.clear();
  }

  bool ready = false;
  Uint8List? receive(List<int> data) {
    if (data.length > 32 * 1024 * 1024) throw const FormatException();
    final r = _Reader(data is Uint8List ? data : Uint8List.fromList(data));
    final op = r.byte(), seq = r.integer();
    final reply = r.integer();
    // Model deltas and streamed chunks rely on earlier frames. A late or
    // repeated delta cannot safely be applied to a newer chat snapshot.
    // RPC replies are independently correlated by replyToSeq.
    if (!forms && (op == 18 || op == 19 || op == 22)) {
      if (_lastModelSequence > 0 && seq <= _lastModelSequence) {
        throw const FormatException('Stale workspace response');
      }
      _lastModelSequence = seq;
    }
    if (seq >= _seq) _seq = seq + 1;
    incoming = null;
    if (forms && op == 32 && ready) {
      incoming = (sequence: seq, method: r.text(), args: r.map(0));
      return null;
    }
    if (forms && ready && op == 21) {
      r.applyTable(tables);
      revision++;
      return null;
    }
    if (forms && ![2, 18, 19, 22, 33].contains(op)) {
      throw const FormatException();
    }
    if (forms && [18, 19, 22].contains(op)) revision++;
    if (op == 2) return _frame(3, (_) {}, reply: seq);
    if (op == 33 && ready) {
      final status = r.byte(), payload = r.map(0);
      final request = _requests.remove(reply);
      if (request != null && !request.isCompleted) {
        if (status == 0) {
          request.complete(payload);
        } else {
          request.completeError(StateError('Provider rejected request'));
        }
      }
    } else if (op == 22 && ready) {
      final path = r.text(), chunk = r.text();
      final old = model[path] ?? '';
      if (old is! String || old.length + chunk.length > 8388608) {
        throw const FormatException();
      }
      model[path] = old + chunk;
    } else if (op == 18) {
      r.text();
      root = r.node(0, forms);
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
    // UCX uses a byte-length uvarint for UTF-8 only. Binary values and
    // collection counts still have four-byte big-endian lengths.
    var size = bytes.length;
    while (size >= 128) {
      byte(128 | (size & 127));
      size >>= 7;
    }
    byte(size);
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
      case Uint8List bytes:
        byte(7);
        count(bytes.length);
        out.add(bytes);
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

  String text() {
    // No string in a 32 MiB frame can require more than four length bytes.
    var size = 0;
    for (var shift = 0; shift <= 21; shift += 7) {
      final next = byte();
      size |= (next & 127) << shift;
      if (next < 128) {
        final start = take(size);
        return utf8.decode(Uint8List.sublistView(bytes, start, pos));
      }
    }
    throw const FormatException('Invalid provider string length');
  }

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

  UcxNode? node(int depth, bool keep) {
    guard(depth);
    final id = text(),
        kind = text(),
        props = map(depth),
        path = text(),
        optimistic = byte() != 0;
    final count = length();
    if (keep && (count > 1000 || depth > 32 || remaining < 290000)) {
      throw const FormatException();
    }
    final children = <UcxNode>[];
    for (int i = 0; i < count; i++) {
      final child = node(depth + 1, keep);
      if (child != null) children.add(child);
    }
    return keep ? UcxNode(id, kind, props, path, optimistic, children) : null;
  }
}

// Keep malformed parts in their original positions. Only understood provider
// shapes may offer downloads or contribute text to an Assistant excerpt.
typedef _Message = Map<String, dynamic>;
_Message _visiblePart(Object? item) {
  if (item is _Message &&
      const {
        'attachment',
        'audio',
        'image',
        'text',
        'thinking',
        'tool',
        'transcript',
        'video',
      }.contains(item['kind']) &&
      (item['kind'] != 'text' || item['text'] is String) &&
      const [
        'url',
        'fileId',
        'fileName',
        'toolName',
        'modelName',
        'status',
        'transcriptUrl',
      ].every((k) => item[k] == null || item[k] is String)) {
    return item;
  }
  return {'kind': 'unavailable'};
}

_Message _visibleMessage(Object? raw) {
  if (raw is! _Message) {
    return {
      'parts': [
        {'kind': 'unavailable'},
      ],
    };
  }
  final parts = raw['parts'];
  final invalidText = raw['content'] != null && raw['content'] is! String;
  if (parts == null &&
      !invalidText &&
      (raw['modelName'] == null || raw['modelName'] is String)) {
    return raw;
  }
  return {
    ...raw,
    if (raw['modelName'] is! String) 'modelName': null,
    if (invalidText) 'content': '',
    'parts': [
      if (parts is List)
        for (final p in parts) _visiblePart(p),
      if (invalidText || parts != null && parts is! List)
        {'kind': 'unavailable'},
    ],
  };
}

extension WorkspaceMessages on UcxSession {
  bool acceptedPrompt(String prompt, int previousLength) {
    final history = model['chat.messages'];
    if (history is! List || history.length <= previousLength) return false;
    final message = history
        .skip(previousLength)
        .whereType<Map>()
        .where((v) => v['role'] == 'user' && v['synthetic'] != true)
        .lastOrNull;
    final content = message?['content'];
    // The provider appends text attachments to the user turn at ingestion.
    return content is String &&
        (content == prompt ||
            content.startsWith('$prompt\n<attachment name="'));
  }

  bool get generating =>
      model['chat.loading'] == true ||
      ((model['currentThreadId'] ?? '') != '' &&
          model['currentThreadId'] == model['chat.streamingThreadId']);
  List<Map<String, dynamic>> get messages {
    final source = model['chat.messages'];
    final history = <_Message>[
      if (source is List)
        for (final m in source) _visibleMessage(m)
      else if (source != null)
        _visibleMessage(null),
    ];
    if (!generating ||
        model['currentThreadId'] != model['chat.streamingThreadId']) {
      return history..removeWhere((item) => item['synthetic'] == true);
    }
    final stream = model['chat.streamingMessages'];
    final partial = stream is List ? _visibleMessage(stream.lastOrNull) : null;
    if (partial is! Map<String, dynamic> || partial['role'] != 'assistant') {
      return history..removeWhere((item) => item['synthetic'] == true);
    }
    // Static placeholders sometimes lack an index. Match against the original
    // positions before hiding synthetic provider messages.
    final index =
        history.indexed
            .where(
              (entry) =>
                  entry.$2['role'] == 'assistant' &&
                  (entry.$2['messageIndex'] ?? entry.$1) ==
                      partial['messageIndex'],
            )
            .firstOrNull
            ?.$1 ??
        -1;
    if (index >= 0) {
      history[index] = partial;
    } else if ((partial['messageIndex'] == null ||
            history.lastOrNull?['messageIndex'] == null ||
            history.lastOrNull?['content'] == '') &&
        history.lastOrNull?['role'] == 'assistant' &&
        history.last['modelName'] == partial['modelName']) {
      history.last = partial;
    } else {
      history.add(partial);
    }
    return history..removeWhere((item) => item['synthetic'] == true);
  }
}
