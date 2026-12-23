import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/ssh/identities.dart';
import 'package:ucloud_app/ssh/key_manager.dart';
import 'package:ucloud_app/ssh/keyboard.dart';
import 'package:ucloud_app/ssh/viewport.dart';
import 'package:xterm/xterm.dart';

class _Fixture extends Cloud {
  _Fixture() : super('', origin: 'http://fixture.invalid') {
    user = 'tester';
  }
  final sent = <Json>[];
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    sent.add({'path': path, 'project': project, 'body': body});
    return {
      'responses': [
        {'id': '1'},
      ],
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final public = 'ssh-ed25519 ${base64.encode(List.filled(51, 5))}';
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('ucloud/apple'),
          (call) async => switch (call.method) {
            'generateKey' => 'synthetic',
            'publicKey' => call.arguments['pem'] == 'synthetic' ? public : null,
            _ => null,
          },
        );
  });
  test(
    'Keychain is scoped to account and invalid imports are rejected',
    () async {
      final key = await DeviceKey.inspect('synthetic');
      final ring = KeyRing('test');
      await ring.put(key, 'synthetic');
      expect((await ring.list()).single.fingerprint, key.fingerprint);
      expect(await KeyRing('other').list(), isEmpty);
      await expectLater(ring.put(key, 'malformed'), throwsA(isA<Problem>()));
      expect(await ring.read(key), 'synthetic');
      await ring.put(key, null);
      expect(await ring.list(), isEmpty);
      final api = _Fixture()..user = 'other';
      await expectLater(
        key.register(api, 'tester', null),
        throwsA(isA<ExpiredSession>()),
      );
      expect(api.sent, isEmpty);
    },
  );
  testWidgets(
    'Save and register are independent decisions. Only public material is sent.',
    (t) async {
      final api = _Fixture();
      await t.pumpWidget(
        MaterialApp(home: KeyManager(api, 'project', 'Fixture')),
      );
      await t.pumpAndSettle();
      Future<void> tap(String text) async {
        await t.ensureVisible(find.text(text));
        await t.pumpAndSettle();
        await t.tap(find.text(text));
        await t.pumpAndSettle();
      }

      await tap('Generate device key');
      await tap('Cancel');
      expect(await KeyRing('tester').list(), isEmpty);
      await tap('Generate device key');
      await tap('Save key');
      await t.drag(find.byType(ListView), const Offset(0, -450));
      await t.pumpAndSettle();
      await tap('Register public key');
      await tap('Cancel');
      expect(api.sent, isEmpty);
      await tap('Register public key');
      await tap('Register');
      final key = (await KeyRing('tester').list()).single;
      expect(api.sent.single, {
        'path': 'ssh',
        'project': 'project',
        'body': {
          'items': [
            {
              'title': 'DFM UCloud ${key.fingerprint.substring(7, 19)}',
              'key': public,
            },
          ],
        },
      });
    },
  );
  testWidgets(
    'Ctrl applies once, cancels and works with mobile text and arrows',
    (t) async {
      final out = StringBuffer();
      final term = ShellTerminal()..onOutput = out.write;
      await t.pumpWidget(MaterialApp(home: Scaffold(body: KeyBar(term))));
      Future<void> arm() async {
        await t.tap(find.text('Ctrl'));
        await t.pump();
      }

      await arm();
      term.textInput('r');
      term.textInput('x');
      await arm();
      term.keyInput(TerminalKey.keyZ);
      await arm();
      term.textInput('\x1b[A');
      await arm();
      await arm();
      term.textInput('z');
      expect(out.toString(), '\x12x\x1a\x1b[1;5Az');
      for (var i = 1; i <= 26; i++) {
        term.ctrl.value = true;
        term.keyInput(TerminalKey.values[TerminalKey.keyA.index + i - 1]);
        expect(out.toString().codeUnits.last, i);
      }
    },
  );
}
