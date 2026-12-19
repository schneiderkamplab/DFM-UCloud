import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';

String fixture(int id) => 'uc${id.toRadixString(16)}-${'0' * 64}';
Json metadata(
  int id,
  String? project, {
  String user = 'alex',
  String? provider,
  int? expiry,
}) => {
  'id': '$id',
  'owner': {'project': project, 'createdBy': user},
  'specification': {
    'provider': provider,
    'expiresAt':
        expiry ??
        DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch,
  },
};
Future<WorkspaceToken> verify(int id, List<Json> items) =>
    WorkspaceToken.verify(
      fixture(id),
      (path, query) async => path == 'tokens/browse'
          ? {'items': items}
          : {
              'id': query['id'],
              'specification': {'title': query['id'] == 'm' ? 'Mimir' : 'DFM'},
            },
    );

class _Transport extends Fake implements HttpClient {
  _Transport([this.failure]);
  final Exception? failure;
  final sent = <_Request>[];
  @override
  set connectionTimeout(Duration? value) {}
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    expect(method, 'GET');
    expect(url.origin, 'https://cloud.sdu.dk');
    if (failure case final error?) throw error;
    final req = _Request(url);
    sent.add(req);
    return req;
  }

  @override
  void close({bool force = false}) {}
}

class _Headers extends Fake implements HttpHeaders {
  final fields = <String, Object>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    fields[name] = value;
  }
}

class _Request extends Fake implements HttpClientRequest {
  _Request(this.uri);
  @override
  final Uri uri;
  @override
  final _Headers headers = _Headers();
  @override
  bool followRedirects = true;
  @override
  Future<HttpClientResponse> close() async {
    expect(followRedirects, false);
    final project = headers.fields['Authorization'] == 'Bearer ${fixture(42)}'
        ? 'm'
        : 'd';
    return _Response(switch (uri.path) {
      '/api/tokens/browse' =>
        uri.queryParameters.containsKey('next')
            ? {
                'items': [metadata(42, 'm'), metadata(44, 'd')],
              }
            : {'items': [], 'next': 'two'},
      '/api/projects/v2/retrieve' => {
        'id': project,
        'specification': {'title': project == 'm' ? 'Mimir' : 'DFM'},
      },
      '/api/jobs/browse' ||
      '/api/networkips/browse' ||
      '/api/accounting/v2/browseWallets' => {'items': []},
      _ => throw StateError('Unexpected endpoint'),
    });
  }
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.data);
  final Json data;
  @override
  int get statusCode => 200;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(utf8.encode(jsonEncode(data))).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
}

