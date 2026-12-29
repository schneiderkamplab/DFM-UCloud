import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/ucx.dart';

import 'fixture_controls.dart';
import 'provider_codec.dart' as codec;
import 'workspace_fixture.dart';

void main() {
  test(
    'UCX uses byte-counted uvarints for strings but 32-bit collection sizes',
    () {
      final client = UcxSession()..ready = true;
      expect(client.hello().skip(17), [2, 123, 125]);
      expect(client.click('æ' * 64).skip(17).take(4), [128, 1, 195, 166]);
      expect(client.click('a' * 16384).skip(17).take(3), [128, 128, 1]);
      client.receive([
        ...codec.header(19),
        0,
        0,
        0,
        1,
        1,
        97,
        4,
        128,
        1,
        ...List.filled(128, 97),
      ]);
      expect(client.model['a'], 'a' * 128);
      for (final invalid in [
        [128],
        [128, 128, 128, 128, 0],
        [254, 1, 97],
      ]) {
        expect(
          () => client.receive([...codec.header(22), ...invalid]),
          throwsFormatException,
        );
      }
      expect(client.model['a'], 'a' * 128);
    },
  );
  test('Unindexed stream placeholders are replaced without overwriting an earlier turn', () {
    final client = UcxSession();
    client.model.addAll({
      'currentThreadId': 'chat',
      'chat.streamingThreadId': 'chat',
      'chat.messages': [
        {'role': 'user', 'synthetic': true},
        {'role': 'assistant', 'content': 'Keep', 'messageIndex': 1},
        {'role': 'assistant', 'content': ''},
      ],
      'chat.streamingMessages': [
        {'role': 'assistant', 'content': 'New', 'messageIndex': 2},
      ],
    });
    expect(client.messages.map((e) => e['content']), ['Keep', 'New']);
  });

  test(
    'Late deltas do not overwrite a newer snapshot or append a repeated chunk',
    () {
      final session = UcxSession();
      List<int> frame(int op, int seq) => [
        op,
        ...codec.count(0),
        ...codec.count(seq),
        ...List.filled(8, 0),
      ];
      session.receive([
        ...frame(18, 1),
        ...codec.text('view'),
        ...codec.fixtureNode('root', 'box'),
        ...codec.fixtureMap({'currentThreadId': 'first'}),
      ]);
      session.receive([
        ...frame(19, 5),
        ...codec.fixtureMap({'currentThreadId': 'second'}),
      ]);
      expect(
        () => session.receive([
          ...frame(19, 4),
          ...codec.fixtureMap({'currentThreadId': 'first'}),
        ]),
        throwsFormatException,
      );
      expect(session.model['currentThreadId'], 'second');
      final chunk = [
        ...frame(22, 6),
        ...codec.text('partial'),
        ...codec.text('once'),
      ];
      session.receive(chunk);
      expect(() => session.receive(chunk), throwsFormatException);
      expect(session.model['partial'], 'once');
    },
  );

  test('Only a matching appended user turn acknowledges a pending prompt', () {
    final session = UcxSession();
    final list = [
      {'role': 'user', 'content': 'match'},
    ];
    session.model['chat.messages'] = list;
    expect(session.acceptedPrompt('match', 1), isFalse);
    list.add({'role': 'assistant', 'content': 'match'});
    expect(session.acceptedPrompt('match', 1), isFalse);
    list.add({'role': 'user', 'content': 'matching a different prompt'});
    expect(session.acceptedPrompt('match', 1), isFalse);
    list.add({
      'role': 'user',
      'content':
          'match\n<attachment name="readme.txt">\nexample\n</attachment>',
    });
    expect(session.acceptedPrompt('match', 1), isTrue);
  });

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  registerBackgroundReview();
  testWidgets(
    'No AI quota keeps personal Assistant available and recovers on refresh',
    (t) async {
      final api = WorkspaceFixture()..locked = true;
      await t.pumpWidget(MaterialApp(home: Home(api, () {})));
      await t.pumpAndSettle();
      final dynamic home = t.state(find.byType(Home));
      home.goSpace('nlp', 'Test workspace', 4);
      await t.pumpAndSettle();
      await _tap(t, 'AI');
      expect(find.text('Personal Assistant'), findsOneWidget);
      expect(find.text('Choose workspace'), findsOneWidget);
      await _tap(t, 'Choose workspace');
      expect(find.text('My workspace'), findsWidgets);
      await _tap(t, 'My workspace');
      expect(home.project, isNull);
      expect(find.text('Choose workspace'), findsOneWidget);
      api.locked = false;
      await _tap(t, 'Retry');
      await _tap(t, 'Workspace chat');
      await _tap(t, 'Choose model for new chat');
      expect(find.text('Fixture model'), findsOneWidget);
      expect(api.channels, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

  Future<void> menu(WidgetTester t, String entry) async {
    await t.tap(find.byTooltip('Actions').last);
    await t.pumpAndSettle();
    await t.tap(find.text(entry).last);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
  }

  testWidgets('Rename and delete wait for matching provider receipts', (
    t,
  ) async {
    final api = WorkspaceFixture();
    recordFor(String name) => {'id': 'test', 'title': name};
    api.chatState['threads'] = [recordFor('Original')];
    await _open(t, api);
    Future<void> approve(String action) async {
      await t.tap(find.widgetWithText(FilledButton, action).last);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.pump();
      expect(find.textContaining('Waiting for the provider'), findsOneWidget);
    }

    await menu(t, 'Rename');
    await t.enterText(find.byType(TextFormField).last, 'Revised');
    await _tap(t, 'Continue');
    await approve('Rename');
    api.patch({
      'threads': [recordFor('Original')],
    });
    await t.pump();
    expect(find.textContaining('Waiting for the provider'), findsOneWidget);
    api.patch({
      'threads': [recordFor('Revised')],
    });
    await t.pumpAndSettle();
    await menu(t, 'Delete');
    expect(find.textContaining('Revised'), findsOneWidget);
    await approve('Delete');
    api.patch({
      'threads': [],
      'currentThreadId': 'another',
      'chat.messages': [
        {'role': 'assistant', 'content': 'Private replacement'},
      ],
    });
    await t.pumpAndSettle();
    expect(find.textContaining('Private replacement'), findsNothing);
    expect(find.byTooltip('Send'), findsNothing);
    expect(api.events, ['openThread', 'renameThreadFromMenu', 'deleteThread']);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('A changed model list cannot apply a stale selection', (t) async {
    final api = WorkspaceFixture();
    await _open(t, api);
    api.patch({
      'models': [
        {
          'name': 'other',
          'title': 'Other model',
          'capabilities': ['TextGeneration'],
        },
      ],
    });
    await t.pumpAndSettle();
    await menu(t, 'Choose model');
    api.patch({'models': []});
    await t.pumpAndSettle();
    await _tap(t, 'Other model');
    expect(api.events, ['openThread']);
    expect(find.textContaining('Model choices changed'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'A changed provider cannot inherit a pending draft or cleanup references',
    (t) async {
      final api = WorkspaceFixture();
      await _open(t, api);
      await t.enterText(find.byType(TextField).last, 'Keep the draft');
      api.address = 'https://alternate.invalid/inference/playground';
      api.channels.single.close();
      await t.pumpAndSettle();
      await _tap(t, 'Disconnected · Reload without resending');
      await _tap(t, 'Reconnect');
      expect(api.channels, hasLength(1));
      expect(find.text('Keep the draft'), findsOneWidget);
      expect(find.textContaining('provider address changed'), findsWidgets);
      api.address = 'wss://example.invalid/inference/playground';
      await _tap(t, 'Disconnected · Reload without resending');
      await _tap(t, 'Reconnect');
      expect(find.text('Keep the draft'), findsOneWidget);
      expect(api.events, ['openThread', 'openThread']);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'An unrelated update and a different thread leave the original prompt recoverable',
    (t) async {
      final api = WorkspaceFixture();
      await _open(t, api);
      await t.enterText(find.byType(TextField).last, 'Original request');
      await t.tap(find.byTooltip('Send'));
      await t.pump();
      api.patch({
        'chat.messages': [
          {'role': 'assistant', 'content': 'Older answer'},
        ],
      });
      await t.pump();
      api.patch({
        'currentThreadId': 'elsewhere',
        'chat.messages': [
          {'role': 'assistant', 'content': 'Wrong conversation'},
        ],
      });
      await t.pumpAndSettle();
      expect(find.textContaining('Wrong conversation'), findsNothing);
      await _tap(t, 'Disconnected · Reload without resending');
      await _tap(t, 'Reconnect');
      await _tap(t, 'Delivery unknown · Review previous prompt');
      await _tap(t, 'Restore text');
      expect(find.text('Original request'), findsOneWidget);
      expect(api.events, ['openThread', 'chatComposer', 'openThread']);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'New thread binds on prompt receipt and stops only the active response once',
    (t) async {
      final api = WorkspaceFixture();
      await _open(t, api);
      await menu(t, 'New chat');
      api.patch({'currentThreadId': '', 'chat.messages': []});
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).last, 'First');
      await t.tap(find.byTooltip('Send'));
      await t.pump();
      final messages = [
        {'role': 'user', 'content': 'First'},
        {'role': 'assistant', 'content': '', 'messageIndex': 1},
      ];
      api.patch({
        'currentThreadId': 'new-id',
        'chat.loading': true,
        'chat.messages': messages,
        'chat.streamingThreadId': 'new-id',
        'chat.streamingMessages': [
          {'role': 'assistant', 'messageIndex': 1, 'content': 'Partial answer'},
        ],
      });
      await t.pump(const Duration(milliseconds: 100));
      expect(
        find.textContaining('Partial answer', findRichText: true),
        findsWidgets,
      );
      final stop = find.byTooltip('Stop response');
      await t.tap(stop);
      await t.pump();
      await t.tap(stop, warnIfMissed: false);
      await t.pump();
      expect(api.events, [
        'openThread',
        'newThread',
        'chatComposer',
        'chatComposerStop',
      ]);
      api.patch({
        'chat.loading': false,
        'chat.streamingThreadId': '',
        'chat.messages': [
          messages.first,
          {...messages.last, 'content': 'Response stopped'},
        ],
      });
      await t.pumpAndSettle();
      expect(find.textContaining('Delivery unknown'), findsNothing);
      await menu(t, 'Retry response');
      expect(api.events.last, 'regenerateChat');
      api.channels.single.close();
      await t.pumpAndSettle();
      expect(api.events.where((e) => e == 'regenerateChat'), hasLength(1));
      await t.pumpWidget(const SizedBox());
    },
  );
}

Future<void> _tap(WidgetTester t, String label) =>
    t.tapControl(find.text(label).first);
Future<void> _open(WidgetTester t, WorkspaceFixture api) async {
  await t.pumpWidget(MaterialApp(home: Home(api, () {})));
  await t.pumpAndSettle();
  final dynamic home = t.state(find.byType(Home));
  home.goSpace('nlp', 'Test workspace', 4);
  await t.pumpAndSettle();
  for (final l in [
    'AI',
    'Workspace chat',
    'Test conversation',
    'Open workspace chat',
  ]) {
    await _tap(t, l);
  }
}

void registerBackgroundReview() {
  Future<void> waitForThread(
    WidgetTester t,
    WorkspaceFixture api,
    int count,
  ) async {
    for (var i = 0; i < 50 && api.events.length < count; i++) {
      await t.pump(const Duration(milliseconds: 80));
    }
    expect(api.events, List.filled(count, 'openThread'));
  }

  Future<void> resume(WidgetTester t) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await t.pumpAndSettle();
  }

  testWidgets(
    'Background return rechecks the wallet without replay or losing a draft',
    (t) async {
      final api = WorkspaceFixture();
      await _open(t, api);
      await waitForThread(t, api, 1);
      await t.enterText(find.byType(TextField).last, 'Review before sending');
      await resume(t);
      expect(api.channels.single.isClosed, isFalse);
      expect(find.text('Review before sending'), findsOneWidget);
      api.locked = true;
      await resume(t);
      expect(api.channels.single.isClosed, isTrue);
      expect(
        find.textContaining('Could not verify AI allowance'),
        findsOneWidget,
      );
      expect(api.events, ['openThread']);
      api.locked = false;
      await _tap(t, 'Disconnected · Reload without resending');
      await _tap(t, 'Reconnect');
      await waitForThread(t, api, 2);
      expect(find.text('Review before sending'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Changing account in the background hides the previous draft', (
    t,
  ) async {
    final api = WorkspaceFixture();
    await _open(t, api);
    await waitForThread(t, api, 1);
    await t.enterText(find.byType(TextField).last, 'Private draft');
    api.user = 'different';
    await resume(t);
    expect(find.text('Private draft'), findsNothing);
    expect(
      find.textContaining('Account or workspace changed.'),
      findsOneWidget,
    );
    expect(api.channels.single.isClosed, isTrue);
    expect(api.events, ['openThread']);
    await t.pumpWidget(const SizedBox());
  });
}
