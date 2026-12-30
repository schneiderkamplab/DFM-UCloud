import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';

import 'token_fixtures.dart';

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
      '/api/ssh/browse' ||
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
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });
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
      // HTTP-only fixture. Stream behavior is covered in events_test.
      SharedPreferences.setMockInitialValues({'workspace.refreshSeconds': 0});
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
  test('Expiry isolates a workspace and preserves valid access', () async {
    final api = PlatformCloud();
    addTearDown(api.close);
    final expires = DateTime.now().add(const Duration(hours: 2));
    api.add(
      await verify(42, [
        metadata(42, 'm', expiry: expires.millisecondsSinceEpoch),
      ]),
    );
    api.add(await verify(45, [metadata(45, null)]));
    api.excludeExpired(at: expires);
    expect(api.connected.single.project, isNull);
    expect(api.issues, [TokenIssue.expired]);
    expect(api.tokenProjects, isEmpty);
    expect(api.total, 2);
  });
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
      // HTTP-only fixture. Stream behavior is covered in events_test.
      SharedPreferences.setMockInitialValues({'workspace.refreshSeconds': 0});
      final transport = _Transport();
      await HttpOverrides.runZoned(() async {
        Future<void> tap(String caption) async {
          final item = find.text(caption);
          await t.ensureVisible(item);
          await t.tap(item);
          await t.pumpAndSettle();
        }

        await t.pumpWidget(const UCloud(home: Entry()));
        await t.pumpAndSettle();
        await tap('Connect with API tokens');
        await t.enterText(find.byType(TextField), fixture(42));
        await t.pumpAndSettle();
        await tap('Verify and add workspace');
        expect(find.text('Mimir'), findsOneWidget);
        expect(find.text('DFM'), findsNothing);
        expect(transport.sent.length, 3);
        expect(
          t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
          isTrue,
        );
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
        await t.binding.setSurfaceSize(const Size(1080, 620));
        await t.pumpAndSettle();
        expect(find.text('Access').hitTestable(), findsOneWidget);
        await tap('Access');
        await tap('API tokens');
        expect(find.byTooltip('Revoke token'), findsOneWidget);
        expect(find.textContaining(fixture(42)), findsNothing);
        await t.tap(find.byTooltip('Revoke token'));
        await t.pumpAndSettle();
        await tap('Cancel');
        await tap('SSH keys');
        expect(find.text('Registered on UCloud'), findsOneWidget);
        expect(find.text('No registered public keys.'), findsOneWidget);
        expect(find.text('Generate device key'), findsNothing);
        await tap('On this device');
        expect(find.text('Register public key'), findsNothing);
        await tap('Receive SSH key');
        expect(find.text('Start pairing'), findsOneWidget);
        await tap('Send from this device');
        await tap('Workspace access');
        expect(find.text('Manage sign-in tokens'), findsOneWidget);
        await tap('Manage sign-in tokens');
        expect(find.text('Manage'), findsOneWidget);
        expect(find.byTooltip('Revoke token'), findsNothing);
        await tap('Connect devices');
        await tap('Receive on this device');
        expect(find.text('Enter manually'), findsOneWidget);
        await tap('Enter manually');
        expect(find.byTooltip('Show token'), findsOneWidget);
        await tap('Receive options');
        await tap('SSH keys');
        expect(find.text('Receive SSH key'), findsOneWidget);
        await t.binding.setSurfaceSize(const Size(1240, 880));
        await t.pumpAndSettle();
        await tap('Settings');
        await tap('Notifications');
        expect(find.text('Inbox'), findsOneWidget);
        await tap('Preferences');
        expect(find.text('This device'), findsOneWidget);
        await t.tap(find.widgetWithText(Tab, 'Assistant'));
        await t.pumpAndSettle();
        expect(find.text('Choose how to run your assistant'), findsOneWidget);
        await tap('Notifications');
        expect(find.text('This device'), findsOneWidget);
        await tap('Account');
        await tap('Sign-in tokens');
        expect(
          find.descendant(
            of: find.byType(TokenLogin),
            matching: find.text('Mimir'),
          ),
          findsOneWidget,
        );
        await tap('Add a workspace');
        await t.enterText(find.byType(TextField), fixture(44));
        await t.pumpAndSettle();
        await tap('Verify and add workspace');
        expect(find.text('DFM'), findsOneWidget);
        await tap('Continue as alex');
        await tap('Confirm');
        expect(
          t.widget<Home>(find.byType(Home)).api.tokenProjects,
          hasLength(2),
        );
        await tap('Settings');
        await tap('Sign out');
        await tap('Cancel');
        expect(find.text('Signed in as'), findsOneWidget);
        await tap('Sign out');
        await tap('Confirm');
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
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.enterText(field, 'invalid');
    await tester.tap(find.byTooltip('Show token'));
    await tester.pump();
    expect(tester.widget<TextField>(field).obscureText, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(tester.widget<TextField>(field).obscureText, isTrue);
    await tester.tap(find.byTooltip('Show token'));
    await tester.pump();
    await tester.tap(find.byTooltip('Hide token'));
    await tester.pump();
    expect(tester.widget<TextField>(field).obscureText, isTrue);
    await tester.tap(find.text('Verify and add workspace'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(find.text('Enter a UCloud platform API token.'), findsOneWidget);
  });

  testWidgets(
    'scanning reports the count, verifies without a form and pins Continue',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(340, 540);
      addTearDown(t.view.reset);
      final initial = PlatformCloud();
      addTearDown(initial.close);
      // HTTP-only fixture. Stream behavior is covered in events_test.
      SharedPreferences.setMockInitialValues({'workspace.refreshSeconds': 0});
      final transport = _Transport();
      await HttpOverrides.runZoned(() async {
        await t.pumpWidget(
          MaterialApp(
            home: TokenLogin(
              current: initial,
              scan: true,
              scanner: (_) async => bundle([42, 44]),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.byType(TextField), findsNothing);
        expect(find.text('Received 2 API tokens'), findsOneWidget);
        expect(find.text('2 workspaces verified'), findsOneWidget);
        expect(find.text('Continue as alex').hitTestable(), findsOneWidget);
        expect(transport.sent, hasLength(6));
      }, createHttpClient: (_) => transport);
    },
  );
  testWidgets(
    '55 workspaces leave the account action visible while scrolling',
    (t) async {
      await t.binding.setSurfaceSize(const Size(390, 720));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = PlatformCloud();
      addTearDown(api.close);
      for (var id = 1; id <= 55; id++) {
        api.add(await verify(id, [metadata(id, 'p$id')]));
      }
      await t.pumpWidget(MaterialApp(home: TokenLogin(current: api)));
      await t.pumpAndSettle();
      final button = find.text('Continue as alex').hitTestable();
      final y = t.getCenter(button);
      await t.drag(find.byType(SingleChildScrollView), const Offset(0, -2700));
      await t.pumpAndSettle();
      expect(t.getCenter(button), y);
      expect(find.text('55 workspaces verified').hitTestable(), findsNothing);
    },
  );
  testWidgets(
    'login offers verified access directly and preserves unverified credentials',
    (t) async {
      // HTTP-only fixture. Stream behavior is covered in events_test.
      SharedPreferences.setMockInitialValues({'workspace.refreshSeconds': 0});
      final transport = _Transport();
      final messenger = t.binding.defaultBinaryMessenger;
      final saved = [fixture(42), fixture(99)];
      String? written;
      messenger.setMockMethodCallHandler(loginChannel, (call) async {
        if (call.method == 'loadPlatform') return jsonEncode(saved);
        if (call.method == 'savePlatform') written = call.arguments as String;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(loginChannel, null));
      if (!Platform.isMacOS) {
        await CredentialStore.workspaces.write(jsonEncode(saved));
      }
      await HttpOverrides.runZoned(() async {
        await t.pumpWidget(const UCloud(home: Entry()));
        await t.pumpAndSettle();
        expect(find.text('1 of 2 workspaces verified'), findsOneWidget);
        await t.tap(find.text('Continue as alex'));
        await t.pumpAndSettle();
        final api = t.widget<Home>(find.byType(Home)).api as PlatformCloud;
        expect(api.connected, hasLength(1));
        expect(api.issues, [TokenIssue.unverified]);
        await api.saveTokens();
        expect(
          jsonDecode(written ?? (await CredentialStore.workspaces.read())!),
          saved,
        );
      }, createHttpClient: (_) => transport);
    },
  );

  testWidgets(
    'a failed transfer keeps the previous account intact and offers retry',
    (t) async {
      final api = PlatformCloud()..add(await verify(42, [metadata(42, 'm')]));
      addTearDown(api.close);
      await HttpOverrides.runZoned(() async {
        await t.pumpWidget(
          MaterialApp(
            home: TokenLogin(
              current: api,
              scan: true,
              scanner: (_) async => bundle([44, 99]),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('Received 2 API tokens'), findsOneWidget);
        expect(find.text('Retry verification'), findsOneWidget);
        expect(find.text('Mimir'), findsOneWidget);
        expect(find.text('DFM'), findsNothing);
        expect(find.byType(TextField), findsNothing);
        expect(find.textContaining(bundle([44, 99])), findsNothing);
      }, createHttpClient: (_) => _Transport());
    },
  );
  test(
    'replacement cannot change workspace and drafts leave the original intact',
    () async {
      await HttpOverrides.runZoned(() async {
        final original = PlatformCloud()
          ..add(await verify(42, [metadata(42, 'm')]));
        final api = original.draft();
        addTearDown(original.close);
        addTearDown(api.close);
        final old = api.connected.single;
        await expectLater(
          api.importTransfer(fixture(44), replace: old),
          throwsA(isA<Problem>()),
        );
        expect(api.connected.single, same(old));
        await api.importTransfer(fixture(42), replace: old);
        expect(api.connected.single, isNot(same(old)));
        expect(original.connected.single, same(old));
      }, createHttpClient: (_) => _Transport());
    },
  );

  testWidgets(
    'save choice survives reconnects, and cancelling leaves it unchanged',
    (t) async {
      final api = PlatformCloud()..add(await verify(42, [metadata(42, 'm')]));
      addTearDown(api.close);
      final messenger = t.binding.defaultBinaryMessenger;
      var writes = 0;
      messenger.setMockMethodCallHandler(loginChannel, (call) async {
        if (call.method == 'savePlatform') writes++;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(loginChannel, null));
      await t.pumpWidget(const MaterialApp(home: Scaffold()));
      final nav = t.state<NavigatorState>(find.byType(Navigator));
      final checkbox = find.byType(CheckboxListTile);
      Future<void> connect(
        bool expected, {
        bool toggle = false,
        bool cancel = false,
      }) async {
        final result = nav.push<PlatformCloud>(
          MaterialPageRoute(builder: (_) => TokenLogin(current: api)),
        );
        await t.pumpAndSettle();
        expect(t.widget<CheckboxListTile>(checkbox).value, expected);
        if (toggle) {
          await t.tap(checkbox);
          await t.pumpAndSettle();
        }
        if (cancel) {
          nav.pop();
        } else {
          await t.tap(find.text('Continue as alex'));
        }
        await t.pumpAndSettle();
        final session = await result;
        if (cancel) {
          expect(session, isNull);
        } else {
          expect(session!.remembered, toggle ? !expected : expected);
          session.close();
        }
      }

      await connect(true, toggle: true);
      await connect(false, toggle: true, cancel: true);
      await connect(false);
      expect(writes, 0);
      expect(await CredentialStore.workspaces.read(), isNull);
      await connect(false, toggle: true);
      await CredentialStore.workspaces.delete();
      await connect(true);
      if (Platform.isMacOS) expect(writes, 2);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().map(prefs.get), [true]);
    },
  );
}
