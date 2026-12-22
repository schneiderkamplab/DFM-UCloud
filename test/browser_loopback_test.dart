// No browser or UCloud account required. Exercise the real loopback transport.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:ucloud_app/browser_login.dart';

class Fixture extends BrowserRegistration {
  Fixture()
    : super(
        'fixture',
        Uri.https('cloud.sdu.dk', '/fixture/authorize'),
        Uri.https('cloud.sdu.dk', '/fixture/token'),
      );
  int exchanges = 0;
  @override
  Future<Map<String, dynamic>> exchange(Map<String, String> arguments) async {
    exchanges++;
    if (arguments['code'] != 'once' || arguments['code_verifier'] == null) {
      throw StateError('Unexpected grant');
    }
    return {'fixture': true};
  }
}

void main() {
  test('Loopback state rejection, code exchange and cancellation', () async {
    final fixture = Fixture();
    final flow = BrowserLogin(fixture);
    final http = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      final tokens = await flow.start(
        launch: (url) async {
          final redirect = Uri.parse(url.queryParameters['redirect_uri']!);
          if (redirect.host != '127.0.0.1') {
            throw StateError('Unexpected interface');
          }
          Future<void> check(String state, int status) async {
            final request = await http.getUrl(
              redirect.replace(
                queryParameters: {'code': 'once', 'state': state},
              ),
            );
            final result = await request.close();
            await result.drain<void>();
            if (result.statusCode != status) {
              throw StateError('Unexpected callback status');
            }
          }

          await check('unrelated', 400);
          await check(url.queryParameters['state']!, 200);
          return true;
        },
      );
      if (tokens?['fixture'] != true || fixture.exchanges != 1) {
        throw StateError('Exchange failed');
      }
      final cancelled = BrowserLogin(fixture);
      final result = await cancelled.start(
        launch: (_) async {
          await cancelled.cancel();
          return true;
        },
      );
      if (result != null || fixture.exchanges != 1) {
        throw StateError('Cancellation failed');
      }
    } finally {
      http.close(force: true);
    }
  });
}
