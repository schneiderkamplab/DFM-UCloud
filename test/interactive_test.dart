import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/interactive.dart';
import 'package:ucloud_app/remote_frame.dart';
import 'package:ucloud_app/provider_inputs.dart';
import 'package:ucloud_app/connections.dart';
import 'package:ucloud_app/cloud.dart';

void main() {
  test(
    'Usage stays with the replying model and avoids mixed session prices',
    () {
      final turns = <Json>[
        {'role': 'assistant', 'modelName': 'first'},
      ];
      final data = <String, dynamic>{
        'chat.modelId': 'second',
        'chat.messages': turns,
        'models': [
          for (final name in ['first', 'second'])
            {
              'name': name,
              'pricePerMillion': {'input': name == 'first' ? 1000000 : 2000000},
            },
        ],
        for (final key in ['session', 'lastQuery']) ...{
          'chat.usage.$key.input': 1000000,
          'chat.usage.$key.cachedInput': 0,
          'chat.usage.$key.output': 0,
        },
      };
      expect(conversationCost(data), (
        lastModel: 'first',
        last: 1.0,
        session: 1.0,
        mixed: false,
      ));
      turns.add({'role': 'assistant', 'modelName': 'second'});
      expect(conversationCost(data), (
        lastModel: 'second',
        last: 2.0,
        session: null,
        mixed: true,
      ));
      turns.add({'role': 'assistant', 'modelName': 'unlisted'});
      expect(conversationCost(data).last, isNull);
      turns.add({
        'role': 'assistant',
        'modelName': 'second',
        'directImage': true,
      });
      expect(conversationCost(data).last, isNull);
    },
  );

  test('only the requested job and rank may initialize a provider shell', () {
    final Json reply = {
      'providerDomain': 'https://example.invalid',
      'providerId': 'fixture',
      'session': {
        'type': 'shell',
        'jobId': '5',
        'rank': 2,
        'sessionIdentifier': 'fixture',
      },
    };
    expect(
      () => ProviderShell(reply, 'project', 'person', job: '6', rank: 2),
      throwsFormatException,
    );
    expect(
      () => ProviderShell(reply, 'project', 'person', job: '5', rank: 1),
      throwsFormatException,
    );
    final shell = ProviderShell(reply, 'project', 'person', job: '5', rank: 2);
    expect(shell.uri.scheme, 'wss');
    expect(shell.uri.path, '/ucloud/fixture/websocket');
    final init = jsonDecode(shell.initialize(100, 30));
    expect(init['payload']['cols'], 100);
    expect(init['project'], 'project');
    expect(init['streamId'], '0');
    expect(init['call'], 'jobs.compute.fixture.shell.open');
    final input = jsonDecode(shell.frame({'type': 'input', 'data': '\r'}));
    expect(input['streamId'], '1');
    expect(input['payload']['data'], '\r');
    expect(input.containsKey('bearer'), isFalse);
    String message(String id) => jsonEncode({
      'type': 'message',
      'streamId': id,
      'payload': {'data': 'fixture'},
    });
    expect(shell.output(message('1')), isNull);
    expect(shell.output(message('0')), 'fixture');
  });
  test('desktop discovery preserves rank and named targets', () {
    final info = JobConnections({
      'specification': {'replicas': 2},
      'status': {
        'resolvedApplication': {
          'invocation': {
            'vnc': {'port': 5900},
          },
        },
      },
      'updates': [
        {'status': 'Target: {"type":"VNC","rank":1,"target":"editor"}'},
      ],
    }, []);
    expect(info.desktops.length, 3);
    expect(info.web, isEmpty);
    final Json reply = {
      'providerDomain': 'https://example.invalid',
      'session': {'type': 'vnc', 'jobId': '5', 'rank': 1, 'url': '/session'},
    };
    expect(desktopAddress(reply, '5', 1).scheme, 'wss');
    expect(() => desktopAddress(reply, '5', 0), throwsFormatException);
    reply['session']['url'] = 'ws://example.invalid';
    expect(() => desktopAddress(reply, '5', 1), throwsFormatException);
  });
  for (final invalid in [false, true]) {
    test('fragmented remote framebuffer, invalid bounds $invalid', () async {
      final responses = <List<int>>[];
      final input = [
        ...ascii.encode('RFB 003.008\n'),
        1,
        1,
        0,
        0,
        0,
        0,
        0,
        2,
        0,
        1,
        ...List.filled(20, 0),
        2,
        3,
        0,
        0,
        0,
        0,
        0,
        0,
        1,
        65,
        0,
        0,
        0,
        1,
        0,
        1,
        0,
        0,
        0,
        invalid ? 2 : 1,
        0,
        1,
        0,
        0,
        0,
        0,
        255,
        1,
        2,
        0,
      ];
      final remote = RemoteFrame((
        events: Stream.fromIterable(input.map((v) => Uint8List.fromList([v]))),
        send: (frame) async {
          responses.add(frame as List<int>);
        },
        close: () {},
      ));
      addTearDown(remote.close);
      await remote.initialize(null);
      if (invalid) {
        await expectLater(remote.next(initial: true), throwsFormatException);
        return;
      }
      await remote.next(initial: true);
      expect(remote.pixels, [0, 0, 0, 0, 255, 1, 2, 255]);
      await remote.pointer(3, -1, 1);
      expect(responses.last, [5, 1, 0, 1, 0, 0]);
      await remote.key(0xff0d, true);
      expect(responses.last, [4, 1, 0, 0, 0, 0, 255, 13]);
    });
  }
  test('attachment content and command checks precede provider upload', () {
    expect(
      validAttachmentHeader('fixture.jpg', utf8.encode('not an image')),
      isFalse,
    );
    expect(
      validAttachmentHeader('fixture.pdf', utf8.encode('%PDF-1.6')),
      isTrue,
    );
    expect(validAttachmentHeader('fixture.wav', utf8.encode('RIFF')), isFalse);
    expect(validAttachmentHeader('plain.md', utf8.encode('Hello')), isTrue);
    expect(
      validAttachmentHeader('test.png', [137, 80, 78, 71, 13, 10, 26, 10]),
      isTrue,
    );
    expect(
      commandInputError('describe', ['image'], {'imageEditModel': 'edit'}, []),
      isNotNull,
    );
    expect(
      commandInputError(
        '/image change',
        ['image'],
        {'imageEditModel': 'edit'},
        [],
      ),
      isNull,
    );
    expect(
      availableOutput({
        'chat.usage.lastQuery.input': 50,
        'chat.usage.lastQuery.cachedInput': 50,
        'chat.usage.lastQuery.output': 30,
      }, 256),
      126,
    );
    expect(availableOutput({'chat.usage.lastQuery.input': 300}, 256), 0);
    expect(availableOutput({}, null), isNull);
  });
}
