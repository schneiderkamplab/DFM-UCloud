import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:ucloud_app/chat_model.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';

class _Model extends ChatProfile {
  _Model() : super('https://example.invalid/v1', 'fixture', '');
  final requests = <Json>[];
  @override
  Future<Json> request([Json? payload]) async {
    requests.add(payload!);
    final ask =
        payload['tools'] != null && payload['messages'].last['role'] == 'user';
    return {
      'choices': [
        {
          'message': {
            'content': ask ? '' : 'Done',
            if (ask)
              'tool_calls': [
                {
                  'id': 'directory',
                  'type': 'function',
                  'function': {'name': 'ucloud_projects', 'arguments': '{}'},
                },
              ],
          },
        },
      ],
    };
  }
}

void main() {
  late Cloud api;
  late String key;
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    api = Cloud('')..user = 'tester';
    key = '${ChatProfile.key(api.user)}.history';
    await ChatProfile(
      'https://example.invalid/v1',
      'fixture',
      '',
    ).save(api.user);
  });
  Widget app(Cloud client) => MaterialApp(
    home: AssistantChat(client, {'a': 'Lab'}, 'a', null, (_, _, _) {}),
  );

  testWidgets(
    'Restored long chat stays lazy and holds its place during a new reply',
    (t) async {
      await ChatProfile.storage.write(
        key: key,
        value: jsonEncode({
          'updated': DateTime.now().toIso8601String(),
          'lines': [
            for (int i = 0; i < 100; i++)
              {'role': 'You', 'text': 'Question number $i'},
          ],
        }),
      );
      await t.pumpWidget(app(api));
      await t.pumpAndSettle();
      final dynamic chat = t.state(find.byType(AssistantChat));
      final ScrollController scroll = chat.scroll;
      expect(
        find.textContaining('Question number').evaluate().length,
        lessThan(35),
      );
      scroll.jumpTo(1600);
      await t.pumpAndSettle();
      final pos = scroll.offset;
      chat.addLine('Assistant', 'Additional reply');
      await t.pumpAndSettle();
      expect(scroll.offset, pos);
      expect(find.text('Earlier messages excluded'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Scope shows read-only, automatic actions and expiry without making model requests',
    (t) async {
      final model = _Model();
      await t.pumpWidget(
        MaterialApp(
          home: AssistantChat(
            api,
            {'a': 'Lab'},
            'a',
            null,
            (_, _, _) {},
            loadProfile: (_) async => model,
          ),
        ),
      );
      await t.pumpAndSettle();
      final dynamic chat = t.state(find.byType(AssistantChat));
      final choice = (
        details: false,
        notifications: false,
        launches: false,
        stops: false,
        runtime: false,
        grants: false,
        waived: <String>{},
        workspaces: {'a': 'Lab'},
        lifetime: const Duration(seconds: 3),
      );
      chat.grant(choice);
      await t.pumpAndSettle();
      expect(find.textContaining('1 workspace · Read only'), findsOneWidget);
      chat.grant((
        details: false,
        notifications: false,
        launches: false,
        stops: false,
        runtime: true,
        grants: false,
        waived: <String>{'ucloud_extend_job'},
        workspaces: {'a': 'Lab'},
        lifetime: const Duration(seconds: 3),
      ));
      await t.pumpAndSettle();
      expect(find.textContaining('Automatic actions'), findsOneWidget);
      chat.expires = DateTime.now().subtract(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.textContaining('MCP off'), findsOneWidget);
      expect(model.requests, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Desktop migrates a saved chat, switches drafts, renames and confirms deletion',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1080, 800);
      addTearDown(t.view.reset);
      await ChatProfile.storage.write(
        key: key,
        value: jsonEncode({
          'updated': DateTime.now().toIso8601String(),
          'lines': [
            {'role': 'You', 'text': 'Earlier question'},
            {'role': 'Assistant', 'text': 'Saved reply'},
          ],
        }),
      );
      await t.pumpWidget(app(api));
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      final field = find.byType(TextField);
      await t.enterText(field, 'First draft');
      await tap(find.text('New chat'));
      expect(find.text('Saved reply'), findsNothing);
      expect(t.widget<TextField>(field).controller!.text, isEmpty);
      await t.enterText(field, 'Second draft');
      await tap(find.text('Earlier question'));
      expect(find.text('Saved reply'), findsOneWidget);
      expect(t.widget<TextField>(field).controller!.text, 'First draft');
      expect(find.text('Unsent draft'), findsOneWidget);
      await tap(find.byTooltip('Chat options').last);
      await tap(find.text('Rename'));
      await t.enterText(find.byType(TextFormField), 'Resources');
      await tap(find.text('Rename'));
      expect(find.text('Resources'), findsWidgets);
      final raw = await ChatProfile.storage.read(key: key);
      expect(raw, contains('Resources'));
      expect(raw, isNot(contains('draft')));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpWidget(app(Cloud('')..user = api.user));
      await t.pumpAndSettle();
      expect(find.text('Resources'), findsWidgets);
      expect(find.text('Saved reply'), findsOneWidget);
      for (final choice in ['Cancel', 'Delete']) {
        await tap(find.byTooltip('Chat options').first);
        await tap(find.text('Delete'));
        await tap(find.text(choice));
      }
      expect(find.text('Saved reply'), findsNothing);
      expect(
        await ChatProfile.storage.read(key: key),
        isNot(contains('Resources')),
      );
    },
  );

  testWidgets('Phone drawer keeps a draft in this session only', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(340, 750);
    addTearDown(t.view.reset);
    await t.pumpWidget(app(api));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Keep draft');
    await t.tap(find.text('New chat'));
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpWidget(app(api));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Chats'));
    await t.pumpAndSettle();
    expect(find.text('Session only'), findsOneWidget);
    await t.tap(find.text('Unsent draft'));
    await t.pumpAndSettle();
    expect(find.text('Keep draft'), findsOneWidget);
    expect(await ChatProfile.storage.read(key: key), isNull);
  });

  testWidgets(
    'One MCP grant serves every chat with independent messages and global revocation',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1100, 900);
      addTearDown(t.view.reset);
      final model = _Model();
      await t.pumpWidget(
        MaterialApp(
          home: AssistantChat(
            api,
            {'a': 'Lab'},
            'a',
            null,
            (_, _, _) {},
            loadProfile: (_) async => model,
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      Future<void> send(String text) async {
        await t.enterText(find.byType(TextField), text);
        await tap(find.byTooltip('Send'));
      }

      await tap(find.text('Configure MCP access'));
      await tap(find.text('Enable access'));
      await send('Alpha');
      expect(model.requests, hasLength(2));
      final tools = model.requests.first['tools'];
      expect(jsonEncode(tools), contains('ucloud_inspect'));
      expect(jsonEncode(tools), contains('ucloud_check_mount'));
      await tap(find.text('New chat'));
      await send('Beta');
      expect(model.requests, hasLength(4));
      expect(model.requests[2]['tools'], equals(tools));
      expect(
        jsonEncode(model.requests.last['messages']),
        isNot(contains('Alpha')),
      );
      expect(jsonEncode(model.requests.last['messages']), contains('Lab'));
      await tap(find.text('Alpha'));
      await send('Continue');
      expect(model.requests, hasLength(6));
      expect(jsonEncode(model.requests.last['messages']), contains('Alpha'));
      expect(
        jsonEncode(model.requests.last['messages']),
        isNot(contains('Beta')),
      );
      await tap(find.text('Lab'));
      await tap(find.text('Stop access'));
      await tap(find.text('Beta'));
      await send('Plain');
      expect(model.requests.last['tools'], isNull);
      expect(
        jsonEncode(model.requests.last['messages']),
        isNot(contains('Beta')),
      );
    },
  );
}
