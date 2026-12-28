import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/agent.dart';
import 'package:ucloud_app/chat_engine.dart';
import 'package:ucloud_app/embedded_chat.dart';

void main() {
  const path = String.fromEnvironment('GGUF_FIXTURE');
  for (final count in [1, 18]) {
    test(
      'Plain renewal request opens a filled draft with $count shared projects',
      () async {
        final spaces = {
          for (var i = 1; i <= count; i++)
            '423a71b9-6092-4c09-95e3-${i.toString().padLeft(12, "0")}':
                i == (count == 1 ? 1 : 14) ? 'Orchard' : 'Group $i',
        };
        final target = spaces.keys.firstWhere((k) => spaces[k] == 'Orchard');
        final model = EmbeddedChat(path);
        addTearDown(model.close);
        ObjectMap? opened;
        final router = AgentProjects(
          spaces,
          read: (_, _) => fail('unexpected read'),
          availability: (_, _) async => {},
          machines: (_) async => [],
          create: (_) => AgentJobs(
            details: true,
            catalogVisible: true,
            open: (_) => fail('no launches'),
            runtimeReview: (_) => fail('no changes'),
          ),
          grantForms: (_) async => [],
          inspectData: (_, _) async => {},
          checkMount: (_, _) async => {},
          rules: (_, _, _) async => {},
          grantBrief: (_) async => {'error': 'Wrong workflow'},
          renewalBrief: (id) async {
            expectSync(id, target);
            return {
              'giver': {
                'giverId': 'fund',
                'title': 'Example Science',
                'revision': 4,
                'questions': [
                  {
                    'index': 0,
                    'title': 'Project results',
                    'description': 'Summarize research progress.',
                  },
                  {
                    'index': 1,
                    'title': 'Research plan',
                    'description': 'Explain why resources are needed.',
                  },
                ],
              },
              'amounts': {'alpha/storage': 1600, 'alpha/gpu': 5300},
              'start': '2030-05-01T00:00:00.000Z',
              'months': 6,
              'previousApplications': [
                {
                  'state': 'APPROVED',
                  'answers': [
                    {
                      'answer': 'We trained a prototype for apple orchard segmentation using drone images. The next step is validation across additional seasons.',
                    },
                  ],
                },
              ],
            };
          },
          draftGrant: (id, args) async {
            expectSync(id, target);
            opened = args;
            return {'state': 'saved locally'};
          },
        );
        final engine = ChatEngine(
          router,
          'fixture',
          model.request,
          () => true,
          printOnFailure,
          embedded: true,
        );
        final result = await engine.send('Draft a renewal for Orchard.');
        expect(result, contains('saved locally'));
        expect(opened!['amounts'], {'alpha/storage': 1600, 'alpha/gpu': 5300});
        expect(opened!['answers'].length, 2);
        for (final answer in opened!['answers'].values) {
          expect(answer.length, greaterThan(30));
          expect(
            answer.toLowerCase(),
            matches(RegExp('orchard|apple|segmentation|drone')),
          );
        }
      },
      skip: path.isEmpty,
      timeout: const Timeout(Duration(minutes: 4)),
    );
  }
}
