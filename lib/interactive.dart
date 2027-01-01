import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'apple_transport.dart';
import 'cloud.dart';

typedef InteractiveWire = ({
  Stream<dynamic> events,
  Future<void> Function(Object) send,
  void Function() close,
});

Future<InteractiveWire> connectInteractive(Uri uri) async {
  if (uri.scheme != 'wss' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment) {
    throw const FormatException();
  }
  if (!appleTransport) {
    final socket = await WebSocket.connect(uri.toString())
        .timeout(const Duration(seconds: 20));
    socket.pingInterval = const Duration(seconds: 20);
    return (
      events: socket,
      send: (frame) async {
        socket.add(frame);
      },
      close: () {
        socket.close();
      },
    );
  }
  final stream = StreamController<dynamic>();
  final opened = Completer<bool>();
  final call = AppleCall((event, value) {
    if (event == 'connected' && !opened.isCompleted) opened.complete(true);
    if (event == 'data' && !stream.isClosed) stream.add(value);
    if (event == 'end') {
      if (!opened.isCompleted) opened.complete(false);
      stream.close();
    }
  });
  void close() {
    call.close();
    stream.close();
  }

  try {
    if (await call.send('interactive', {'url': uri.toString()}) != true ||
        !await opened.future.timeout(const Duration(seconds: 20))) {
      throw const SocketException('Session unavailable');
    }
    return (
      events: stream.stream,
      send: (frame) async {
        if (await call.send('interactiveFrame', {
              if (frame is String)
                'text': frame
              else
                'frame': base64Encode(frame as List<int>),
            }) !=
            true) {
          throw const SocketException('Session closed');
        }
      },
      close: close,
    );
  } catch (_) {
    close();
    rethrow;
  }
}

class ProviderShell {
  ProviderShell(
    this.response,
    this.project,
    this.user, {
    String? job,
    int rank = 0,
  }) {
    final session = response['session'];
    final provider = response['providerId'];
    if (session is! Json ||
        session['type'] != 'shell' ||
        job != null && (session['jobId'] != job || session['rank'] != rank) ||
        provider is! String ||
        !RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(provider) ||
        user.isEmpty ||
        session['sessionIdentifier'] is! String ||
        (session['sessionIdentifier'] as String).isEmpty) {
      throw const FormatException();
    }
    final domain = Uri.parse(response['providerDomain']);
    // Providers can override the HTTPS origin with their secure socket origin.
    if ((domain.scheme != 'https' && domain.scheme != 'wss') ||
        domain.userInfo.isNotEmpty ||
        domain.host.isEmpty ||
        domain.hasQuery ||
        domain.hasFragment) {
      throw const FormatException();
    }
    uri = domain.replace(
      scheme: 'wss',
      path: '/ucloud/$provider/websocket',
      queryParameters: {
        'session': session['sessionIdentifier'],
        'usernameHint': base64Encode(utf8.encode(user)),
      },
    );
  }
  final Json response;
  final String? project;
  final String user;
  late final Uri uri;
  int _stream = 0;
  String frame(Json payload) => jsonEncode({
    'call': 'jobs.compute.${response["providerId"]}.shell.open',
    'streamId': '${_stream++}',
    'payload': payload,
    'project': ?project,
  });
  String initialize(int cols, int rows) => frame({
    'type': 'initialize',
    'sessionIdentifier': response['session']['sessionIdentifier'],
    'cols': cols,
    'rows': rows,
  });
  String? output(dynamic raw) {
    final packet = jsonDecode(
      raw is String ? raw : utf8.decode(raw as List<int>),
    );
    if (packet is! Json) return null;
    if (packet['type'] == 'response' &&
        (packet['streamId'] == '0' || packet['status'] != 200)) {
      throw const SocketException('Shell ended');
    }
    if (packet['type'] != 'message' || packet['streamId'] != '0') return null;
    final value = packet['payload']?['data'];
    return value is String ? value : null;
  }
}
