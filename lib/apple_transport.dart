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

  /// Keep large files off the method channel and out of the Dart heap.
  /// The caller owns the temporary file and must remove it after export.
  Future<File> temporaryDownload(
    Uri url,
    void Function(int, int) progress,
  ) async {
    if (_closed ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasFragment) {
      throw const HttpException('Invalid download');
    }
    if (appleTransport) {
      final call = AppleCall();
      _requests.add(call);
      try {
        final path = await call.send('downloadFile', {'url': url.toString()});
        if (path is! String) throw const HttpException('Download interrupted');
        return File(path);
      } finally {
        _requests.remove(call);
        call.close(cancel: false);
      }
    }
    final request = await _client!.getUrl(url);
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode != 200) {
      throw const HttpException('File unavailable');
    }
    final folder = await Directory.systemTemp.createTemp('ucloud-');
    final output = File('${folder.path}/download');
    int received = 0;
    try {
      final sink = output.openWrite();
      try {
        await sink.addStream(
          response.timeout(const Duration(seconds: 60)).map((bytes) {
            if (_closed) throw const HttpException('Download interrupted');
            received += bytes.length;
            progress(received, response.contentLength);
            return bytes;
          }),
        );
      } finally {
        await sink.close();
      }
      if (response.compressionState !=
              HttpClientResponseCompressionState.decompressed &&
          response.contentLength >= 0 &&
          received != response.contentLength) {
        throw const HttpException('Incomplete file');
      }
      return output;
    } catch (_) {
      await folder.delete(recursive: true);
      rethrow;
    }
  }

  Future<List<int>> download(
    Uri uri,
    int limit, {
    String? playgroundTicket,
  }) async {
    if (playgroundTicket != null &&
        (!uri.path.endsWith('/inference/playground/images') ||
            playgroundTicket.contains(RegExp(r'[\r\n]')))) {
      throw const HttpException('Invalid image destination');
    }
    if (_closed ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        limit < 1 ||
        limit > 8388608) {
      throw const HttpException('Invalid download');
    }
    final client = _client;
    if (client != null) {
      final request = await client.getUrl(uri);
      if (playgroundTicket != null) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          "Bearer $playgroundTicket",
        );
      }
      request.followRedirects = false;
      final response = await request.close();
      if (response.statusCode != 200 || response.contentLength > limit) {
        throw const HttpException('Download unavailable or too large');
      }
      final result = <int>[];
      await for (final chunk in response) {
        if (result.length + chunk.length > limit) {
          throw const HttpException('Too large');
        }
        result.addAll(chunk);
      }
      return result;
    }
    final call = AppleCall();
    _requests.add(call);
    try {
      final result = await call.send('download', {
        'url': uri.toString(),
        'limit': limit,
        'ticket': ?playgroundTicket,
      });
      if (result is! List || result.first != 200) {
        throw const HttpException('Download unavailable');
      }
      return base64Decode(result.last);
    } finally {
      _requests.remove(call);
      call.close(cancel: false);
    }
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
      if (data case {'urlError': int code}) {
        if (code == -1001) throw TimeoutException('Request timed out');
        if (code <= -1200 && code >= -1206) throw const HandshakeException();
        throw SocketException(
          'Connection failed',
          osError: OSError('URL loading', code),
        );
      }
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
