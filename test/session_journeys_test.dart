import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth_platform_interface/local_auth_platform_interface.dart';
import 'package:ucloud_app/apple_transport.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/device_auth.dart';
import 'package:ucloud_app/interactive.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/ssh/native_session.dart';
import 'package:ucloud_app/ssh_target.dart';

import 'fixture_controls.dart';
import 'frame_fixture.dart';

class _Auth extends LocalAuthPlatform {
  final reasons = <String>[];
  Object? failure;
  @override
  Future<bool> authenticate({
    required String localizedReason,
    required Iterable<AuthMessages> authMessages,
    AuthenticationOptions options = const AuthenticationOptions(),
  }) async {
    reasons.add(localizedReason);
    if (failure != null) throw failure!;
    return true;
  }
}

class _Wire {
  final stream = StreamController<dynamic>();
  final sent = <Object>[];
  Future<InteractiveWire> connect(Uri uri) async {
    expectSync(uri.host, 'fixture.invalid');
    return (
      events: stream.stream,
      send: (v) async {
        sent.add(v);
      },
      close: () {
        stream.close();
      },
    );
  }
}

class _Machines extends Preview {
  final streams = <String, StreamController<dynamic>>{};
  @override
  Future<JobFeed> follow(String? project, String id) async {
    expectSync(project, 'lab');
    final c = streams[id] = StreamController<dynamic>();
    return (
      messages: c.stream,
      close: () {
        c.close();
      },
    );
  }

  void update(String id, String project, String output) {
    streams[id]!.add(
      jsonEncode({
        'payload': {
          'initialJob': {
            'id': id,
            'owner': {'project': project},
            'status': {'state': 'RUNNING'},
          },
          'log': [
            {'stdout': output},
          ],
        },
      }),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Device verification passes the reason, respects cancellation and fails closed', () async {
    final original = LocalAuthPlatform.instance;
    addTearDown(() => LocalAuthPlatform.instance = original);
    final auth = _Auth();
    LocalAuthPlatform.instance = auth;
    expect(await authenticateStartup('Startup'), isTrue);
    for (final code in [
      LocalAuthExceptionCode.userCanceled,
      LocalAuthExceptionCode.systemCanceled,
    ]) {
      auth.failure = LocalAuthException(code: code);
      expect(await authenticateKeyCopy('Copy'), isFalse);
    }
    auth.failure = StateError('unavailable');
    await expectLater(authenticateStartup('Retry'), throwsA(isA<Problem>()));
    expect(auth.reasons, ['Startup', 'Copy', 'Copy', 'Retry']);
  }, skip: Platform.isLinux);

  testWidgets(
    'Native SSH bridge verifies, forwards input and closes once on end',
    (t) async {
      const channel = MethodChannel('ucloud/apple');
      final messenger = t.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (c) async {
        calls.add(c);
        return true;
      });
      Future<void> emit(String event, [Object? value]) async {
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(
            MethodCall(event, [calls.first.arguments['id'], value]),
          ),
          (_) {},
        );
        await t.pump();
      }

