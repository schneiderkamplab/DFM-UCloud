import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

// Host Flutter unit tests use HttpOverrides and the portable SSH fixture.
// Release builds cannot switch back to the Dart encryption stack.
bool get appleTransport =>
    (Platform.isIOS || Platform.isMacOS) &&
    (kReleaseMode || !Platform.environment.containsKey('FLUTTER_TEST'));

class AppleCall {
  static int _next = 0;
  static final _active = <int, AppleCall>{};
  static const _channel = MethodChannel('ucloud/apple');
  final id = ++_next;
  final void Function(String, dynamic)? event;
  AppleCall([this.event]) {
    if (_active.isEmpty) {
      _channel.setMethodCallHandler((call) async {
        final args = call.arguments as List;
        _active[args.first]?.event?.call(call.method, args.last);
      });
    }
    _active[id] = this;
  }

  Future<dynamic> send(String method, Map<String, Object?> values) =>
      _channel.invokeMethod(method, {'id': id, ...values});

  void close({bool cancel = true}) {
    if (_active.remove(id) != null && cancel) {
      unawaited(send('close', {}).then<void>((_) {}));
    }
  }
}

class RequestClient {
  final bool model;
  RequestClient({this.model = false});
  final _client = appleTransport
      ? null
      : (HttpClient()..connectionTimeout = const Duration(seconds: 12));
  final _requests = <AppleCall>{};
  bool _closed = false;
  void close() {
    _closed = true;
    _client?.close(force: true);
    for (final call in _requests) {
      call.close();
    }
    _requests.clear();
  }

  Future<int> upload(
    Uri uri,
    Map<String, String> headers,
    List<int> bytes,
  ) async {
    if (_closed || uri.scheme != 'https' || uri.userInfo.isNotEmpty) {
      throw const HttpException('Invalid upload');
    }
    final client = _client;
    if (client != null) {
      final req = await client.postUrl(uri);
      req.followRedirects = false;
      headers.forEach(req.headers.set);
      req.contentLength = bytes.length;
      req.add(bytes);
      final response = await req.close();
      await response.drain<void>();
      return response.statusCode;
    }
    final call = AppleCall();
    _requests.add(call);
    try {
      final result = await call.send('upload', {
        'url': uri.toString(),
        'headers': headers,
        'chunk': base64Encode(bytes),
      });
      return (result as List).first as int;
    } finally {
      _requests.remove(call);
      call.close(cancel: false);
    }
  }

  Future<(int, String)> request(
    Uri uri,
    Map<String, String> headers,
    String? body, {
    bool delete = false,
  }) async {
    if (_closed) throw const HttpException('Closed');
    final client = _client;
    if (client != null) {
      final req = await client.openUrl(
        delete
            ? 'DELETE'
            : body == null
            ? 'GET'
            : 'POST',
        uri,
      );
      req.followRedirects = false;
      headers.forEach(req.headers.set);
      if (body != null) req.add(utf8.encode(body));
      final response = await req.close();
      return (response.statusCode, await utf8.decodeStream(response));
    }
    final call = AppleCall();
    _requests.add(call);
    try {
      final data = await call.send(model ? 'model' : 'http', {
        'url': uri.toString(),
        'headers': headers,
        'body': body,
        if (delete) 'delete': true,
      });
      if (data is! List) throw const HttpException('Request failed');
      return (data.first as int, data.last as String);
    } finally {
      _requests.remove(call);
      call.close(cancel: false);
    }
  }
}

Map<String, dynamic>? decodePacket(dynamic raw) {
  try {
    if (raw is! String && raw is! List<int>) return null;
    final value = jsonDecode(raw is String ? raw : utf8.decode(raw));
    return value is Map<String, dynamic> ? value : null;
  } on FormatException {
    return null;
  }
}

typedef JobFeed = ({Stream<dynamic> messages, void Function() close});

Stream<dynamic> afterHandshake(
  Stream<dynamic> messages,
  Future<void> Function() ready,
) async* {
  var connected = false;
  await for (final raw in messages) {
    if (connected) {
      yield raw;
      continue;
    }
    final packet = decodePacket(raw);
    if (packet?['type'] != 'response' ||
        packet?['status'] != 200 ||
        packet?['streamId'] != '0') {
      throw const HttpException('Subscription unavailable');
    }
    await ready();
    connected = true;
  }
}

Future<JobFeed> openFeed(
  String url,
  String text, {
  bool handshake = false,
}) async {
  if (!appleTransport) {
    final socket = await WebSocket.connect(url)
        .timeout(const Duration(seconds: 15));
    socket.pingInterval = const Duration(seconds: 20);
    socket.add(text);
    return (
      messages: handshake
          ? afterHandshake(socket, () async => socket.add('READY'))
          : socket,
      close: socket.close,
    );
  }
  final stream = StreamController<dynamic>();
  late final AppleCall call;
  void close() {
    call.close();
    if (!stream.isClosed) stream.close();
  }

  call = AppleCall((event, value) {
    if (event == 'data') stream.add(value);
    if (event == 'end') close();
  });
  stream.onCancel = close;
  try {
    if (await call.send('follow', {'url': url, 'text': text}) != true) {
      throw const HttpException('WebSocket unavailable');
    }
    return (
      messages: handshake
          ? afterHandshake(stream.stream, () async {
              if (await call.send('ready', {}) != true) {
                throw const HttpException('Subscription unavailable');
              }
            })
          : stream.stream,
      close: close,
    );
  } catch (_) {
    close();
    rethrow;
  }
}
