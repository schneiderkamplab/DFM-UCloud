import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/alerts.dart';
import 'package:ucloud_app/agent.dart';
import 'package:ucloud_app/chat_engine.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/thresholds.dart';

class _Local extends DeviceAlerts {
  _Local() : super(Preview()) {
    ready = true;
    busy = false;
  }
  String saved = '';
  @override
  AlertRules get rules => _local;
  late final _local = AlertRules((s) async {
    saved = s;
  });
}

void main() {
  test('Job and wallet rules share reads, ignore missing data and re-arm only after recovery', () async {
    final rules = AlertRules((_) async {});
    for (final m in Metric.values) {
      await rules.replace(null, AlertRule('a', m.name, m, 10, true));
    }
    final now = DateTime.utc(2026, 1, 1);
    final ms = now.millisecondsSinceEpoch;
    var minutes = 5;
    final outputs = <String>[];
    int reads = 0;
    Future<int> tick({bool offline = false}) => rules.check(
      now,
      (id, jobs) async {
        expect(id, 'a');
        reads++;
        if (offline) throw const FormatException();
        return jobs
            ? [
                for (final state in ['IN_QUEUE', 'RUNNING'])
                  {
                    'id': state,
                    'status': {
                      'state': state,
                      'startedAt': ms - (100 - minutes) * 60000,
                      'expiresAt': ms + minutes * 60000,
                    },
                  },
              ]
            : [
                {
                  'paysFor': {
                    'name': 'scratch',
                    'provider': 'fixture',
                    'productType': 'STORAGE',
                    'accountingUnit': {'name': 'GB'},
                  },
                  'activeQuota': 100,
                  'activeUsage': 100 - minutes,
                },
                {
                  'paysFor': {
                    'name': 'free',
                    'productType': 'STORAGE',
                    'freeToUse': true,
                  },
                  'quota': 1,
                  'totalUsage': 1,
                },
                {'quota': 10},
              ];
      },
      (_, s) async {
        outputs.add(s);
      },
      () => true,
    );
    expect(await tick(), 0);
    expect(outputs, hasLength(5));
    expect(reads, 2);
    expect(await tick(offline: true), 2);
    await tick();
    expect(outputs, hasLength(5));
    minutes = 10;
    await tick();
    expect(outputs, hasLength(5));
    minutes = 3;
    await tick();
    expect(outputs, hasLength(10));
    expect(
      Metric.jobPercent.remaining({
        'id': 'j',
        'status': {'state': 'RUNNING', 'expiresAt': ms + 1000},
      }, now),
      isNull,
    );
    expect(
      Metric.storageGB.remaining({
        'paysFor': {
          'productType': 'STORAGE',
          'accountingUnit': {'name': 'GiB'},
        },
        'quota': 2,
        'totalUsage': 1,
      }, now),
      closeTo(1.07374, .00001),
    );
  });
  test('Refuse stale, revoked, out-of-scope and invalid alert edits', () async {
    final rules = AlertRules((_) async {});
    final old = AlertRule('a', '1', Metric.storageGB, 12, true);
    await rules.replace(null, old);
    var live = true;
    await expectLater(
      rules.change(
        'a',
        {'action': 'save', 'metric': 'invalid', 'below': '10'},
        (_, _) async => fail('Invalid rule reached review'),
        () => true,
      ),
      throwsFormatException,
    );
    final request = {'action': 'delete', 'id': '1'};
    expect(
      (await rules.change('a', request, (_, _) async {
        live = false;
        return true;
      }, () => live))['state'],
      'cancelled',
    );
    expect(rules.all.single, old);
    await expectLater(
      rules.change('b', request, (_, _) async => true, () => true),
      throwsFormatException,
    );
    await expectLater(
      rules.change(
        'a',
        {'action': 'save', 'metric': 'jobPercent', 'below': 101},
        (_, _) async => true,
        () => true,
      ),
      throwsFormatException,
    );
    await rules.replace(old, AlertRule('a', '1', Metric.storageGB, 10, false));
    await expectLater(rules.replace(old, null), throwsStateError);
  });
  testWidgets('Configure an alert without a model or system permission', (
    t,
  ) async {
    final d = _Local();
    addTearDown(d.dispose);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: d.tile({'a': 'DFM'}))));
    Future<void> tap(String label) async {
      await t.ensureVisible(find.text(label).last);
      await t.tap(find.text(label).last);
      await t.pumpAndSettle();
    }

    await tap('System alerts');
    await tap('Add alert');
    await t.enterText(find.byType(TextFormField), '12');
    await tap('Save alert');
    expect(d.rules.all.single.below, 12);
    expect(d.enabled, false);
    final restored = AlertRules((_) async {})..restore(d.saved);
    expect(restored.all.single.project, 'a');
    await tap('Job time left < 12 min');
    await tap('Delete');
    await tap('Delete');
    expect(d.rules.all, isEmpty);
  });
  testWidgets(
    'Chat MCP creates, reads, changes, cancels and deletes through real review dialog',
    (t) async {
      final d = _Local();
      addTearDown(d.dispose);
      late BuildContext context;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const Scaffold();
            },
          ),
        ),
      );
      AgentProjects router(DeviceAlerts? device) => buildMcpRouter(
        context,
        d.api,
        {'a': 'DFM'},
        details: false,
        launches: false,
        stops: false,
        grants: false,
        assistant: true,
        device: device,
        waived: {},
        live: () => true,
        onSubmitted: (_, _, _) => fail('Unexpected submission'),
      );
      expect(
        router(null).schemas().any((s) => s['name'] == AgentProjects.alerts),
        false,
      );
      Json args = {};
      Json? snapshot;
      final chat = ChatEngine(
        router(d),
        'fixture',
        (payload) async => {
          'choices': [
            {
              'message': {
                'tool_calls': [
                  {
                    'id': 'change',
                    'type': 'function',
                    'function': {
                      'name': AgentProjects.editAlert,
                      'arguments': jsonEncode(args),
                    },
                  },
                ],
              },
            },
          ],
        },
        () => true,
        (_) {},
        onResult: (tool, data) => snapshot = data,
      );
      Future<String> change(Json values, String button) async {
        args = {'projectId': 'a', 'action': 'save', ...values};
        final reply = chat.send('Change my local rule');
        await t.pumpAndSettle();
        expect(find.textContaining('DFM · a'), findsOneWidget);
        await t.tap(find.text(button));
        await t.pumpAndSettle();
        return reply;
      }

      expect(
        await change({'metric': 'storagePercent', 'below': 10}, 'Save alert'),
        contains('saved'),
      );
      expect(snapshot?['state'], 'saved');
      final config = await chat.invoke(AgentProjects.alerts, {
        'projectId': 'a',
      });
      expect(config['systemAlerts'], false);
      final rule = config['rules'].single;
      expect(rule['below'], 10);
      final id = rule['id'];
      expect(
        await change({'id': id, 'below': 20}, 'Cancel'),
        contains('cancelled'),
      );
      expect(d.rules.all.single.below, 10);
      expect(
        await change({'id': id, 'below': 15, 'enabled': false}, 'Save alert'),
        contains('saved'),
      );
      expect(d.rules.all.single.enabled, false);
      expect(
        (await chat.invoke(AgentProjects.alerts, {'projectId': 'b'}))['error'],
        isNotNull,
      );
      expect(
        await change({'id': id, 'action': 'delete'}, 'Delete'),
        contains('deleted'),
      );
      expect(d.rules.all, isEmpty);
    },
  );
}
