import 'package:flutter_test/flutter_test.dart';

import 'package:ucloud_app/agent.dart';
import 'package:ucloud_app/chat_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:ucloud_app/embedded_chat.dart';

void main() {
  const path = String.fromEnvironment('GGUF_FIXTURE');
  for (final size in [4096, 8192, 0]) {
    test(
      'Context $size selected grant form fits across 18 workspaces with the local tokenizer',
      () async {
        final engine = EmbeddedChat(path, contextSize: size);
        try {
          const count = 18;
          const n = 1;
          final spaces = {
            for (var i = 0; i < count; i++)
              '423a71b9-6092-4c09-95e3-${i.toString().padLeft(12, "0")}':
                  'Research group $i',
          };
          final router = AgentProjects(
            spaces,
            read: (_, _) => fail('no reads'),
            availability: (_, _) async => {},
            machines: (_) async => [],
            create: (_) => AgentJobs(
              details: true,
              catalogVisible: true,
              open: (_) => fail('no launches'),
              runtimeReview: (_) => fail('no changes'),
            ),
            grantForms: (_) async => [],
            draftGrant: (_, _) => fail('no drafts'),
            inspectData: (_, _) async => {},
            checkMount: (_, _) async => {},
            rules: (_, _, _) async => {},
            grantBrief: (id) async => {
              'givers': [
                for (var i = 0; i < n; i++)
                  {
                    'giverId': 'giver-$i',
                    'title': 'Example $i',
                    'revision': 1,
                    'questions': [
                      for (var j = 0; j < 6; j++)
                        {
                          'index': j,
                          'title': 'Research goals $j',
                          'description': 'Describe your scientific work and its expected impact on this project.',
                          'optional': false,
                          'maxLength': 2000,
                        },
                    ],
                    'resources': [
                      for (var j = 0; j < 10; j++)
                        {
                          'resourceKey': 'provider-$i-gpu-machine-$j',
                          'provider': 'provider-$i',
                          'category': 'gpu-machine-$j',
                          'unit': 'GPU hours',
                        },
                    ],
                  },
              ],
              'previousApplications': [
                for (var i = 0; i < 3; i++)
                  {
                    'state': 'APPROVED',
                    'answers': [
                      for (var j = 0; j < 2; j++)
                        {
                          'question': 'Methods',
                          'answer':
                              'We plan to use four GPUs for training and evaluation. ' *
                              18,
                        },
                    ],
                  },
              ],
            },
          );
          final sizes = <int>[];
          final chat = ChatEngine(
            router,
            'fixture',
            (payload) async {
              final result = await engine.prepare(payload);
              sizes.add(result.usage.used);
              expect(
                result.usage.used + result.usage.reserved,
                lessThanOrEqualTo(result.usage.capacity),
              );
              if (sizes.length == 1 && count > 1) {
                return embeddedCompletion('', [
                  (name: AgentProjects.list, args: <String, dynamic>{}),
                ]);
              }
              if (sizes.length == (count > 1 ? 2 : 1)) {
                return embeddedCompletion('', [
                  (
                    name: AgentProjects.brief,
                    args: <String, dynamic>{'projectId': spaces.keys.first},
                  ),
                ]);
              }
              return embeddedCompletion('Which resources?', []);
            },
            () => true,
            (_) {},
            embedded: true,
          );
          await chat.send(
            'Draft a new resource application for Research group 0.',
          );
          await chat.send('We need 1000 GPU hours for six months.');
          expect(sizes, hasLength(4));
          debugPrint('FIXTURE workspaces=$count providers=$n rendered=$sizes');
        } finally {
          await engine.close();
        }
      },
      skip: path.isEmpty,
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }
}
