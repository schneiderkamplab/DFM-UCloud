import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/agent.dart';
import 'package:ucloud_app/chat_engine.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/embedded_chat.dart';

void main() {
  const path = String.fromEnvironment('GGUF_FIXTURE');
  test(
    'Local model lists four owned jobs across 18 synthetic workspaces',
    () async {
      final workspaces = <String, String>{
        'personal': 'Personal',
        for (var i = 1; i < 18; i++)
          '423a71b9-6092-4c09-95e3-${i.toString().padLeft(12, "0")}':
              'Research group $i',
      };
      final router = AgentProjects(
        workspaces,
        read: (id, tool) async {
          final index = workspaces.keys.toList().indexOf(id);
          return AgentView(
            id,
            true,
            [
              if (index == 3 || index == 12)
                for (var n = 1; n <= 3; n++)
                  {
                    ...Preview.job(
                      '${7000000 + index * 10 + n}',
                      'Example',
                      'Ubuntu',
                      'RUNNING',
                    ),
                    'owner': {'createdBy': n == 3 ? 'other' : 'viewer'},
                  },
              if (index == 0)
                {
                  ...Preview.job('9999999', 'Pending', 'Ubuntu', 'IN_QUEUE'),
                  'owner': {'createdBy': 'viewer'},
                },
            ],
            [],
            DateTime.utc(2026),
            viewer: 'viewer',
          );
        },
        availability: (_, _) async => {},
        machines: (_) async => [],
        create: (_) => AgentJobs(
          details: true,
          catalogVisible: true,
          open: (_) => fail('Unexpected launch'),
          runtimeReview: (_) => fail('Unexpected runtime change'),
        ),
        grantForms: (_) async => [],
        grantBrief: (_) async => {},
        draftGrant: (_, _) => fail('Unexpected draft'),
        inspectData: (_, _) async => {},
        checkMount: (_, _) async => {},
        rules: (_, args, _) async {
          expect(args, isEmpty);
          return {};
        },
      );
      final engine = EmbeddedChat(path);
      addTearDown(engine.close);
      final ids = <String>[];
      final chat = ChatEngine(
        router,
        'fixture',
        engine.request,
        () => true,
        (_) {},
        embedded: true,
        onResult: (name, data) {
          if (name == 'ucloud_jobs') {
            ids.addAll(rows(data['jobs']).map((j) => j['id'] as String));
          }
        },
      );
      final answer = await chat.send(
        'List my running jobs with their IDs and workspaces, grouped by application.',
      );
      const expected = ['7000031', '7000032', '7000121', '7000122'];
      expect(ids, unorderedEquals(expected));
      for (final id in expected) {
        expect(answer, contains(id));
      }
      expect(answer, isNot(contains('9999999')));
      expect(answer, contains('Ubuntu'));
    },
    skip: path.isEmpty,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
