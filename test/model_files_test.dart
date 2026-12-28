import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:ucloud_app/chat_model.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/embedded_chat.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/model_files.dart';

class _FixturePaths extends PathProviderPlatform {
  final String? root;
  _FixturePaths(this.root);
  @override
  Future<String?> getApplicationSupportPath() async => root;
}

void main() {
  final original = PathProviderPlatform.instance;
  tearDown(() => PathProviderPlatform.instance = original);
  test('HF metadata pins a revision and filters unsupported and unsafe files', () {
    expect(defaultFile.valid, true);
    for (final id in [
      '../bad',
      'https://invalid',
      'org/name?key',
      'a/b/c',
      'user@host/model',
    ]) {
      expect(ModelFile.validRepo(id), false);
    }
    final result = ModelFile.parse('lab/model', {
      'sha': defaultFile.revision,
      'siblings': [
        for (final name in [
          'chat.gguf',
          '../bad.gguf',
          'mmproj.gguf',
          'model-00001-of-00002.gguf',
          'readme.md',
        ])
          {
            'rfilename': name,
            'size': 16,
            'lfs': {'sha256': defaultFile.digest},
          },
        {'rfilename': 'unverified.gguf', 'size': 20},
      ],
    });
    expect(
      result.single.url.toString(),
      'https://huggingface.co/lab/model/resolve/${defaultFile.revision}/chat.gguf',
    );
  });
  test(
    'GGUF verification, persistent selection, removal and corruption',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final dir = await Directory.systemTemp.createTemp('gguf-test');
      addTearDown(() => dir.delete(recursive: true));
      PathProviderPlatform.instance = _FixturePaths(dir.path);
      final data = utf8.encode('GGUFfixture');
      final item = ModelFile(
        'lab/test',
        'test.gguf',
        defaultFile.revision,
        sha256.convert(data).toString(),
        data.length,
      );
      final file = await ModelFile.file(item.digest);
      await file.writeAsBytes(data);
      await item.verify(file);
      await File('${file.path}.json').writeAsString(jsonEncode(item.json));
      expect((await ModelFile.installed()).single.digest, item.digest);
      await ChatProfile.builtin(
        'gguf',
        item.name,
        digest: item.digest,
      ).save('fixture');
      final saved = (await ChatProfile.load('fixture'))!;
      expect(saved.base.path, item.digest);
      expect(saved.token, isEmpty);
      await file.writeAsString('GGUFchanged');
      await expectLater(item.verify(file), throwsA(isA<Problem>()));
      await item.remove();
      expect(await ModelFile.installed(), isEmpty);
      await expectLater(saved.request({}), throwsA(isA<Problem>()));
    },
  );
  test('Local replies omit thinking markers and unfinished reasoning', () {
    String content(String value) =>
        embeddedCompletion(value, [])['choices'][0]['message']['content'];
    expect(content('<think>draft</think> **Answer**'), '**Answer**');
    expect(content('</think>Ready'), 'Ready');
    expect(content('<think>incomplete'), isEmpty);
  });
  test('Local tool history preserves the name of the requested action', () {
    final msg = embeddedCompletion('', [
      (name: 'ucloud_jobs', args: <String, dynamic>{}),
    ])['choices'][0]['message'];
    final messages = EmbeddedChat.history([
      {'role': 'assistant', ...msg as Map},
      {'role': 'tool', 'tool_call_id': 'local_1', 'content': '[]'},
    ]);
    expect(messages.last.toJson()['name'], 'ucloud_jobs');
  });
  testWidgets(
    'Switching to downloads clears endpoint credentials at phone width',
    (t) async {
      PathProviderPlatform.instance = _FixturePaths(null);
      t.view.physicalSize = const Size(340, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = Preview();
      addTearDown(api.close);
      await t.pumpWidget(
        MaterialApp(
          home: ModelSettings(
            api,
            {},
            ChatProfile('https://example.invalid/v1', 'test', 'synthetic'),
          ),
        ),
      );
      await t.tap(find.byType(DropdownButtonFormField<String>).first);
      await t.pumpAndSettle();
      await t.tap(find.text('On device · llama.cpp').last);
      await t.pumpAndSettle();
      expect(find.text(defaultRepo), findsOneWidget);
      expect(find.text('API base URL'), findsNothing);
      expect(find.byTooltip('Download'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
