import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ucloud_app/apple_transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/connections.dart';

class _Fixture extends Preview {
  @override
  bool get demo => false;
  @override
  Future<JobFeed> follow(String? project, String id) async {
    final c = StreamController<String>();
    return (messages: c.stream, close: c.close);
  }

  final sessions = <Json>[];
  String address = 'https://example.invalid/interface';
  @override
  Future<Json> bulk(String path, String? project, Json item) async {
    expect(path, 'jobs/interactiveSession');
    expect(project, 'vision');
    sessions.add(item);
    return {
      'session': {
        'type': 'web',
        'jobId': item['id'],
        'redirectClientTo': address,
      },
    };
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('Only distinct web targets are offered, including named interfaces without ports', () {
    final info = JobConnections({
      'updates': [
        for (final type in ['WEB', 'WEB', 'VNC'])
          {'status': 'Target: {"type":"$type","target":"$type","rank":1}'},
      ],
    }, []);
    expect(info.web, {(rank: 1, target: 'WEB')});
  });
  testWidgets(
    'Open is explicit, remembers browser and target per job, rejects stale jobs and unsafe redirects',
    (t) async {
      final fixture = _Fixture();
      final calls = <bool>[];
      bool current = true;
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(
        MaterialApp(navigatorKey: nav, home: const Scaffold()),
      );
      Future<void> show(String id) async {
        showDialog<void>(
          context: nav.currentContext!,
          builder: (_) => JobWebDialog(
            api: fixture,
            project: 'vision',
            id: id,
            name: 'Test',
            choices: const [(rank: 0, target: null), (rank: 2, target: 'Lab')],
            current: (_) => current,
            launch: (uri, internal) async {
              calls.add(internal);
            },
          ),
        );
        await t.pumpAndSettle();
      }

      Future<void> tap(String text) async {
        await t.tap(find.text(text).last);
        await t.pumpAndSettle();
      }

      await show('1');
      await tap('In-app browser');
      await tap('Default · Rank 0');
      await tap('Lab · Rank 2');
      expect(fixture.sessions, isEmpty);
      expect(calls, isEmpty);
      await tap('Open in app');
      expect(fixture.sessions.single, {
        'id': '1',
        'rank': 2,
        'target': 'Lab',
        'sessionType': 'WEB',
      });
      expect(calls, [true]);
      final prefs = await SharedPreferences.getInstance();
      for (final k in prefs.getKeys()) {
        expect(prefs.get(k).toString(), isNot(contains('example.invalid')));
      }
      await show('2');
      await tap('Open in browser');
      await show('1');
      await tap('Open in app');
      expect(calls, [true, false, true]);
      expect(fixture.sessions.last['target'], 'Lab');
      await show('1');
      current = false;
      await tap('Open in app');
      expect(fixture.sessions.length, 3);
      current = true;
      fixture.address = 'http://example.invalid';
      await tap('Open in app');
      expect(calls.length, 3);
      expect(
        find.text('Invalid HTTPS address for this interface.'),
        findsOneWidget,
      );
      await tap('Cancel');
    },
  );
  testWidgets(
    'Copy command, individual IP and confirmed web link without navigation',
    (t) async {
      final fixture = _Fixture();
      final copied = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add(call.arguments['text']);
          }
          return null;
        },
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final job = Preview.job('41', 'Example', 'Lab', 'RUNNING');
      final info = JobConnections(job, [
        for (final ip in ['192.0.2.1', '192.0.2.2'])
          {
            'status': {
              'boundTo': ['41'],
              'ipAddress': ip,
            },
          },
      ]);
      await t.pumpWidget(
        MaterialApp(home: JobView(fixture, 'vision', job, info, 'Vision')),
      );
      await t.pumpAndSettle();
      Future<void> press(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await press(find.text('Connection details'));
      await press(find.byTooltip('Copy SSH command'));
      expect(
        copied.last,
        'ssh -a -x -p 22441 -l ucloud -- gateway.example.org',
      );
      await press(find.byTooltip('Copy Public IP').last);
      expect(copied.last, '192.0.2.2');
      await press(find.byTooltip('Copy Web address'));
      await press(find.text('Cancel'));
      expect(fixture.sessions, isEmpty);
      expect(copied, hasLength(2));
      await press(find.byTooltip('Copy Web address'));
      await press(find.text('Create and copy'));
      expect(copied.last, fixture.address);
      expect(fixture.sessions, hasLength(1));
      await t.pumpWidget(const SizedBox());
    },
  );
}
