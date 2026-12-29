import 'package:flutter/material.dart';
import 'package:ucloud_app/ssh/portable_keys.dart';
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
    if (path == 'ssh/browse' && body == null) {
      return {
        'items': [
          for (final request in sent.where((e) => e['path'] == 'ssh'))
            {
              'id': '1',
              'owner': user,
              'specification': request['body']['items'].first,
            },
        ],
      };
    }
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
  late String fixture;
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    fixture = await generatePortableKey();
  });
  test(
    'Keychain is scoped to account and invalid imports are rejected',
    () async {
      final key = await DeviceKey.inspect(fixture);
      final ring = KeyRing('test');
      await ring.put(key, fixture);
      expect((await ring.list()).single.fingerprint, key.fingerprint);
      expect(await KeyRing('other').list(), isEmpty);
      await expectLater(ring.put(key, 'malformed'), throwsA(isA<Problem>()));
      expect(await ring.read(key), fixture);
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
      await t.scrollUntilVisible(
        find.text('Register on UCloud'),
        -100,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await t.pumpAndSettle();
      await tap('Register on UCloud');
      await tap('Cancel');
      expect(api.sent, isEmpty);
      await tap('Register on UCloud');
      await tap('Register');
      expect(find.text('Register on UCloud'), findsNothing);
      expect(find.text('Send key'), findsOneWidget);
      await t.tap(find.text('Registered on UCloud').first);
      await t.pumpAndSettle();
      expect(find.text('Private key available on this device'), findsOneWidget);
      expect(find.text('Send key'), findsNothing);
      expect(find.text('Revoke'), findsOneWidget);
      final key = (await KeyRing('tester').list()).single;
      expect(api.sent.single, {
        'path': 'ssh',
        'project': 'project',
        'body': {
          'items': [
            {
              'title': 'DFM UCloud ${key.fingerprint.substring(7, 19)}',
              'key': key.public,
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
        term.toggle(ShellModifier.ctrl);
        term.keyInput(TerminalKey.values[TerminalKey.keyA.index + i - 1]);
        expect(out.toString().codeUnits.last, i);
      }
    },
  );
}
