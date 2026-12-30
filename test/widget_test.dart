import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart';
import 'package:ucloud_app/connections.dart';
import 'package:ucloud_app/draft.dart';
import 'package:ucloud_app/allocation.dart';

import 'dart:convert';

import 'package:ucloud_app/agent.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';

class FailingPreview extends Preview {
  bool fail = false;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (fail && path == 'jobs/browse') throw Problem('Read denied');
    return super.request(path, project: project, body: body, query: query);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(loginChannel, (_) async => null);
  });
  testWidgets('Keychain is opt-in and cancelled login stores nothing', (
    t,
  ) async {
    final messenger = t.binding.defaultBinaryMessenger;
    final actions = <String>[];
    messenger.setMockMethodCallHandler(loginChannel, (call) async {
      actions.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(loginChannel, null));
    await t.pumpWidget(const UCloud(home: Entry()));
    await t.pumpAndSettle();
    expect(
      t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      false,
    );
    await t.tap(find.text('Keep me signed in'));
    await t.pumpAndSettle();
    expect(
      t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      true,
    );
    await t.tap(find.text('Sign in to UCloud'));
    await t.pumpAndSettle();
    expect(actions, ['restore', 'loadPlatform', 'start']);
  }, skip: !Platform.isMacOS);
  testWidgets('Failed Keychain read allows explicit removal', (t) async {
    final messenger = t.binding.defaultBinaryMessenger;
    final actions = <String>[];
    messenger.setMockMethodCallHandler(loginChannel, (call) async {
      actions.add(call.method);
      if (call.method == 'restore') throw PlatformException(code: 'keychain');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(loginChannel, null));
    await t.pumpWidget(const UCloud(home: Entry()));
    await t.pumpAndSettle();
    await t.tap(find.text('Forget saved login'));
    await t.pumpAndSettle();
    expect(actions, ['restore', 'loadPlatform', 'forget']);
    expect(find.text('Sign in to UCloud'), findsOneWidget);
  }, skip: !Platform.isMacOS);

  test(
    'Job connections use assigned IPs, live targets and last SSH status',
    () {
      final job = Preview.job('41', 'example', 'terminal-ubuntu', 'RUNNING');
      final info = JobConnections(job, [
        {
          'status': {
            'ipAddress': '192.0.2.1',
            'boundTo': ['42'],
          },
        },
        {
          'status': {
            'ipAddress': '192.0.2.2',
            'boundTo': ['41'],
          },
          'specification': {
            'firewall': {
              'openPorts': [
                {'start': 4000, 'end': 4010, 'protocol': 'UDP'},
              ],
            },
          },
        },
        {
          'status': {
            'ipAddress': '2001:db8::4',
            'boundTo': [41],
          },
        },
      ]);
      expect(info.publicIps, '192.0.2.2, 2001:db8::4');
      expect(info.addresses['192.0.2.2'], contains('4000–4010/UDP'));
      expect(info.sshEndpoint, 'gateway.example.org:22441');
      info.updates([
        {
          'status': 'Target: broken\nTarget: {"target":"Notebook","type":"WEB","port":8080,"rank":2}\nSSH: Failure!',
        },
      ]);
      expect(info.sshEndpoint, 'Unavailable');
      expect(info.appPorts, contains('Notebook · rank 2 8080'));
      info.updates([
        {'status': 'SSH Access: ssh -p 2222 me@host.example'},
      ]);
      expect(info.sshEndpoint, 'host.example:2222');
      info.updates([
        {'status': 'SSH: Connected! Available at: ssh me@host.example'},
      ]);
      expect(info.sshEndpoint, 'host.example:22 (default)');
      expect(
        JobConnections(job, [], unavailable: 'Lookup failed').publicIps,
        'Lookup failed',
      );
    },
  );
  test(
    'Exact terminal version lookup and cloning exclude exclusive resources',
    () async {
      final fixture = Preview();
      expect(
        (await catalogMatches(
          fixture,
          'nlp',
          'terminal-ubuntu:v3',
        )).single['metadata']['version'],
        'v3',
      );
      final j = Preview.job('77', 'example', 'terminal-ubuntu', 'RUNNING');
      j['specification']['resources'] = [
        {'type': 'file', 'path': '/shared'},
        {'type': 'network', 'id': 'sample-ip'},
      ];
      j['specification']['parameters']['link'] = {
        'type': 'ingress',
        'id': 'sample-link',
      };
      final draft = CloneDraft.from(j);
      expect(draft.resources.single['type'], 'file');
      expect(draft.parameters.keys, ['threads']);
      expect(draft.omitted, containsAll(['link', 'network']));
      expect(j['specification']['resources'], hasLength(2));
    },
  );
  testWidgets('Connections appear on the overview and in job details', (
    t,
  ) async {
    await t.pumpWidget(MaterialApp(home: Home(Preview(), () {})));
    await t.pumpAndSettle();
    expect(find.text('Access'), findsOneWidget);
    await t.tap(find.text('Overview'));
    await t.pumpAndSettle();
    await t.tap(find.text('Addresses'));
    await t.pumpAndSettle();
    for (final value in [
      '192.0.2.41',
      'gateway.example.org:22441',
      'WEB 8888',
    ]) {
      expect(find.textContaining(value, findRichText: true), findsWidgets);
    }
    await t.tap(find.text('Model training'));
    await t.pumpAndSettle();
    expect(find.text('Clone job'), findsOneWidget);
    await t.tap(find.text('Connection details'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('8000–8010/TCP', findRichText: true),
      findsWidgets,
    );
    for (final value in [
      '192.0.2.41',
      'gateway.example.org:22441',
      'WEB 8888',
    ]) {
      expect(find.textContaining(value, findRichText: true), findsWidgets);
    }
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Terminal shortcut selects exact ID without a submission', (
    t,
  ) async {
    final fixture = Preview();
    await t.pumpWidget(
      MaterialApp(home: Launch(fixture, null, 'My workspace')),
    );
    await t.tap(find.text('Terminal Ubuntu · terminal-ubuntu'));
    await t.pumpAndSettle();
    expect(find.text('terminal-ubuntu • Aug2025-1'), findsOneWidget);
    expect(find.text('Compare machines'), findsOneWidget);
    expect(fixture.jobs, isEmpty);
  });
  testWidgets('Clone draft is editable and review is cancellable', (t) async {
    final fixture = Preview();
    await t.pumpWidget(MaterialApp(home: Home(fixture, () {})));
    await t.pumpAndSettle();
    await t.tap(find.text('Jobs'));
    await t.pumpAndSettle();
    await t.tap(find.text('Clone').first);
    await t.pumpAndSettle();
    expect(find.text('Model training'), findsOneWidget);
    expect(find.text('ucloud / uc / uc-16'), findsOneWidget);
    final field = find.byKey(const ValueKey('option-threads'));
    await t.ensureVisible(field);
    await t.pumpAndSettle();
    await t.enterText(field, '12');
    await t.ensureVisible(find.text('Review launch'));
    await t.pumpAndSettle();
    await t.tap(find.text('Review launch'));
    await t.pumpAndSettle();
    expect(find.textContaining('2h 15m 0s'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(fixture.jobs, isEmpty);
    expect(find.text('12'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  test(
    'Portal active units match the agent view and preserve zero balances',
    () {
      final wallet = <String, dynamic>{
        'activeUsage': 90,
        'activeQuota': 120,
        'totalUsage': 300,
        'quota': 500,
        'paysFor': {
          'productType': 'COMPUTE',
          'accountingFrequency': 'PERIODIC_MINUTE',
          'accountingUnit': {'name': 'Core', 'displayFrequencySuffix': true},
        },
      };
      final value = Allocation.from(wallet);
      expect(value.description, '1.5 / 2 Core-hours');
      expect(value.fraction, 0.75);
      final a = AgentView('Lab', true, [], [
        wallet,
      ], DateTime.utc(2026)).read('ucloud_allocations')['allocations'].single;
      expect(a['usage'], 1.5);
      expect(a['unit'], 'Core-hours');
      wallet['activeQuota'] = 0;
      wallet['activeUsage'] = 0;
      expect(Allocation.from(wallet).fraction, isNull);
      expect(Allocation.from(wallet).description, '0 / 0 Core-hours');
    },
  );
  test('Microcredits, day units and absent metadata', () {
    expect(
      Allocation.from({
        'quota': 1500000,
        'totalUsage': 500000,
        'paysFor': {
          'accountingUnit': {'floatingPoint': true, 'namePlural': 'credits'},
        },
      }).description,
      '0.5 / 1.5 credits',
    );
    expect(
      Allocation.from({
        'quota': 48,
        'totalUsage': 12,
        'paysFor': {
          'productType': 'STORAGE',
          'accountingFrequency': 'PERIODIC_HOUR',
          'accountingUnit': {'displayFrequencySuffix': true, 'name': 'GB'},
        },
      }).description,
      '0.5 / 2 GB-days',
    );
    expect(Allocation.from({}).description, '— / — raw units');
  });
  testWidgets(
    'Failed quiet refresh clears obsolete jobs without reporting zero',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      SharedPreferences.setMockInitialValues({});
      final fixture = FailingPreview();
      await t.pumpWidget(MaterialApp(home: Home(fixture, () {})));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Model training'),
        120,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Model training'), findsOneWidget);
      await t.tap(find.text('Jobs'));
      await t.pumpAndSettle();
      fixture.fail = true;
      await t.pump(const Duration(seconds: 90));
      expect(find.text('Model training'), findsOneWidget);
      await t.pump(const Duration(seconds: 31));
      await t.pumpAndSettle();
      expect(find.text('Model training'), findsNothing);
      expect(find.text('Jobs • Read denied'), findsOneWidget);
      expect(find.text('No active jobs to display'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Compact dashboard fits a phone width', (t) async {
    await t.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(home: Home(Preview(), () {})));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.menu), findsOneWidget);
    await t.tap(find.byIcon(Icons.menu));
    await t.pumpAndSettle();
    await t.tap(find.text('Resources'));
    await t.pumpAndSettle();
    expect(find.text('Allocations'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  test('MCP protocol and workspace allowlist', () {
    final view = AgentView(
      'Lab',
      true,
      [
        {
          'id': 'j1',
          'status': {'state': 'RUNNING'},
          'specification': {
            'application': {'name': 'Ubuntu'},
            'parameters': 'private-data',
          },
          'logs': 'private-data',
        },
      ],
      [
        {
          'paysFor': {'name': 'compute', 'provider': 'sdu'},
          'quota': 5,
          'owner': 'private-data',
        },
      ],
      DateTime.utc(2026),
    );
    Json? rpc(String method, [Json? params]) => dispatch({
      'id': 1,
      'method': method,
      'jsonrpc': '2.0',
      'params': ?params,
    }, view);
    expect(
      rpc('initialize', {
        'protocolVersion': '2025-06-18',
      })!['result']['protocolVersion'],
      '2025-06-18',
    );
    expect(
      dispatch({'jsonrpc': '2.0', 'method': 'notifications/initialized'}, null),
      isNull,
    );
    expect(rpc('tools/list')!['result']['tools'], hasLength(3));
    for (final name in AgentView.tools.keys) {
      final reply = rpc('tools/call', {'name': name})!;
      expect(reply['result']['isError'], false);
      expect(jsonEncode(reply), isNot(contains('private-data')));
      expect(jsonEncode(reply), contains('Lab'));
    }
    expect(
      rpc('tools/call', {'name': 'jobs.create'})!['error']['code'],
      -32602,
    );
    expect(
      rpc('tools/call', {
        'name': 'ucloud_jobs',
        'arguments': {'project': 'other'},
      })!['error']['code'],
      -32602,
    );
    expect(
      dispatch({
        'id': 1,
        'method': 'tools/call',
        'jsonrpc': '2.0',
        'params': {'name': 'ucloud_jobs'},
      }, null)!['result']['isError'],
      true,
    );
  });
  testWidgets('Agent access requires confirmation and defaults off', (t) async {
    await t.pumpWidget(const UCloud(home: Entry()));
    await t.pumpAndSettle();
    for (final label in ['Explore offline demo', 'Access', 'Agent access']) {
      await t.ensureVisible(find.text(label));
      await t.pumpAndSettle();
      await t.tap(find.text(label));
      await t.pumpAndSettle();
    }
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('MCP active'), findsNothing);
    expect(find.text('Agent access'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Mac login can be raised, cancelled and retried without CLI', (
    t,
  ) async {
    final messenger = t.binding.defaultBinaryMessenger;
    var attempt = Completer<String?>();
    final actions = <String>[];
    messenger.setMockMethodCallHandler(loginChannel, (call) async {
      actions.add(call.method);
      if (call.method == 'start') return attempt.future;
      if (call.method == 'cancel') attempt.complete(null);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(loginChannel, null));
    await t.pumpWidget(const UCloud(home: Entry()));
    await t.pumpAndSettle();
    expect(find.textContaining('CLI service'), findsNothing);
    for (var i = 0; i < 2; i++) {
      attempt = Completer<String?>();
      await t.tap(find.text('Sign in to UCloud'));
      await t.pump();
      await t.tap(find.text('Show login window'));
      await t.pump();
      await t.tap(find.text('Cancel sign-in'));
      await t.pumpAndSettle();
      expect(find.text('Sign in to UCloud'), findsOneWidget);
    }
    expect(actions, [
      'restore',
      'loadPlatform',
      'start',
      'raise',
      'cancel',
      'loadPlatform',
      'start',
      'raise',
      'cancel',
      'loadPlatform',
    ]);
  }, skip: !Platform.isMacOS);
  test('JobViz rank, malformed data, duplicate samples and reset', () {
    final m = Metrics();
    void send(
      String row, {
      int rank = 0,
      String channel = 'utilization-data',
    }) => m.receive({
      'log': [
        {'channel': channel, 'rank': rank, 'stdout': row},
      ],
    }, 0);
    send('1,55,1234', rank: 1);
    send('2,NaN,23');
    send('3,12,4096');
    send('3,90,9999');
    expect(m.samples.single, [3, 12, 4096]);
    send('', channel: 'utilization-data-reset');
    expect(m.samples, isEmpty);
  });
  testWidgets('Switch project, change a role, follow a job, sign out', (
    t,
  ) async {
    await t.pumpWidget(const UCloud(home: Entry()));
    await t.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap(find.text('Explore offline demo'));
    await tap(find.text('My workspace'));
    await tap(find.widgetWithText(ListTile, 'Language lab').last);
    expect(find.text('Model training'), findsNothing);
    await tap(find.text('Project').first);
    final invites = find.textContaining(
      RegExp(r'^(Pending invitations|Invitations)$'),
    );
    await t.ensureVisible(invites);
    await t.pumpAndSettle();
    await tap(invites);
    expect(find.text('Manage'), findsNothing);
    await t.ensureVisible(find.text('Members').last);
    await t.pumpAndSettle();
    await tap(find.text('Members').last);
    await tap(find.text('Manage'));
    await tap(find.text('Change role to Admin'));
    expect(find.text('Member to Admin'), findsOneWidget);
    await tap(find.text('Confirm role change'));
    expect(find.text('Admin'), findsOneWidget);
    await tap(find.text('Jobs'));
    await tap(find.text('Corpus analysis'));
    await tap(find.text('Telemetry'));
    expect(find.byKey(const ValueKey('chart-1')), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    await t.pageBack();
    await t.pumpAndSettle();
    await tap(find.text('Settings'));
    await tap(find.text('Sign out'));
    expect(find.text('Sign in to UCloud'), findsOneWidget);
  });
  testWidgets('Launch a demo job', (t) async {
    await t.pumpWidget(const UCloud(home: Entry()));
    await t.pumpAndSettle();
    Future<void> tap(String s) async {
      await t.tap(find.text(s).last);
      await t.pumpAndSettle();
    }

    await tap('Explore offline demo');
    await tap('Start app');
    await tap('My workspace');
    await t.enterText(find.byType(TextField).first, 'Ubuntu');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    await tap('Ubuntu');
    await tap('Compare machines');
    await tap('ucloud / uc / uc-4');
    await tap('Use machine');
    await t.ensureVisible(find.text('Review launch'));
    await tap('Review launch');
    await tap('Start job');
    await tap('Return to jobs');
    expect(find.text('Submitted'), findsOneWidget);
    expect(find.text('Ubuntu'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
