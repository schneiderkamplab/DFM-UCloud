import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/context_window.dart';

void main() {
  test('Window targets respect memory, platform, manual selection and model limits', () {
    const gb = 1024 * 1024 * 1024;
    int target(bool mobile, int setting, int? available) =>
        ContextWindow.target(
          setting,
          mobile: mobile,
          modelBytes: 3 * gb,
          availableBytes: available,
        );
    expect(target(false, 0, 16 * gb), 32768);
    expect(target(true, 0, 8 * gb), 16384);
    expect(target(true, 0, null), 8192);
    expect(target(true, 131072, 4 * gb), 4096);
    expect(target(false, 65536, 16 * gb), 65536);
    expect(
      ContextWindow.trainedLimit({
        'general.architecture': 'example',
        'example.context_length': '12288',
      }),
      12288,
    );
  });
  Future<int> measure(List<Json> messages) async => jsonEncode(messages).length;
  test(
    'Drop entire stale turns and keep calls paired without modifying history',
    () async {
      final history = <Json>[
        {'role': 'system', 'content': 'policy'},
        {'role': 'user', 'content': 'old'},
        {
          'role': 'assistant',
          'tool_calls': [
            {'id': 'one'},
          ],
        },
        {'role': 'tool', 'tool_call_id': 'one', 'content': 'x' * 4000},
        {'role': 'assistant', 'content': 'summary'},
        {'role': 'user', 'content': 'new'},
      ];
      final fit = await fitContext(history, 4096, measure, reduced: true);
      expect(fit.messages, [history.first, history.last]);
      expect(history.length, 6);
      expect(fit.usage.compacted, isTrue);
      expect(fit.usage.reduced, isTrue);
      expect(fit.usage.reserved, 1024);
    },
  );
  test('Shorten examples before losing grant facts and follow-ups', () async {
    final history = <Json>[
      {'role': 'system', 'content': 'policy'},
      {'role': 'user', 'content': 'draft'},
      {
        'role': 'assistant',
        'tool_calls': [
          {'id': 'one'},
        ],
      },
      {
        'role': 'tool',
        'tool_call_id': 'one',
        'content': jsonEncode({
          'givers': [
            {'title': 'Selected'},
          ],
          'previousApplications': [
            {'text': 'retained'},
            {'text': 'x' * 4000},
          ],
        }),
      },
      {'role': 'assistant', 'content': 'how many?'},
      {'role': 'user', 'content': '500 GPU hours'},
    ];
    final fit = await fitContext(history, 4096, measure);
    expect(fit.messages.length, 6);
    expect(fit.messages.last, history.last);
    expect(fit.messages[3]['content'], contains('Selected'));
    expect(fit.messages[3]['content'], contains('retained'));
    expect(fit.messages[3]['content'], contains('"historyLimited":true'));
    expect(history[3]['content'], contains('x' * 4000));
  });
  test('Protect the latest request and leave space for the reply', () async {
    final messages = <Json>[
      {'role': 'system'},
      {'role': 'user'},
    ];
    final fit = await fitContext(messages, 8192, (_) async => 7000);
    expect(fit.usage.reserved, 1176);
    await expectLater(
      fitContext(messages, 8192, (_) async => 8000),
      throwsA(isA<Problem>()),
    );
  });
}