      final target = SshTarget.parse('ssh -p 2222 fixture.invalid')!;
      for (final reject in [false, true]) {
        calls.clear();
        final session = NativeSession((_) async {
          if (reject) throw StateError('unavailable');
          return true;
        });
        final data = session.stdout.toList();
        final start = session.start(target, 'fixture', null, null, '', 80, 24);
        await t.pump();
        expect(calls.single.arguments['port'], 2222);
        await emit('tcp');
        await emit('verify', 'fixture');
        expect(calls.last.arguments['ok'], !reject);
        if (reject) {
          final check = expectLater(start, throwsStateError);
          await emit('end', 'host');
          await check;
          expect(session.status, 'host');
        } else {
          await emit('authenticated');
          await emit('ready');
          await start;
          session.write('A');
          session.resize(100, 30);
          await emit('data', Uint8List.fromList([65]));
          expect(calls.last.arguments['rows'], 30);
          await emit('end');
        }
        session.close();
        expect(calls.where((c) => c.method == 'close'), hasLength(1));
        expect(
          await data,
          reject
              ? []
              : [
                  [65],
                ],
        );
      }
    },
  );

  testWidgets(
    'Stack selects each machine, rejects foreign data and reconnects only on request',
    (t) async {
      final api = _Machines();
      await t.pumpWidget(
        MaterialApp(
          home: StackProgress(api, 'lab', [
            {'id': '1'},
            {'id': '2'},
          ]),
        ),
      );
      await t.pump();
      api.update('1', 'lab', 'First output');
      api.update('2', 'other', 'Wrong scope');
      await t.pumpAndSettle();
      expect(find.text('First output'), findsOneWidget);
      await t.runAsync(() => Future<void>.delayed(Duration.zero));
      await t.pumpAndSettle();
      expect(find.byTooltip('Reconnect'), findsOneWidget);
      expect(api.streams['2']!.isClosed, isTrue);
      await t.tapControl(find.textContaining('Machine #2'));
      expect(find.text('Waiting for output'), findsOneWidget);
      await t.tapControl(find.byTooltip('Reconnect'));
      api.update('2', 'lab', 'Second output');
      await t.pumpAndSettle();
      expect(find.text('Second output'), findsOneWidget);
      expect(find.text('Stream ended'), findsNothing);
      await t.pumpWidget(const SizedBox());
      expect(api.streams.values.every((s) => s.isClosed), isTrue);
    },
  );

  testWidgets(
    'Provider terminal initializes, forwards Enter and removes controls on disconnect',
    (t) async {
      final wire = _Wire();
      final shell = ProviderShell(
        {
          'providerId': 'test',
          'providerDomain': 'https://fixture.invalid',
          'session': {'type': 'shell', 'sessionIdentifier': 'fixture'},
        },
        'lab',
        'user',
      );
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProviderTerminal(shell, () => true, connect: wire.connect),
          ),
        ),
      );
      await t.pump();
      Json payload(Object v) => jsonDecode(v as String)['payload'];
      expect(payload(wire.sent.first)['type'], 'initialize');
      wire.stream.add(
        jsonEncode({
          'type': 'message',
          'streamId': '0',
          'payload': {'data': 'ready'},
        }),
      );
      await t.pump();
      await t.tapControl(find.text('Enter'));
      await t.pump();
      expect(payload(wire.sent.last), {'type': 'input', 'data': '\r'});
      wire.stream.add('malformed');
      await t.pump();
      await t.pump();
      expect(find.textContaining('Provider terminal closed'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      expect(wire.stream.isClosed, isTrue);
    },
  );

  testWidgets('Desktop pointer, pan lock, keyboard and disconnected state', (
    t,
  ) async {
    final wire = _Wire();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProviderDesktop(
            {
              'providerDomain': 'https://fixture.invalid',
              'session': {
                'type': 'vnc',
                'jobId': '5',
                'rank': 1,
                'url': '/session',
              },
            },
            '5',
            1,
            () => true,
            connect: wire.connect,
          ),
        ),
      ),
    );
    wire.stream.add(Uint8List.fromList(frameFixture()));
    for (
      var i = 0;
      i < 40 && find.text('Pan and zoom').evaluate().isEmpty;
      i++
    ) {
      await t.pump();
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    await t.pump();
    expect(find.text('Pan and zoom'), findsOneWidget);
    await t.tap(find.byType(RawImage));
    await t.pump();
    expect((wire.sent.last as List).take(2), [5, 0]);
    await t.tapControl(find.text('Pan and zoom'));
    final length = wire.sent.length;
    await t.tap(find.byType(RawImage));
    expect(wire.sent, hasLength(length));
    await t.tapControl(find.text('Enter'));
    expect(wire.sent.last, [4, 0, 0, 0, 0, 0, 255, 13]);
    await t.tapControl(find.text('Type text'));
    await t.enterText(find.byType(TextField), 'Æ');
    await t.tapControl(find.text('Send'));
    expect(wire.sent.last, [4, 0, 0, 0, 0, 0, 0, 198]);
    wire.stream.close();
    await t.pumpAndSettle();
    expect(find.textContaining('Remote desktop disconnected'), findsOneWidget);
  });
}
