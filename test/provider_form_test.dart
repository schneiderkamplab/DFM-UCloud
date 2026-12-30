import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';

import 'provider_codec.dart';
import 'fixture_controls.dart';

class _Fixture extends Preview {
  var incoming = StreamController<dynamic>();
  final sent = <List<int>>[];
  @override
  Future<ProviderChannel> applicationChannel(
    String? project,
    List<int> hello,
  ) async {
    final params = jsonDecode(utf8.decode(hello.skip(18).toList()));
    if (project != 'test' ||
        hello.first != 1 ||
        params.length != 2 ||
        params['name'] != 'app' ||
        params['version'] != '1') {
      throw StateError('Unexpected fixture connection');
    }
    if (incoming.isClosed) incoming = StreamController<dynamic>();
    incoming.add('OK');
    return (
      events: incoming.stream,
      close: () {
        incoming.close();
      },
      send: (frame) async {
        sent.add(frame);
      },
    );
  }
}

void main() {
  testWidgets(
    'Filter a provider table, expand navigation and toggle masked values',
    (t) async {
      final api = _Fixture();
      await t.pumpWidget(
        MaterialApp(
          home: ProviderForm(
            api: api,
            scope: 'test',
            workspace: 'Lab',
            name: 'app',
            version: '1',
            products: const [],
          ),
        ),
      );
      api.incoming.add([
        ...header(18),
        ...text('form'),
        ...fixtureNode(
          'page',
          'form',
          children: [
            fixtureNode(
              'filter',
              'table_filter',
              props: {'stateKey': 'machines'},
            ),
            fixtureNode(
              'list',
              'table',
              path: 'rows',
              props: {
                'stateKey': 'machines',
                'columns': [
                  {'key': 'name', 'value': 'Machine'},
                ],
              },
            ),
            fixtureNode(
              'tree',
              'nav_tree',
              props: {
                'items': [
                  {
                    'id': 'category',
                    'label': 'Systems',
                    'children': [
                      {'id': 'logs', 'label': 'Logs'},
                    ],
                  },
                ],
              },
            ),
            fixtureNode(
              'private',
              'input_secret',
              path: 'field',
              props: {'label': 'Masked'},
            ),
            fixtureNode(
              'link',
              'external_link_button',
              props: {'href': 'http://example.invalid'},
            ),
          ],
        ),
        ...fixtureMap({
          'rows': [
            {'name': 'Alpha'},
            {'name': 'Beta'},
          ],
          'field': 'sample',
        }),
      ]);
      await t.pumpAndSettle();
      expect(find.text('Machine · Alpha'), findsOneWidget);
      expect(find.text('Machine · Beta'), findsOneWidget);
      await t.fillControl(find.byKey(const ValueKey('machines')), 'ALP');
      expect(find.text('Machine · Alpha'), findsOneWidget);
      expect(find.text('Machine · Beta'), findsNothing);
      await t.fillControl(find.byKey(const ValueKey('machines')), 'missing');
      expect(find.text('No matching rows'), findsOneWidget);
      await t.tapControl(find.byIcon(Icons.expand_more).last);
      expect(find.text('Logs'), findsOneWidget);
      expect(find.text('sample'), findsNothing);
      await t.tapControl(find.byTooltip('Show value'));
      expect(find.text('sample'), findsOneWidget);
      await t.tapControl(find.byTooltip('Hide value'));
      expect(find.text('sample'), findsNothing);
      expect(find.text('Website unavailable'), findsOneWidget);
      expect(api.sent, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'A provider shortcut reveals invalid fields and respects review',
    (t) async {
      final api = _Fixture();
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.linux),
          home: ProviderForm(
            api: api,
            scope: 'test',
            workspace: 'Lab',
            name: 'app',
            version: '1',
            products: const [],
          ),
        ),
      );
      api.incoming.add([
        ...header(18),
        ...text('form'),
        ...fixtureNode(
          'host',
          'keyboard_navigation',
          props: {'submitNodeId': 'apply'},
          children: [
            fixtureNode(
              'fold',
              'accordion',
              path: 'groupTitle',
              children: [
                fixtureNode(
                  'field',
                  'input_text',
                  path: 'project',
                  props: {'label': 'Project name', 'required': true},
                ),
              ],
            ),
            fixtureNode('other', 'input_text', path: 'other'),
            fixtureNode(
              'apply',
              'button',
              props: {'label': 'Apply changes', 'disabledPath': 'locked'},
            ),
          ],
        ),
        ...fixtureMap({'groupTitle': 'Advanced settings', 'locked': false}),
      ]);
      await t.pumpAndSettle();
      expect(find.text('Advanced settings'), findsOneWidget);
      expect(find.text('Project name'), findsNothing);
      Future<void> shortcut() async {
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pumpAndSettle();
      }

      await t.tap(find.byType(TextFormField));
      await shortcut();
      expect(find.text('Required'), findsOneWidget);
      expect(api.sent, isEmpty);
      await t.enterText(find.byType(TextFormField).first, 'Project');
      await t.pumpAndSettle();
      await shortcut();
      expect(find.text('Review Apply changes'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      api.incoming.add([
        ...header(19),
        ...fixtureMap({'locked': true}),
      ]);
      await t.pumpAndSettle();
      await t.tap(find.byType(TextFormField).last);
      await shortcut();
      expect(find.text('Review Apply changes'), findsNothing);
      expect(api.sent, hasLength(1));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Guided provider form sends only the reviewed row and step', (
    t,
  ) async {
    final api = _Fixture();
    await t.pumpWidget(
      MaterialApp(
        home: ProviderForm(
          api: api,
          scope: 'test',
          workspace: 'Lab',
          name: 'app',
          version: '1',
          products: const [],
        ),
      ),
    );
    void show() => api.incoming.add([
      ...header(18),
      ...text('form'),
      ...fixtureNode(
        'shell',
        'sidebar_layout',
        children: [
          fixtureNode(
            'setup',
            'tutorial_wizard',
            props: {'step': 0, 'stepCount': 2, 'nextDisabledPath': 'disabled'},
            children: [
              fixtureNode('setup-next', 'tutorial_wizard_action'),
              fixtureNode(
                'group',
                'field_group',
                children: [
                  fixtureNode(
                    'rows',
                    'list',
                    path: 'projects',
                    children: [
                      fixtureNode('title', 'text', path: './name'),
                      fixtureNode(
                        'use',
                        'button',
                        props: {
                          'label': 'Choose',
                          'eventValuePath': './id',
                          'disabledPath': './locked',
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          fixtureNode('logs', 'container_logs', path: 'latest'),
          fixtureNode('job', 'job_logs', props: {'jobId': 'other'}),
          fixtureNode('acl', 'stack_permissions', props: {'stackId': 'other'}),
        ],
      ),
      ...fixtureMap({
        'disabled': true,
        'latest': 'Fixture log',
        'projects': [
          for (int i = 0; i < 26; i++)
            {'name': 'Lab $i', 'id': 'P$i', 'locked': i == 0},
        ],
      }),
    ]);
    show();
    await t.pumpAndSettle();
    expect(find.text('Step 1 of 2'), findsOneWidget);
    expect(
      t
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Next step'),
          )
          .onPressed,
      isNull,
    );
    expect(
      t
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Choose').first,
          )
          .onPressed,
      isNull,
    );
    final next = find.byTooltip('Next items');
    await t.ensureVisible(next);
    await t.pumpAndSettle();
    await t.tap(next);
    await t.pumpAndSettle();
    expect(find.text('Lab 25'), findsOneWidget);
    expect(find.text('Job unavailable in this stack.'), findsOneWidget);
    expect(find.textContaining('Only stack administrators'), findsOneWidget);
    await t.tap(find.text('Choose'));
    await t.pumpAndSettle();
    expect(find.textContaining('Choose · Lab 25'), findsWidgets);
    await t.tap(find.text('Confirm'));
    await t.pump(const Duration(milliseconds: 500));
    expect(api.sent.single.sublist(17), [
      ...text('use'),
      ...text('click'),
      4,
      ...text('P25'),
    ]);
    show();
    await t.pumpAndSettle();
    api.incoming.add([
      ...header(19),
      ...fixtureMap({'disabled': false}),
    ]);
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Next step'));
    await t.pumpAndSettle();
    await t.tap(find.text('Next step'));
    await t.pumpAndSettle();
    await t.tap(find.text('Confirm'));
    await t.pump(const Duration(milliseconds: 500));
    expect(api.sent.last.sublist(17), [
      ...text('setup-next'),
      ...text('click'),
      0,
    ]);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Provider navigation remains inside the current session and supports back',
    (t) async {
      final api = _Fixture();
      await t.pumpWidget(
        MaterialApp(
          home: ProviderForm(
            api: api,
            scope: 'test',
            workspace: 'Lab',
            name: 'app',
            version: '1',
            products: const [],
          ),
        ),
      );
      api.incoming.add([
        ...header(18),
        ...text('form'),
        ...text('launch'),
        ...text('box'),
        ...count(0),
        ...text(''),
        0,
        ...count(2),
        ...text('pages'),
        ...text('router'),
        ...count(0),
        ...text('route'),
        0,
        ...count(0),
        ...text('go'),
        ...text('link'),
        ...count(2),
        ...text('label'),
        4,
        ...text('Show options'),
        ...text('to'),
        4,
        ...text('options'),
        ...text(''),
        0,
        ...count(0),
        ...count(1),
        ...text('route'),
        4,
        ...text(''),
      ]);
      await t.pumpAndSettle();
      await t.tap(find.text('Show options'));
      await t.pumpAndSettle();
      expect(api.sent, hasLength(1));
      expect(
        utf8.decode(api.sent.first, allowMalformed: true),
        contains('options'),
      );
      await t.tap(find.text('Previous page'));
      await t.pumpAndSettle();
      expect(api.sent, hasLength(2));
      expect(find.text('Previous page'), findsNothing);
    },
  );

  testWidgets(
    'A changed schema, private input and switched account cannot restore a previous value',
    (t) async {
      final api = _Fixture();
      await t.pumpWidget(
        MaterialApp(
          home: ProviderForm(
            api: api,
            scope: 'test',
            workspace: 'Lab',
            name: 'app',
            version: '1',
            products: const [],
          ),
        ),
      );
      void show({bool locked = false}) => api.incoming.add([
        ...header(18),
        ...text('form'),
        ...fixtureNode(
          'shell',
          'form',
          children: [
            fixtureNode(
              'name',
              'input_text',
              path: 'name',
              props: {'label': 'Name', 'disabled': locked},
            ),
            fixtureNode(
              'private',
              'input_text',
              path: 'private',
              props: {'label': 'Internal field', 'sensitive': true},
            ),
            fixtureNode('apply', 'button', props: {'label': 'Apply'}),
          ],
        ),
        ...fixtureMap({'name': 'Original', 'private': ''}),
      ]);
      show();
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField).first, 'Previous');
      await t.enterText(find.byType(TextFormField).last, 'Synthetic');
      await t.pumpAndSettle();
      await t.tapControl(find.text('Apply'));
      expect(find.textContaining('Internal field · Hidden'), findsOneWidget);
      expect(find.textContaining('Internal field · Synthetic'), findsNothing);
      await t.tapControl(find.text('Cancel'));
      await api.incoming.close();
      await t.pumpAndSettle();
      await t.tap(find.text('Reconnect without replaying actions'));
      await t.pump();
      show(locked: true);
      await t.pumpAndSettle();
      expect(find.text('No matching editable field'), findsOneWidget);
      expect(
        t
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Review'),
            )
            .onPressed,
        isNull,
      );
      show();
      await t.pumpAndSettle();
      await t.tapControl(find.text('Review'));
      api.user = 'another';
      await t.tapControl(find.text('Confirm'));
      expect(api.sent.map((v) => v.first), [20, 20]);
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final platform in TargetPlatform.values.where(
    (p) => p != TargetPlatform.fuchsia,
  )) {
    registerRestore(platform);
    testWidgets(
      'Interactive launch requires an unchanged reviewed form $platform',
      (t) async {
        final api = _Fixture();
        await t.pumpWidget(
          MaterialApp(
            home: ProviderForm(
              api: api,
              scope: 'test',
              workspace: 'Lab',
              name: 'app',
              version: '1',
              products: const [],
            ),
          ),
        );
        api.incoming.add(mount());
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextFormField), 'Updated');
        await t.pumpAndSettle();
        expect(api.sent.single.first, 20);
        expect(utf8.decode(api.sent.single.sublist(26, 31)), 'field');
        await t.tap(find.text('Start cluster'));
        await t.pumpAndSettle();
        expect(find.textContaining('Updated'), findsWidgets);
        api.incoming.add([
          ...header(19),
          ...count(1),
          ...text('name'),
          4,
          ...text('Changed'),
        ]);
        await t.pumpAndSettle();
        await t.tap(find.text('Confirm'));
        await t.pumpAndSettle();
        expect(api.sent, hasLength(1));
        expect(find.textContaining('provider changed'), findsOneWidget);
        await t.tap(find.text('Start cluster'));
        await t.pumpAndSettle();
        await t.tap(find.text('Cancel'));
        await t.pumpAndSettle();
        expect(api.sent, hasLength(1));
        await t.tap(find.text('Start cluster'));
        await t.pumpAndSettle();
        await t.tap(find.text('Confirm'));
        await t.pump(const Duration(seconds: 1));
        expect(api.sent.last.sublist(17), [
          ...text('launch'),
          ...text('submit'),
          0,
        ]);
        api.incoming.add(mount(input: 'unknown_widget'));
        await t.pumpAndSettle();
        expect(
          find.textContaining('Unsupported provider controls'),
          findsOneWidget,
        );
        expect(find.text('Start cluster'), findsNothing);
        await t.pumpWidget(const SizedBox());
        expect(api.incoming.isClosed, isTrue);
      },
      variant: TargetPlatformVariant.only(platform),
    );
  }
}

void registerRestore([TargetPlatform? platform]) {
  testWidgets(
    'Interactive launch restores only reviewed edits ${platform ?? "on device"}',
    (t) async {
      final api = _Fixture();
      await t.pumpWidget(
        MaterialApp(
          home: ProviderForm(
            api: api,
            scope: 'test',
            workspace: 'Lab',
            name: 'app',
            version: '1',
            products: const [],
          ),
        ),
      );
      api.incoming.add(mount());
      await t.pumpAndSettle();
      await t.waitForControl(find.byType(TextFormField));
      Future<void> tap(String caption) => t.tapControl(find.text(caption));
      Future<void> drop() async {
        await api.incoming.close();
        await t.pumpAndSettle();
      }

      const reconnect = 'Reconnect without replaying actions';
      await t.enterText(find.byType(TextFormField), 'Updated');
      await t.pumpAndSettle();
      await drop();
      await t.tap(find.text(reconnect));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      api.incoming.add(mount());
      await t.pumpAndSettle();
      expect(api.sent, hasLength(1));
      expect(find.text('Original'), findsOneWidget);
      await tap('Review');
      expect(find.textContaining('Previous · Updated'), findsOneWidget);
      await tap('Cancel');
      await tap('Review');
      api.incoming.add([
        ...header(19),
        ...fixtureMap({'name': 'Changed'}),
      ]);
      await t.pumpAndSettle();
      await tap('Confirm');
      expect(api.sent, hasLength(1));
      expect(find.text('Changed'), findsOneWidget);
      await tap('Review');
      await tap('Confirm');
      expect(api.sent.map((v) => v.first), [20, 20]);
      expect(find.text('Updated'), findsOneWidget);
      expect(find.text('Before the disconnect'), findsNothing);
      await tap('Start cluster');
      await t.tap(find.text('Confirm'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await drop();
      expect(find.textContaining('Delivery unknown'), findsOneWidget);
      await tap(reconnect);
      await tap('Cancel');
      expect(api.incoming.isClosed, isTrue);
      await tap(reconnect);
      await t.tap(find.text('Confirm'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      api.incoming.add(mount());
      await t.pumpAndSettle();
      expect(find.text('Before the disconnect'), findsNothing);
      expect(api.sent.map((v) => v.first), [20, 20, 17]);
      expect(find.text('Original'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
    variant: platform == null
        ? const DefaultTestVariant()
        : TargetPlatformVariant.only(platform),
  );
}
