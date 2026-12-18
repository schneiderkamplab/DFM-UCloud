import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/browser_login.dart';
import 'package:ucloud_app/cloud.dart';

class FakeRegistration extends BrowserRegistration {
  final requests = <Map<String, String>>[];
  FakeRegistration()
    : super(
        'test-only',
        Uri.https('cloud.sdu.dk', '/fixture/authorize'),
        Uri.https('cloud.sdu.dk', '/fixture/token'),
      );
  @override
  Future<Map<String, dynamic>> exchange(Map<String, String> params) async {
    requests.add(params);
    return {
      'access_token': fixtureToken('researcher', 3600),
      'refresh_token': 'rotated',
    };
  }
}

String fixtureToken(String subject, int seconds) {
  final payload = base64Url.encode(
    utf8.encode(
      jsonEncode({
        'sub': subject,
        'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + seconds,
      }),
    ),
  );
  return 'fixture.$payload.fixture';
}

void main() {
  test('S256 challenge matches RFC 7636 Appendix B', () {
    expect(
      challengeFor('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
      'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
    );
  });
  test('No authorization request without SDU configuration', () {
    expect(BrowserRegistration.configured(), isNull);
    for (final bad in [
      'http://cloud.sdu.dk/auth',
      'https://cloud.sdu.dk.example.org/auth',
      'https://user@cloud.sdu.dk/token',
      'https://cloud.sdu.dk/token?next=a',
    ]) {
      expect(
        () => BrowserRegistration(
          'example',
          Uri.parse(bad),
          Uri.https('cloud.sdu.dk', '/token'),
        ),
        throwsFormatException,
      );
    }
  });
  for (final target in [
    BrowserLogin.mobileRedirect,
    Uri.parse('http://127.0.0.1:50001/callback'),
  ]) {
    test('Callback is exact and one-use on ${target.scheme}', () {
      final registration = FakeRegistration();
      final a = BrowserAttempt(registration, target);
      final b = BrowserAttempt(registration, target);
      final query = a.url.queryParameters;
      expect(query['state'], isNot(b.url.queryParameters['state']));
      expect(
        query['code_challenge'],
        isNot(b.url.queryParameters['code_challenge']),
      );
      expect(query.containsKey('code_verifier'), false);
      expect(query['code_challenge_method'], 'S256');
      final response = target.replace(
        queryParameters: {'code': 'example', 'state': query['state']},
      );
      expect(b.matches(response), false);
      expect(a.matches(response.replace(path: '/wrong')), false);
      expect(a.matches(response.replace(fragment: 'bad')), false);
      expect(a.matches(Uri.parse('$response&state=bad')), false);
      final grant = a.redeem(response)!;
      expect(grant['redirect_uri'], target.toString());
      expect(challengeFor(grant['code_verifier']!), query['code_challenge']);
      expect(() => a.redeem(response), throwsFormatException);
    });
  }
  test('Denial and duplicate code cannot produce a grant', () {
    final target = BrowserLogin.mobileRedirect;
    final a = BrowserAttempt(FakeRegistration(), target);
    final state = a.url.queryParameters['state'];
    expect(
      a.redeem(Uri.parse('$target?state=$state&error=access_denied')),
      isNull,
    );
    final b = BrowserAttempt(FakeRegistration(), target);
    expect(
      () => b.redeem(
        Uri.parse(
          '$target?state=${b.url.queryParameters['state']}&code=a&code=b',
        ),
      ),
      throwsFormatException,
    );
  });
  test(
    'Browser refresh stays on the registered grant and refuses subject changes',
    () async {
      final api = FakeRegistration();
      final cloud = Cloud.browser(api, {
        'access_token': fixtureToken('researcher', 15),
        'refresh_token': 'initial',
      });
      await Future.wait([cloud.authorize(), cloud.authorize()]);
      expect(api.requests.single['refresh_token'], 'initial');
      cloud.until = DateTime(2000);
      await cloud.authorize();
      expect(api.requests.last['refresh_token'], 'rotated');
      expect(cloud.user, 'researcher');
      await expectLater(cloud.remember(), throwsA(isA<Problem>()));
      cloud.close();
      final changed = Cloud.browser(api, {
        'access_token': fixtureToken('another', 15),
        'refresh_token': 'initial',
      });
      await expectLater(changed.authorize(), throwsA(isA<ExpiredSession>()));
      expect(changed.user, 'another');
      changed.close();
    },
  );

  test('Mobile callback never needs a local listener', () async {
    final fixture = FakeRegistration();
    final flow = BrowserLogin(
      fixture,
      mobileLogin: (uri) async {
        final args = uri.queryParameters;
        expect(args['redirect_uri'], BrowserLogin.mobileRedirect.toString());
        return "${args['redirect_uri']}?state=${args['state']}&code=once";
      },
    );
    final tokens = await flow.start(
      launch: (_) => throw StateError('Desktop launch'),
    );
    expect(tokens!['refresh_token'], 'rotated');
    expect(fixture.requests.single['code'], 'once');
    await expectLater(flow.start(launch: (_) async => false), throwsStateError);
  });
  test('A delayed mobile callback cannot revive a cancelled login', () async {
    final fixture = FakeRegistration();
    final callback = Completer<String?>();
    final flow = BrowserLogin(fixture, mobileLogin: (_) => callback.future);
    final pending = flow.start(launch: (_) async => false);
    await flow.cancel();
    expect(await pending, isNull);
    callback.complete('dk.sdu.ucloudapp:/oauth2redirect?code=late');
    expect(fixture.requests, isEmpty);
  });
  test('Expired access tokens are refused before opening a workspace', () {
    expect(
      () => Cloud.browser(FakeRegistration(), {
        'access_token': fixtureToken('researcher', -1),
      }),
      throwsA(isA<ExpiredSession>()),
    );
  });
}
