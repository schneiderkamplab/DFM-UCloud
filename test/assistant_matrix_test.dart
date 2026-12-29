import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/agent.dart';
import 'package:ucloud_app/chat_engine.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/observations.dart';
import 'package:ucloud_app/thresholds.dart';

// The model is scripted. Check the real chat loop, tool schema, MCP routing,
// receipts and review boundaries independently of model selection quality.
void main() {
  for (final count in [1, 18]) {
    testWidgets('Assistant workflows with $count approved workspaces', (
      _,
    ) async {
      final spaces = {for (var i = 1; i <= count; i++) 'p$i': 'Group $i'};
      final target = spaces.keys.last;
      final scope = {'projectId': target};
      final visits = <String>[], approvals = <String>[];
      final book = AlertRules((_) async {});
      final drafts = <Json>[];
      final requests = <JobRequest>[];
      final now = DateTime.utc(2026, 1);
      final router = AgentProjects(
        spaces,
        read: (id, tool) async {
          visits.add(id);
          return AgentView(
            spaces[id]!,
            true,
            [
              for (final state in ['RUNNING', 'IN_QUEUE'])
                {
                  ...Preview.job('$id-$state', 'Training', 'Ubuntu', state),
                  'owner': {'createdBy': 'alex'},
                },
            ],
            [],
            now,
            viewer: 'alex',
          );
        },
        availability: (_, _) async => {},
        machines: (_) async => [],
        create: (id) {
          Future<String?> review(JobRequest request) async {
            approvals.add(id);
            requests.add(request);
            return null;
          }

          return AgentJobs(details: true, open: review, runtimeReview: review);
        },
        inspectData: (id, args) async =>
            Observations().gpu(id, args['jobId'], now),
        rules: (id, args, live) async =>
            book.change(id, args, (old, next) async {
              approvals.add(id);
              return true;
            }, live),
        grantBrief: (_) async => {},
        renewalBrief: (id) async => {
          'giver': {
            'giverId': 'fund',
            'title': 'Example fund',
            'revision': 7,
            'questions': [
              {'index': 0, 'title': 'Plans'},
            ],
          },
          'previousApplications': ['Synthetic pilot'],
          'months': 6,
          'amounts': {'alpha/GPU': 800},
        },
        draftGrant: (id, args) async {
          drafts.add({...args, 'workspace': id});
          return {'state': 'saved locally'};
        },
      );
      Future<String> ask(
        String prompt,
        String tool,
        Json args, {
        void Function(Json)? check,
      }) async {
        var calls = 0;
        Json reply(Json message) => {
          'choices': [
            {'message': message},
          ],
        };
        final chat = ChatEngine(
          router,
          'scripted',
          (payload) async {
            final messages = rows(payload['messages']);
            if (++calls == 1) {
              expect(messages.last['content'], prompt);
              expect(
                rows(payload['tools']).map((v) => v['function']['name']),
                contains(tool),
              );
              return reply({
                'content': '',
                'tool_calls': [
                  {
                    'type': 'function',
                    'id': 'request',
                    'function': {'name': tool, 'arguments': jsonEncode(args)},
                  },
                ],
              });
            }
            expect(calls, 2);
            if (tool == AgentProjects.renew) {
              expect(messages.last['content'], contains('Synthetic pilot'));
              return reply({'content': 'Extend the pilot evaluation.'});
            }
            expect(messages.last['role'], 'tool');
            final result = jsonDecode(messages.last['content']) as Json;
            expect(result, isNot(contains('error')));
            check!(result);
            return reply({'content': 'Read complete.'});
          },
          () => true,
          (_) {},
          embedded: true,
        );
        return chat.send(prompt);
      }

      final many = count > 1;
      expect(
        await ask(
          many
              ? 'Compare my running jobs across projects'
              : 'How many jobs am I running?',
          AgentProjects.counts,
          {},
          check: (result) {
            expect(result['complete'], true);
            expect(result['totals']['runningMine'], count);
            expect(result['totals']['queued'], count);
            expect(rows(result['workspaces']), hasLength(count));
          },
        ),
        'Read complete.',
      );
      expect(visits, spaces.keys.toList());
      visits.clear();
      await ask(
        many ? 'Why is Group 18 waiting?' : 'Explain the queue',
        AgentJobs.detail,
        {...scope, 'jobId': '$target-IN_QUEUE'},
        check: (result) {
          expect(result['projectId'], target);
          expect(result['state'], 'IN_QUEUE');
          expect(result, containsPair('schedulerReason', null));
          expect(result, containsPair('queuePosition', null));
        },
      );
      expect(visits, [target]);
      await ask(
        many ? 'Are our accelerators idle?' : 'Summarize GPU activity',
        AgentProjects.inspect,
        {...scope, 'section': 'gpu', 'jobId': '$target-RUNNING'},
        check: (result) {
          expect(result['projectId'], target);
          expect(result['missingEvidence'], contains('unknown'));
          expect(result['ranks'], isEmpty);
        },
      );
      expect(
        await ask(
          many ? 'Warn when 20 minutes are left' : 'Add a time warning',
          AgentProjects.editAlert,
          {...scope, 'action': 'save', 'metric': 'jobMinutes', 'below': 20},
        ),
        contains('saved'),
      );
      expect(book.all.single.project, target);
      expect(book.all.single.below, 20);
      for (final (name, prompt, args) in [
        (
          AgentJobs.start,
          many ? 'Prepare an Ubuntu launch' : 'Review a new job',
          {'application': 'Ubuntu'},
        ),
        (
          AgentJobs.extend,
          many ? 'Add another hour' : 'Extend runtime',
          {'jobId': '$target-RUNNING', 'hours': 1},
        ),
        (
          AgentJobs.clone,
          many ? 'Run another copy' : 'Clone my job',
          {'jobId': '$target-RUNNING'},
        ),
      ]) {
        final input = {...scope, ...args, 'requestId': 'review-$name'};
        await expectLater(
          ask(prompt, name, input),
          throwsA(
            isA<Problem>().having(
              (v) => v.toString(),
              'receipt',
              contains('cancelled'),
            ),
          ),
        );
        expect(requests.last.tool, name);
        expect(requests.last.automatic, isFalse);
        expect(requests.last.state, 'cancelled');
      }
      expect(approvals, List.filled(4, target));
      expect(
        await ask(
          many ? 'Renew the allocation for Group 18' : 'Draft a renewal',
          AgentProjects.renew,
          scope,
        ),
        contains('saved locally'),
      );
      expect(drafts.single['workspace'], target);
      expect(drafts.single['answers'], {'0': 'Extend the pilot evaluation.'});
      expect(drafts.single['amounts'], {'alpha/GPU': 800});
      expect(requests, hasLength(3));
    });
  }
}
