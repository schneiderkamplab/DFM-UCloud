import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/apple_transport.dart';

class _Client implements HttpClient {
  int calls = 0;
  int bytes = 4;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    calls++;
    expect(url.host, 'fixture.invalid');
    return _Request(bytes);
  }

  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Request implements HttpClientRequest {
  final int bytes;
  _Request(this.bytes);
  @override
  bool followRedirects = true;
  @override
  Future<HttpClientResponse> close() async {
    expect(followRedirects, false);
    return _Response(bytes);
  }

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

class _Response extends StreamView<List<int>> implements HttpClientResponse {
  @override
  final int contentLength;
  _Response(this.contentLength)
    : super(
        Stream.fromIterable([
          [1, 2],
          [3, 4],
        ]),
      );
  @override
  int get statusCode => 200;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

class _Remote extends Cloud {
  _Remote() : super('') {
    user = 'alex';
  }
  @override
  Future<Json> bulk(String path, String? project, Json item) async {
    expect(path, 'files/download');
    expect(project, 'lab');
    expect(item, {'id': '/3/notes.txt'});
    return {'endpoint': 'https://fixture.invalid/a'};
  }
}

void main() {
  test('Temporary files are removed after success, cancelled consumption and account replacement', () async {
    final fixture = _Client();
    await HttpOverrides.runZoned(() async {
      final client = RequestClient();
      final api = _Remote();
      File? temporary;
      Future<void> read({bool cancel = false, bool switchAccount = false}) =>
          api.withTemporaryDownload(
            'lab',
            '/3/notes.txt',
            client,
            active: () => true,
            progress: (count, _) {
              if (switchAccount) api.user = 'changed';
            },
            consume: (file) async {
              temporary = file;
              expect(await file.readAsBytes(), [1, 2, 3, 4]);
              if (cancel) throw StateError('cancel');
            },
          );
      await read();
      expect(await temporary!.parent.exists(), isFalse);
      temporary = null;
      await expectLater(read(cancel: true), throwsStateError);
      expect(await temporary!.parent.exists(), isFalse);
      temporary = null;
      await expectLater(
        read(switchAccount: true),
        throwsA(isA<ExpiredSession>()),
      );
      expect(temporary, isNull);
      expect(fixture.calls, 3);
      client.close();
    }, createHttpClient: (_) => fixture);
  });

  test('file streaming is bounded by the response, rejects truncation and never follows redirects', () async {
    final fixture = _Client();
    await HttpOverrides.runZoned(() async {
      final client = RequestClient();
      final progress = <int>[];
      Future<File> get(String url) => client.temporaryDownload(
        Uri.parse(url),
        (n, total) => progress.add(n),
      );
      await expectLater(
        get('http://fixture.invalid/a'),
        throwsA(isA<HttpException>()),
      );
      expect(fixture.calls, 0);
      final file = await get('https://fixture.invalid/a');
      try {
        expect(await file.readAsBytes(), [1, 2, 3, 4]);
        expect(progress, [2, 4]);
      } finally {
        await file.delete();
        await file.parent.delete();
      }
      fixture.bytes = 5;
      await expectLater(
        get('https://fixture.invalid/b'),
        throwsA(isA<HttpException>()),
      );
      client.close();
    }, createHttpClient: (_) => fixture);
  });
}
