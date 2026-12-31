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
  test('Closing a model twice prevents preparation and inference even without a model file', () async {
    final session = EmbeddedChat('absent.gguf');
    await session.close();
    await session.close();
    final cancelled = throwsA(
      isA<Problem>().having((e) => e.text, 'message', 'Generation cancelled.'),
    );
    await expectLater(session.prepare({'messages': []}), cancelled);
    await expectLater(session.request({'messages': []}), cancelled);
  });

  test(
    'A model removed before first use reports a recoverable download problem',
    () async {
      final dir = await Directory.systemTemp.createTemp('missing-model-');
      addTearDown(() => dir.delete(recursive: true));
      final session = EmbeddedChat('${dir.path}/missing.gguf');
      addTearDown(session.close);
      await expectLater(
        session.request({'messages': []}),
        throwsA(
          isA<Problem>().having(
            (e) => e.text,
            'message',
            contains('Could not run this GGUF'),
          ),
        ),
      );
    },
  );

  test('Embedded tool schemas omit repeated workspace IDs only', () {
    final project = {
      'type': 'string',
      'enum': List.generate(18, (i) => 'unique-workspace-$i'),
    };
    final schema = {
      'properties': {
        'projectId': project,
        'sourceProjectId': project,
        'projectIds': {'type': 'array', 'items': project},
        'state': {
          'type': 'string',
          'enum': ['RUNNING', 'IN_QUEUE'],
        },
      },
      'required': ['sourceProjectId'],
    };
    final params = templateParameters(schema);
    expect(params.length, 4);
    final encoded = jsonEncode(params.map((p) => p.toJsonSchema()).toList());
    expect(encoded, isNot(contains('unique-workspace')));
    expect(encoded, contains('RUNNING'));
    expect(jsonEncode(schema), contains('unique-workspace-17'));
  });
  final original = PathProviderPlatform.instance;
  tearDown(() => PathProviderPlatform.instance = original);
  test('Embedded presets pin three verified single-file downloads', () {
    expect(defaultFile.repo, 'unsloth/gemma-4-E2B-it-GGUF');
    expect(ModelPreset.custom.file, isNull);
    final files = ModelPreset.values.map((p) => p.file).whereType<ModelFile>();
    expect(files.map((f) => f.size), [3106738272, 730899072, 532517120]);
    for (final f in files) {
      expect(f.valid, isTrue);
      expect(f.name, endsWith('Q4_K_M.gguf'));
      expect(ModelPreset.forFile(f).file, same(f));
    }
  });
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
        contextSize: 32768,
      ).save('fixture');
      final saved = (await ChatProfile.load('fixture'))!;
      expect(saved.base.path, item.digest);
      expect(saved.contextSize, 32768);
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
      await t.tap(find.text("Models"));
      await t.pumpAndSettle();
      expect(find.text(defaultFile.repo), findsOneWidget);
      expect(find.text('API base URL'), findsNothing);
      Future<void> tap(Finder what) async {
        await t.ensureVisible(what);
        await t.pumpAndSettle();
        await t.tap(what);
        await t.pumpAndSettle();
      }

      Future<void> select(ModelPreset preset) async {
        await tap(find.byType(DropdownButtonFormField<ModelPreset>));
        await tap(find.text(preset.title).last);
      }

      await tap(find.text("Configuration"));
      await tap(find.byType(DropdownButtonFormField<int>));
      await tap(find.text('64K').last);
      expect(find.text('64K'), findsOneWidget);
      await tap(find.text('Models'));
      await tap(find.text('Download 3.11 GB'));
      expect(find.text('Download model?'), findsOneWidget);
      await tap(find.text('Cancel'));
      await select(ModelPreset.liquid);
      expect(find.text('Download 731 MB'), findsOneWidget);
      await select(ModelPreset.qwen);
      expect(find.text('Download 533 MB'), findsOneWidget);
      await select(ModelPreset.custom);
      expect(find.text('Download 533 MB'), findsNothing);
      await t.enterText(find.byType(TextField), '../invalid');
      await tap(find.text('List files'));
      expect(
        find.textContaining('Enter a Hugging Face ID like'),
        findsOneWidget,
      );
      await select(ModelPreset.gemma);
      expect(find.text('Download 3.11 GB'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Use model'),
            )
            .onPressed,
        isNull,
      );
      expect(t.takeException(), isNull);
    },
  );
}