void main() {
  // Desktop widget tests must not wait on a native credential store.
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  for (final (failure, hint) in [
    (const SocketException('sensitive detail'), 'network access'),
    (const HandshakeException('sensitive detail'), 'TLS'),
    (TimeoutException('sensitive detail'), 'timed out'),
    (const FormatException('sensitive detail'), 'unreadable'),
  ]) {
    test('Token verification explains $hint without leaking details', () async {
      await HttpOverrides.runZoned(() async {
        final api = PlatformCloud();
        try {
          await expectLater(
            api.check(fixture(42)),
            throwsA(
              isA<Problem>().having(
                (error) => error.text,
                'safe message',
                allOf(
                  contains(hint),
                  isNot(contains('sensitive detail')),
                  isNot(contains(fixture(42))),
                ),
              ),
            ),
          );
          expect(api.connected, isEmpty);
        } finally {
          api.close();
        }
      }, createHttpClient: (_) => _Transport(failure));
    });
  }
  test(
    'Mimir and DFM route independently, with no fallback or refresh',
    () async {
      final transport = _Transport();
      await HttpOverrides.runZoned(() async {
        final api = PlatformCloud();
        api.add(await api.check(fixture(42)));
        expect(api.initialProject, 'm');
        expect(api.personalAvailable, isFalse);
        expect(
          (await api.workspaceProjects()).single['specification']['title'],
          'Mimir',
        );
        await expectLater(
          api.request('jobs/browse', project: 'd'),
          throwsA(isA<Problem>()),
        );
        await expectLater(api.follow(null, 'job'), throwsA(isA<Problem>()));
        api.add(await api.check(fixture(44)));
        for (final entry in {'m': 42, 'd': 44}.entries) {
          await api.list('jobs/browse', project: entry.key);
          expect(transport.sent.last.headers.fields, {
            'Authorization': 'Bearer ${fixture(entry.value)}',
          });
        }
        api.close();
        expect(api.connected, isEmpty);
        await expectLater(
          api.request('jobs/browse', project: 'd'),
          throwsA(isA<Problem>()),
        );
        expect(transport.sent.length, 8);
      }, createHttpClient: (_) => transport);
    },
  );
  test(
    'Rejects unknown, ambiguous, expired, missing context and provider tokens',
    () async {
      for (final items in <List<Json>>[
        [],
        [metadata(43, 'm')],
        [metadata(42, 'm'), metadata(42, 'd')],
        [metadata(42, 'm', expiry: 1)],
        [metadata(42, 'm', provider: 'gpu')],
        [
          metadata(42, 'm')..['owner'] = {'createdBy': 'alex'},
        ],
      ]) {
        await expectLater(verify(42, items), throwsA(isA<Problem>()));
      }
    },
  );
  test('Rejects mixed owners and duplicate projects, personal requires its own token', () async {
    final api = PlatformCloud();
    addTearDown(api.close);
    api.add(await verify(42, [metadata(42, 'm')]));
    final other = await verify(43, [metadata(43, 'd', user: 'other')]);
    expect(() => api.add(other), throwsA(isA<Problem>()));
    expect(() => api.add(api.connected.single), throwsA(isA<Problem>()));
    api.add(await verify(45, [metadata(45, null)]));
    expect(api.personalAvailable, isTrue);
    api.remove(null);
    expect(api.personalAvailable, isFalse);
  });
  testWidgets(
    'Confirm Mimir, open its dashboard, edit connected workspaces and sign out',
    (t) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(loginChannel, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(loginChannel, null));
      await t.binding.setSurfaceSize(const Size(1240, 880));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final transport = _Transport();
      await HttpOverrides.runZoned(() async {
        Future<void> tap(String caption) async {
          final item = find.text(caption);
          await t.ensureVisible(item);
          await t.tap(item);
          await t.pumpAndSettle();
        }

        await t.pumpWidget(const UCloud());
        await t.pumpAndSettle();
        await tap('Connect with API tokens');
        await t.enterText(find.byType(TextField), fixture(42));
        await tap('Verify and add workspace');
        expect(find.text('Mimir'), findsOneWidget);
        expect(find.text('DFM'), findsNothing);
        expect(transport.sent.length, 3);
        if (Platform.isMacOS) await tap('Save in Keychain');
        await tap('Continue as alex');
        expect(find.byType(Home), findsOneWidget);
        expect(
          transport.sent.where((r) => r.uri.path == '/api/jobs/browse'),
          hasLength(2),
        );
        expect(
          transport.sent.every(
            (r) => r.headers.fields['Authorization'] == 'Bearer ${fixture(42)}',
          ),
          isTrue,
        );
        await tap('API tokens');
        expect(find.text('Mimir'), findsOneWidget);
        await t.enterText(find.byType(TextField), fixture(44));
        await tap('Verify and add workspace');
        expect(find.text('DFM'), findsOneWidget);
        await tap('Continue as alex');
        expect(
          t.widget<Home>(find.byType(Home)).api.tokenProjects,
          hasLength(2),
        );
        await tap('Sign out');
        expect(find.text('Connect with API tokens'), findsOneWidget);
        if (Platform.isMacOS) {
          expect(
            calls,
            containsAllInOrder([
              'loadPlatform',
              'savePlatform',
              'savePlatform',
              'forgetPlatform',
            ]),
          );
        } else {
          expect(calls, isEmpty);
        }
      }, createHttpClient: (_) => transport);
    },
  );
  testWidgets('Token input is masked and clears after invalid input', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(loginChannel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(loginChannel, null));
    await tester.pumpWidget(const MaterialApp(home: TokenLogin()));
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).obscureText, isTrue);
    await tester.enterText(field, 'invalid');
    await tester.tap(find.text('Verify and add workspace'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(find.text('Enter a UCloud platform API token.'), findsOneWidget);
  });
}
