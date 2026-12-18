import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// No default endpoints. These must come from the UCloud operator, never from
/// an incoming URL or an MCP request.
class BrowserRegistration {
  final String clientId, scope;
  final Uri authorization, token;
  BrowserRegistration(
    this.clientId,
    this.authorization,
    this.token, [
    this.scope = '',
  ]) {
    if (clientId.trim().isEmpty ||
        [authorization, token].any(
          (u) =>
              u.scheme != 'https' ||
              u.host != 'cloud.sdu.dk' ||
              u.port != 443 ||
              u.userInfo.isNotEmpty ||
              u.hasQuery ||
              u.hasFragment ||
              u.path.length < 2,
        )) {
      throw const FormatException('Invalid UCloud registration.');
    }
  }
  static BrowserRegistration? configured() {
    const id = String.fromEnvironment('UCLOUD_CLIENT_ID');
    const auth = String.fromEnvironment('UCLOUD_AUTHORIZE_URL');
    const exchange = String.fromEnvironment('UCLOUD_TOKEN_URL');
    const scope = String.fromEnvironment('UCLOUD_SCOPE');
    if ([id, auth, exchange].any((s) => s.isEmpty)) return null;
    try {
      return BrowserRegistration(
        id,
        Uri.parse(auth),
        Uri.parse(exchange),
        scope,
      );
    } on FormatException {
      // A malformed build configuration must not break native sign-in.
      return null;
    }
  }

  Future<Map<String, dynamic>> exchange(Map<String, String> params) async {
    final http = HttpClient();
    try {
      Future<Map<String, dynamic>> send() async {
        final req = await http.postUrl(token);
        req.followRedirects = false;
        req.headers.contentType = ContentType(
          'application',
          'x-www-form-urlencoded',
          charset: 'utf-8',
        );
        req.headers.set('Accept', 'application/json');
        req.write(
          Uri(queryParameters: {...params, 'client_id': clientId}).query,
        );
        final response = await req.close();
        if (response.statusCode != 200) {
          throw const FormatException('Token request failed');
        }
        final data = jsonDecode(await utf8.decodeStream(response));
        if (data is! Map<String, dynamic> ||
            data['access_token'] is! String ||
            data['access_token'].isEmpty ||
            (data['refresh_token'] != null &&
                data['refresh_token'] is! String) ||
            data['token_type']?.toString().toLowerCase() != 'bearer') {
          throw const FormatException('Invalid token response');
        }
        return data;
      }

      return await send().timeout(const Duration(seconds: 20));
    } finally {
      http.close(force: true);
    }
  }
}

String _base(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
String challengeFor(String verifier) =>
    _base(sha256.convert(ascii.encode(verifier)).bytes);
String _random() {
  final random = Random.secure();
  return _base(List.generate(32, (_) => random.nextInt(256)));
}

class BrowserAttempt {
  final BrowserRegistration registration;
  final String _verifier = _random(), _state = _random();
  final Uri redirect;
  bool _used = false;
  BrowserAttempt(this.registration, this.redirect);
  Uri get url => registration.authorization.replace(
    queryParameters: {
      'response_type': 'code',
      'client_id': registration.clientId,
      'redirect_uri': redirect.toString(),
      if (registration.scope.isNotEmpty) 'scope': registration.scope,
      'state': _state,
      'code_challenge': challengeFor(_verifier),
      'code_challenge_method': 'S256',
    },
  );
  bool matches(Uri response) {
    final states = response.queryParametersAll['state'];
    return !_used &&
        !response.hasFragment &&
        response.toString().split('?').first == redirect.toString() &&
        states != null &&
        states.length == 1 &&
        states.single == _state;
  }

  Map<String, String>? redeem(Uri response) {
    if (!matches(response)) throw const FormatException('Unexpected callback');
    _used = true;
    final values = response.queryParametersAll;
    if (values.containsKey('error')) return null;
    final codes = values['code'];
    if (codes == null || codes.length != 1 || codes.single.isEmpty) {
      throw const FormatException('Missing code');
    }
    return {
      'grant_type': 'authorization_code',
      'code': codes.single,
      'redirect_uri': redirect.toString(),
      'code_verifier': _verifier,
    };
  }
}

class BrowserLogin {
  final Future<String?> Function(Uri)? mobileLogin;
  final Future<void> Function()? mobileCancel;
  static final mobileRedirect = Uri.parse('dk.sdu.ucloudapp:/oauth2redirect');
  final BrowserRegistration registration;
  final _callback = Completer<Uri?>();
  HttpServer? _listener;
  bool _cancelled = false, _started = false;
  BrowserLogin(this.registration, {this.mobileLogin, this.mobileCancel});
  Future<void> cancel() async {
    if (_cancelled) return;
    _cancelled = true;
    if (!_callback.isCompleted) _callback.complete(null);
    await _listener?.close(force: true);
    await mobileCancel?.call();
  }

  Future<Map<String, dynamic>?> start({
    required Future<bool> Function(Uri) launch,
  }) async {
    if (_started) throw StateError('Start a new sign-in attempt.');
    _started = true;
    if (_cancelled) return null;
    final mobile = mobileLogin != null;
    final timeout = Timer(const Duration(minutes: 5), cancel);
    try {
      if (!mobile) {
        _listener = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      }
      if (_cancelled) return null;
      final target = mobile
          ? mobileRedirect
          : Uri.parse('http://127.0.0.1:${_listener!.port}/callback');
      final attempt = BrowserAttempt(registration, target);
      if (mobile) {
        final value = await Future.any<String?>([
          mobileLogin!(attempt.url),
          _callback.future.then<String?>((_) => null),
        ]);
        if (value == null || _cancelled) return null;
        _callback.complete(Uri.parse(value));
      } else {
        _listener!.listen((req) async {
          final response = req.response;
          response.headers.set('Cache-Control', 'no-store');
          response.headers.set('Referrer-Policy', 'no-referrer');
          response.headers.contentType = ContentType.text;
          try {
            final uri = req.requestedUri;
            final valid =
                !_callback.isCompleted &&
                req.method == 'GET' &&
                req.headers.value('Host') == target.authority &&
                attempt.matches(uri);
            response.statusCode = valid ? 200 : 400;
            response.write(
              valid
                  ? 'Return to UCloud to finish signing in.'
                  : 'Invalid sign-in callback.',
            );
            await response.close();
            if (valid && !_callback.isCompleted) _callback.complete(uri);
          } catch (_) {
            await response.close().catchError((_) {});
          }
        });
        if (!await launch(attempt.url)) {
          throw const FormatException('Unable to open browser');
        }
      }
      final result = await _callback.future;
      await _listener?.close(force: true);
      if (result == null || _cancelled) return null;
      final params = attempt.redeem(result);
      if (params == null) return null;
      final tokens = await registration.exchange(params);
      return _cancelled ? null : tokens;
    } finally {
      timeout.cancel();
      await _listener?.close(force: true);
    }
  }
}
