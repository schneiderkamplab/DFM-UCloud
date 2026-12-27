import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/agent.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';

class _Fixture extends Cloud {
  _Fixture() : super('');
  int reads = 0;
  final writes = <Json>[];
  String state = 'IN_QUEUE', owner = 'p';
  bool malformed = false;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    expect(project, 'p');
    if (path == 'jobs/retrieve') {
      reads++;
      expect(query, {'id': '22'});
      return Preview.job('22', 'same name', 'app', state)
        ..['owner'] = {'project': owner, 'createdBy': 'alex'};
    }
    expect(path, 'jobs/terminate');
    writes.add(body!);
    return {
      'responses': malformed ? [] : [<String, dynamic>{}],
    };
  }
}

void main() {
  test(
    'stop has independent consent, restricted arguments, and one ticket',
    () async {
      final args = <String, dynamic>{'requestId': 'one', 'jobId': '22'};
      final source = AgentView(
        'fixture',
        false,
        [Preview.job('22', 'same name', 'app', 'IN_QUEUE')],
        [],
        DateTime.now(),
      );
      final launch = AgentJobs(open: (_) => null);
      expect(launch.tools, isNot(contains(AgentJobs.stop)));
      final answer = Completer<String?>();
      int reviews = 0;
      final jobs = AgentJobs(
        stopReview: (_) {
          reviews++;
          return answer.future;
        },
      );
      expect(jobs.tools, isNot(contains(AgentJobs.start)));
      expect(
        jobs.schema(AgentJobs.stop)['annotations']['destructiveHint'],
        true,
      );
      expect(
        () => jobs.call(AgentJobs.stop, {...args, 'name': 'other'}, source),
        throwsFormatException,
      );
      expect(
        () => jobs.call(AgentJobs.stop, {...args, 'jobId': '21'}, source),
        throwsStateError,
      );
      for (var i = 0; i < 2; i++) {
        expect(
          jobs.call(AgentJobs.stop, args, source)['state'],
          'pending_review',
        );
      }
      expect(reviews, 1);
      answer.complete('22');
      await Future<void>.delayed(Duration.zero);
      expect(jobs.call(AgentJobs.status, {'requestId': 'one'}, null), {
        ...args,
        'state': 'submitted',
      });
    },
  );
  for (final action in [
    'cancel',
    'confirm',
    'revoked',
    'changed',
    'wrong project',
    'ambiguous',
  ]) {
    testWidgets('review queued job · $action', (t) async {
      final api = _Fixture();
      addTearDown(api.close);
      bool authorized = true;
      final proposal = JobRequest(AgentJobs.stop, {'jobId': '22'});
      final contextKey = GlobalKey();
      await t.pumpWidget(MaterialApp(home: Scaffold(key: contextKey)));
      final result = reviewStop(
        contextKey.currentContext!,
        api,
        'p',
        'Test workspace',
        '22',
        authorized: () => authorized,
        request: proposal,
      );
      await t.pumpAndSettle();
      expect(find.text('Job 22'), findsOneWidget);
      expect(api.writes, isEmpty);
      if (action == 'revoked') authorized = false;
      if (action == 'changed') api.state = 'RUNNING';
      if (action == 'wrong project') api.owner = 'q';
      if (action == 'ambiguous') api.malformed = true;
      await t.tap(
        find.text(action == 'cancel' ? 'Decline' : 'Approve cancellation'),
      );
      await t.pumpAndSettle();
      if (action != 'cancel' && action != 'confirm') {
        expect(
          proposal.state,
          action == 'ambiguous' ? 'outcome_unknown' : 'failed',
        );
        if (action == 'ambiguous') {
          await t.tap(find.text('Check job'));
          await t.pumpAndSettle();
          expect(find.textContaining('Current job state'), findsOneWidget);
          expect(api.writes, hasLength(1));
        }
        await t.tap(find.text('Close'));
        await t.pumpAndSettle();
      }
      expect(find.text("Agent stop request"), findsNothing);
      expect(await result, action == 'confirm' ? '22' : null);
      if (action == 'confirm' || action == 'ambiguous') {
        expect(api.reads, action == 'ambiguous' ? 3 : 2);
        expect(api.writes, [
          {
            'items': [
              {'id': '22'},
            ],
          },
        ]);
      } else {
        expect(api.writes, isEmpty);
      }
    });
  }
}
