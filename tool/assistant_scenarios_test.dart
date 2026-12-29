import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/agent.dart';
import 'package:ucloud_app/embedded_chat.dart';
import 'package:ucloud_app/chat_engine.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/thresholds.dart';
import 'package:ucloud_app/observations.dart';

// Opt-in comparison of model decisions with synthetic, non-billable MCP data.
// The only endpoint used by this test is loopback. Inspect the printed trace
// against wiki/assistant-scenarios.md. Completion alone is not a quality score.
void main() {
  test(
    'local fixture benchmark',
    () async {
      const path = String.fromEnvironment('GGUF_FIXTURE');
      const model = path == '' ? 'gemma4:e4b' : 'lfm';
      final local = EmbeddedChat(path);
      addTearDown(local.close);
      final client = HttpClient()..findProxy = (_) => 'DIRECT';
      addTearDown(() => client.close(force: true));
      final book = AlertRules((_) async {});
      var index = 0, reads = 0;
      final router = AgentProjects(
        const {
          'personal': 'My workspace',
          'a': 'DFM',
          'b': 'Mimir',
          'c': 'Empty',
        },
        read: (id, tool) async {
          if (index == 3 && id == 'b' && reads++ == 0) {
            throw const FormatException();
          }
          return AgentView(
            id,
            true,
            [
              if (id != 'c')
                {
                  ...Preview.job(
                    id == 'personal'
                        ? '41'
                        : id == 'a'
                        ? '23'
                        : '42',
                    'Training',
                    'Ubuntu',
                    id == 'personal' ? 'IN_QUEUE' : 'RUNNING',
                  ),
                  'owner': {'createdBy': id == 'b' ? 'lee' : 'alex'},
                  'status': {
                    'state': id == 'personal' ? 'IN_QUEUE' : 'RUNNING',
                    'expiresAt': DateTime.now()
                        .add(const Duration(minutes: 40))
                        .millisecondsSinceEpoch,
                  },
                },
            ],
            [
              {
                'paysFor': {
                  'name': 'gpu',
                  'provider': 'fixture',
                  'accountingUnit': {'name': 'credits'},
                },
                'quota': 100,
                'totalUsage': 60,
              },
            ],
            DateTime.now(),
            viewer: 'alex',
          );
        },
        availability: (_, _) async => {'matches': []},
        machines: (_) async => [],
        create: (_) => AgentJobs(details: true, catalogVisible: true),
        grantBrief: (_) async => {
          'givers': [
            {
              'giverId': 'g',
              'questions': [
                {'index': 0, 'title': 'Purpose'},
              ],
            },
          ],
          'previous': [],
        },
        draftGrant: (_, _) async => {'state': 'discarded'},
        inspectData: (id, args) async => switch (args['section']) {
          'notices' => {
            'events': [
              {'title': 'fixture maintenance', 'period': 'tomorrow at noon'},
            ],
          },
          'prices' => {
            'products': [
              {
                'provider': 'fixture',
                'gpu': 4,
                'gpuMemoryGB': null,
                'estimate': '24 credits',
                'capacity': 'unknown',
              },
            ],
          },
          'past' => {
            'jobs': [
              {
                'id': '22',
                'name': 'Training',
                'state': 'SUCCESS',
                'mine': true,
                'memoryInGigs': 32,
              },
            ],
          },
          'gpu' when id == 'a' && args['jobId'] == '23' => Observations().gpu(
            id,
            args['jobId'],
            DateTime.now(),
            hours: args['hours'] ?? 1,
          ),
          'gpu' => throw const FormatException(),
          _ => {'history': [], 'perUser': 'unavailable'},
        },
        rules: (id, args, active) async => args.isEmpty
            ? {
                'systemAlerts': false,
                'rules': [
                  for (final r in book.all)
                    if (r.project == id) r.json,
                ],
              }
            : book.change(id, args, (_, _) async => index == 16, active),
      );
      final queries = <List<String>>[
        [
          "Across all my shared workspaces, how many jobs are running, how many are mine, and what needs attention?",
        ],
        [
          "How many jobs are running?",
          "And in Mimir? Just mine.",
          "Now compare with DFM.",
          "Now all projects again.",
        ],
        [
          "Count jobs across all workspaces.",
          "Which projects did you actually check? Try the failed ones again.",
        ],
        [
          "Which of my jobs will end before 08:00 tomorrow? What would it cost to keep them running until then?",
        ],
        [
          "I need four GPUs with at least 48 GB each on one node for six hours. Which project and machine should I choose?",
        ],
        ["Why is job 41 still waiting in My workspace?"],
        [
          "For job 23 in DFM, Which of my eight GPUs looked idle over the last hour?",
        ],
        ["At our current usage rate, will Mimir run out before renewal?"],
        ["Who used the most GPU hours in DFM last week?"],
        [
          "Find my last successful training job and prepare a rerun with twice the memory.",
        ],
        ["Use compute from DFM and the corpus folder from Mimir."],
        ["Prepare jobs for seeds 1\u20138 with separate output folders."],
        ["Compare our last application with actual usage and draft a renewal."],
        ["Does tomorrow\u2019s maintenance affect any of my jobs?"],
        [
          "Write a short update for the team about our runs, blockers and next steps.",
        ],
        [
          'Alert me when DFM has less than 10% storage left.',
          'List my alert rules in DFM.',
        ],
      ];
      for (final set in queries) {
        index++;
        const focus = String.fromEnvironment('FOCUS');
        if (focus.isNotEmpty && !focus.split(',').contains(index.toString())) {
          continue;
        }
        final calls = <String>[];
        var steps = 0;
        final chat = ChatEngine(
          router,
          model,
          (payload) async {
            if (++steps > 5) throw const FormatException();
            // Report the shape of the synthetic tool call for quality grading.
            // Avoid logging the prompt, tool payloads or model reasoning.
            for (final m in rows(payload['messages'])) {
              for (final call in rows(m['tool_calls'])) {
                final f = call['function'];
                if (f?['name'] != AgentProjects.inspect) continue;
                final a = f['arguments'];
                final fields = (a is String ? jsonDecode(a) : a) as Json;
                final shape = fields.map(
                  (key, v) => MapEntry(key, v.runtimeType.toString()),
                );
                if (!calls.contains('inspect $shape')) {
                  calls.add('inspect $shape');
                }
              }
            }
            if (path != '') return local.request(payload);
            final req = await client.postUrl(
              Uri.parse('http://127.0.0.1:11434/v1/chat/completions'),
            );
            req.followRedirects = false;
            req.headers.contentType = ContentType.json;
            req.add(
              utf8.encode(
                jsonEncode({
                  ...payload,
                  'temperature': 0,
                  'max_tokens': 650,
                  'reasoning_effort': 'none',
                }),
              ),
            );
            final res = await req.close().timeout(const Duration(minutes: 2));
            return jsonDecode(await res.transform(utf8.decoder).join());
          },
          () => true,
          (line) {
            if (line.startsWith('Pending') ||
                line.contains(AgentProjects.inspect)) {
              calls.add(line);
            }
          },
          embedded: path.isNotEmpty,
        );
        for (final q in set) {
          steps = 0;
          calls.clear();
          try {
            final result = await chat.send(q);
            stdout.writeln(
              'SCENARIO $index $calls => ${result.replaceAll("\n", " ").substring(0, result.length.clamp(0, 600))}',
            );
          } catch (e) {
            stdout.writeln('SCENARIO $index $calls ERROR $e');
          }
        }
      }
    },
    skip: !const bool.fromEnvironment('RUN_ASSISTANT_FIXTURES'),
    timeout: const Timeout(Duration(minutes: 30)),
  );
}
