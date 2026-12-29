import 'dart:convert';
import 'dart:io';

import 'package:ucloud_app/ucx.dart';

import '../../test/provider_codec.dart';

void main(List<String> arguments) {
  if (arguments.singleOrNull == 'verify') {
    final session = UcxSession();
    for (final raw in jsonDecode(stdin.readLineSync()!) as List) {
      session.receive(base64Decode(raw));
    }
    if (session.model['chat.modelId'] != 'Fixture model' ||
        session.messages.last['content'] != 'Check the queue for Training' ||
        session.model['chat.internetPermission']['active'] != false ||
        session.model['userInput'] != 'Æ🔬' * 3000) {
      throw const FormatException('Official UCX response did not round-trip');
    }
    return;
  }

  const thread = {
    'id': 'test',
    'title': 'Test conversation',
    'updatedAt': 100000,
  };
  final mount = [
    ...header(18),
    ...text('test'),
    ...fixtureNode('root', 'box'),
    ...fixtureMap({
      'currentThreadId': 'test',
      'threads': [thread],
      'chat.modelId': 'Fixture model',
      'models': [
        {
          'name': 'Fixture model',
          'title': 'Fixture model',
          'capabilities': ['TextGeneration'],
          'contextWindow': 8192,
        },
      ],
      'chat.messages': [
        {'role': 'user', 'content': 'Unrelated message', 'messageIndex': 0},
        {
          'role': 'assistant',
          'modelName': 'Fixture model',
          'messageIndex': 1,
          'content': 'Check the queue for Training',
        },
      ],
      'chat.internetPermission': {
        'active': true,
        'threadId': 'test',
        'url': 'https://fixture.invalid/',
      },
    }),
  ];
  final client = UcxSession();
  stdout.write(
    jsonEncode({
      'open': base64Encode(mount),
      'hello': base64Encode(client.hello({'jobId': '123'})),
      'input': base64Encode(client.input('chat.systemPrompt', 'Æ🔬' * 3000)),
      'answer': base64Encode(
        client.click('internetPermissionResponse', {
          'threadId': 'test',
          'granted': false,
        }),
      ),
      'deny': base64Encode([
        ...header(19),
        ...fixtureMap({
          'chat.internetPermission': {'active': false},
        }),
      ]),
    }),
  );
}
