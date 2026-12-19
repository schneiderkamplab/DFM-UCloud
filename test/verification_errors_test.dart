import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'platform_tokens_test.dart' show fixture;

class _Broken extends Fake implements HttpClient {
  _Broken(this.failure);
  final Exception failure;
  @override
  set connectionTimeout(Duration? value) {}
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async => throw failure;
  @override
  void close({bool force = false}) {}
}

void main() {
  for (final failure in [const SocketException('synthetic'),const HandshakeException('synthetic'),const FormatException('synthetic')]) {
    test('Verification reports Problem on ${failure.runtimeType}', () async {
      await HttpOverrides.runZoned(() async {
        final api = PlatformCloud();
        await expectLater(api.check(fixture(42)), throwsA(isA<Problem>()));
        api.close();
      },createHttpClient:(_)=>_Broken(failure));
    });
  }
}
