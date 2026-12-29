import 'dart:convert';

import 'package:ucloud_app/invitation.dart';

import 'package:flutter/material.dart';
import 'package:ucloud_app/application_source.dart';
import 'package:ucloud_app/storage_map.dart';

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/parameter_import.dart';
import 'package:ucloud_app/provider_inputs.dart';
import 'package:ucloud_app/ucx.dart';

void main() {
  test('Usage separates unpriced requests, cached rates and zero cost', () {
    expect(creditRate(1000001), '1.000001 credits');
    expect(creditRate(null), 'Unavailable');
    expect(creditRate(0), '0 credits');
    final usage = {
      'chat.usage.lastQuery.input': 1000000,
      'chat.usage.lastQuery.cachedInput': 2000000,
      'chat.usage.lastQuery.output': 500000,
    };
    expect(
      textCost(usage, {
        'input': 1000000,
        'cachedInput': 500000,
        'output': 3000000,
      }),
      3.5,
    );
    expect(textCost(usage, {'input': 1000000, 'output': 3000000}), isNull);
    expect(textCost({}, {}), isNull);
    expect(
      textCost(
        {
          ...usage,
          'chat.usage.session.input': 2000000,
          'chat.usage.session.output': 0,
          'chat.usage.session.cachedInput': 0,
        },
        {'input': 1000000},
        session: true,
      ),
      2,
    );
    expect(textCost(usage, {'input': 1000000}, session: true), isNull);
  });
  test(
    'Setup examples carry a validated subset of settings without user data',
    () {
      final v = inferenceExamples(
        Uri.parse('https://models.invalid/v1'),
        'm',
        settings: {
          'chat.systemPrompt': 'private',
          'chat.temperature': 0.5,
          'chat.topP': 2,
          'chat.logprobs': false,
          'chat.topLogprobs': 4,
          'chat.streaming': true,
          'chat.messages': ['private'],
        },
      );
      final request = jsonDecode(v['Example request']!);
      expect(request['temperature'], 0.5);
      expect(request['stream'], true);
      expect(request.containsKey('top_logprobs'), isFalse);
      expect(request.containsKey('top_p'), isFalse);
      expect(v.values.join(), isNot(contains('private')));
    },
  );

  test('Inference examples keep environment placeholders and reject unsafe interpolation', () {
    final endpoint = Uri.parse('https://models.example.invalid/v1');
    final values = inferenceExamples(endpoint, 'org/model');
    expect(values, hasLength(5));
    String by(String label) =>
        values.entries.singleWhere((e) => e.key.startsWith(label)).value;
    expect(by('VS Code'), contains(endpoint.toString()));
    expect(by('Codex'), contains('env_key = "INFERENCE_KEY"'));
    expect(
      jsonDecode(by('OpenCode'))['provider']['ucloud']['settings']['baseURL'],
      endpoint.toString(),
    );
    expect(by('Compatible'), contains(r'Bearer $INFERENCE_KEY'));
    expect(jsonDecode(by('Example'))['model'], 'org/model');
    for (final url in [
      'http://example.invalid',
      'https://example.invalid/?p=1',
      'https://user@example.invalid',
    ]) {
      expect(
        inferenceExamples(Uri.parse(url), 'test').keys.single,
        'Example request',
      );
    }
    expect(
      inferenceExamples(endpoint, "model' text").keys.single,
      'Example request',
    );
  });

  test('provider tool cards preserve timeout, errors and cap long output', () {
    final trace = providerTrace({
      'body':
          'Arguments:\n{"command":"echo fixture"}\nResult:\n${jsonEncode({'stdout': 'a' * 9000, 'timed_out': true, 'stderr': 'stopped', 'exit_code': 1})}\nError:\nProvider failure',
    });
    expect(trace['Command'], 'echo fixture');
    expect(trace['Exit status'], '1');
    expect(trace['Standard error'], 'stopped');
    expect(trace['Error'], 'Provider failure');
    expect(trace['Timeout'], isNotNull);
    expect(trace['Output'], endsWith('(preview truncated)'));
    final web = providerTrace({
      'text': '{"url":"https://fixture.invalid/page?private=value"}',
      'body': 'Result:\n{"stdout":"unavailable"}',
    });
    expect(web['Requested site'], 'fixture.invalid');
    expect(web.values.join(), isNot(contains('private')));
  });
  test(
    'invitation preview accepts only the configured project and share routes',
    () {
      const base = 'https://cloud.example';
      expect(invitation('$base/app/projects/invite/test', base)?.project, true);
      expect(invitation('$base/app/shares/invite/test', base)?.project, false);
      for (final value in [
        '$base.evil/app/projects/invite/test',
        '$base/app/shares/invite/a%2Fb',
        '$base/app/projects/invite/test?a=b',
        '$base/app/projects/invite/',
        'http://cloud.example/app/shares/invite/test',
      ]) {
        expect(invitation(value, base), isNull);
      }
    },
  );
  test(
    'private source keeps argument order and rejects malformed documents',
    () {
      const yaml = '''application: v2
name: example
version: "1"
software: {type: Container, image: demo}
parameters: {z: {}, a: {}}''';
      final original = yaml.replaceFirst(
        'name: example',
        'name: "custom-example"',
      );
      expect(
        privateVersionSource(original, 'custom-example', '1'),
        yaml.replaceFirst('name: example', 'name: "example"'),
      );
      expect(
        () => privateVersionSource(original, 'custom-example', '2'),
        throwsA(isA<Problem>()),
      );
      final app = privateApplication(yaml);
      expect(app['name'], 'custom-example');
      expect(app['parametersOrder'], ['z', 'a']);
      for (final value in [
        '[]',
        yaml.replaceFirst('example', 'custom-test'),
        yaml.replaceFirst('"1"', '1'),
        'application: [',
      ]) {
        expect(() => privateApplication(value), throwsA(isA<Problem>()));
      }
    },
  );
  testWidgets('storage map counts direct children once and opens a folder', (
    tester,
  ) async {
    final entries = storageChildren('/123', [
      {'path': '/123', 'sizeInBytes': 110},
      {'path': '/123/a', 'sizeInBytes': 105, 'type': 'DIRECTORY'},
      {'path': '/123/a/file', 'sizeInBytes': 105},
      {'path': '/123/b', 'sizeInBytes': 5},
      {'path': '/1234/c', 'sizeInBytes': 30},
    ]);
    expect(entries.map((e) => e.bytes), [105, 5]);
    String? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StorageMap(entries, (path) => opened = path, (n) => '$n B'),
        ),
      ),
    );
    await tester.tap(find.text('a · 105 B'));
    expect(opened, '/123/a');
  });

  test(
    'provider RPC handles binary, reversed responses, append and disconnect',
    () async {
      final session = UcxSession()..ready = true;
      final output = <List<int>>[];
      Future<void> send(List<int> data) async => output.add(data);
      final first = session.rpc('one', {
        'data': Uint8List.fromList([128, 255]),
      }, send);
      final second = session.rpc('two', {}, send);
      expect(output.first.first, 32);
      expect(output.first.sublist(output.first.length - 7), [
        7,
        0,
        0,
        0,
        2,
        128,
        255,
      ]);
      List<int> header(int op, int id) => [op, ...List.filled(15, 0), id];
      session.receive([...header(33, 2), 0, 0, 0, 0, 1, 2, 105, 100, 4, 1, 65]);
      expect(await second, {'id': 'A'});
      session.receive([...header(33, 1), 0, 0, 0, 0, 0]);
      expect(await first, isEmpty);
      session.receive([...header(22, 0), 1, 97, 1, 98]);
      expect(session.model['a'], 'b');
      final failed = expectLater(
        session.rpc('third', {}, send),
        throwsStateError,
      );
      session.disconnect();
      await failed;
    },
  );
  test(
    'text editor preserves BOM and rejects NUL, malformed or oversized input',
    () {
      final bytes = [239, 187, 191, ...utf8.encode('æ\r\n')];
      expect(encodeDocument(decodeDocument(bytes), bytes), bytes);
      for (final data in [
        [0],
        [255],
        List.filled(131073, 32),
      ]) {
        expect(() => decodeDocument(data), throwsFormatException);
      }
    },
  );
  test('provider limits, media capabilities and commands', () {
    expect(attachmentKind('doc.PDF'), 'convertible');
    expect(unsupportedInput('video', {}, []), isNotNull);
    expect(unsupportedInput('image', {}, ['Vision']), isNull);
    expect(
      validateCommand(
        '/image draw',
        ['video'],
        {'imageGenerationModel': 'model'},
      ),
      isNotNull,
    );
    expect(
      validateCommand(
        '/transcribe',
        ['audio'],
        {'transcriptionModel': 'model'},
      ),
      isNull,
    );
    expect(providerSetting('topP', '1.1'), isNull);
    expect(providerSetting('unknown', '0'), isNull);
    expect(providerSetting('presencePenalty', '-2'), -2);
    expect(providerSetting('frequencyPenalty', '2.1'), isNull);
    expect(providerSetting('temperature', 'NaN'), isNull);
    expect(providerSetting('temperature', '0'), 0);
    expect(providerSetting('topLogprobs', '21'), isNull);
    expect(providerSetting('maxCompletionTokens', '1.5'), isNull);
  });
  test('firewall rejects reversed, duplicate and invalid ranges', () {
    expect(parseFirewall('tcp 22\nUDP 22-24').last, {
      'protocol': 'UDP',
      'start': 22,
      'end': 24,
    });
    for (final value in [
      'TCP 0',
      'TCP 111111',
      'TCP 50-42',
      'FTP 9',
      'UDP 2-4\nUDP 4',
    ]) {
      expect(() => parseFirewall(value), throwsA(isA<Problem>()));
    }
    expect(parseFirewall(''), isEmpty);
  });
  for (final version in [1, 2, 3]) {
    test(
      'JobParameters v$version imports false, drops stale bindings and invalid paths',
      () {
        final spec = {
          'application': {'name': 'app', 'version': '1'},
          'parameters': {
            'a': version == 1 ? false : {'type': 'boolean', 'value': false},
            'unknown': true,
          },
          'sshEnabled': true,
          'hostname': 'machine',
          if (version == 1)
            'mountedFolders': [
              {'ref': '/drive/dir'},
              {'ref': '/drive/../bad'},
            ]
          else
            'resources': [
              {'type': 'file', 'path': '/drive/dir', 'readOnly': false},
              {'type': 'network_ip', 'id': 'stale'},
            ],
        };
        final file = ParameterImport.parse(
          jsonEncode({
            'siteVersion': version,
            if (version == 1) ...spec else 'request': spec,
          }),
        );
        expect(file.reference, 'app:1');
        final draft = file.prepare({
          'a': {'type': 'boolean'},
        });
        expect(draft.parameters['a']['value'], false);
        expect(draft.resources.single['readOnly'], false);
        expect(draft.omitted.length, 2);
        expect(draft.hostname, 'machine');
        expect(draft.sshEnabled, true);
      },
    );
  }
  test('unknown exports do not silently become empty drafts', () {
    expect(
      () => ParameterImport.parse('{"siteVersion":9}'),
      throwsA(isA<Problem>()),
    );
  });
}
