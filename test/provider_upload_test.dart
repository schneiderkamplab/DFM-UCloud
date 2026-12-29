import 'dart:convert';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/upload_receipts.dart';

import 'provider_codec.dart';
import 'provider_media_fixture.dart';
import 'fixture_controls.dart';

class _Upload extends ProviderMediaFixture {
  final ops = <String>[];
  final messages = <List<int>>[];
  bool failRemove = false, stall = false;
  int creates = 0;
  _Upload() {
    chatState['models'] = [
      {
        'name': 'Fixture model',
        'capabilities': ['Vision', 'TextGeneration'],
      },
    ];
  }
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    final reply = await super.request(
      path,
      project: project,
      body: body,
      query: query,
    );
    if (path == 'files/browse' && query['next'] != null) {
      reply['items'].first['id'] = '/1/notes.pdf';
    }
    return reply;
  }

  @override
  Future<List<int>> fileBytes(
    String? project,
    String path, {
    int limit = 1048576,
  }) async {
    if (project != 'nlp' || path != '/1/notes.pdf') {
      throw StateError('Unexpected fixture file');
    }
    return utf8.encode('%PDF-1.6');
  }

  @override
  Future<ProviderChannel> providerChannel(Json session) async {
    final transport = await super.providerChannel(session);
    final stream = channels.last;
    return (
      events: transport.events,
      close: transport.close,
      send: (frame) async {
        if (frame.first == 17) messages.add(frame.sublist(17));
        if (frame.first != 32) return transport.send(frame);
        final op = utf8
            .decode(frame.sublist(18, 18 + frame[17]))
            .replaceFirst('inferenceAttachment', '');
        ops.add(op);
        if (op == 'Append' && stall) return;
        stream.add(<int>[
          33,
          ...List.filled(8, 0),
          ...frame.sublist(1, 9),
          if (op == 'Delete' && failRemove) 1 else 0,
          ...fixtureMap({
            if (op == 'Create') 'id': 'sample-${++creates}',
            if (op == 'ConvertToMarkdown') 'id': 'converted',
          }),
        ]);
      },
    );
  }
}

void main() => registerUploads();
void registerUploads({bool native = false}) {
  test('Upload records reject stale files, uncertain persistence and other active composers', () async {
    Json? saved;
    var now = DateTime.utc(2026, 1, 1);
    var locked = true;
    UploadReceipts start() =>
        UploadReceipts('isolated provider', () async => saved, (value) async {
          if (locked) throw StateError('Storage unavailable');
          saved = value == null ? null : {'data': value};
        }, now: () => now);
    final first = start(), other = start();
    addTearDown(first.close);
    addTearDown(other.close);
    await expectLater(first.prepare(), throwsA(isA<Problem>()));
    expect(saved, isNull);
    locked = false;
    await first.prepare();
    await Future.wait([first.register('a'), other.register('b')]);
    expect(await other.recover(), isEmpty);
    await expectLater(other.release({'a'}, sending: true), throwsStateError);
    locked = true;
    await expectLater(first.release({'a'}, sending: true), throwsStateError);
    locked = false;
    await other.release({'b'}, sending: true);
    now = now.add(const Duration(hours: 1));
    await expectLater(
      first.release({'a'}, sending: true),
      throwsA(isA<Problem>()),
    );
    first.close();
    expect(await other.recover(), {'a'});
    await other.release({'a'});
    expect(saved, isNull);
  });
  if (!native) setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  Future<void> tap(WidgetTester t, String label) async {
    final control = find.text(label);
    await t.waitForControl(control);
    if (native) debugPrint('Upload fixture · $label');
    await t.ensureVisible(control.first);
    await t.pump(const Duration(milliseconds: 350));
    await t.waitForControl(control.first.hitTestable());
    await t.tap(control.first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 450));
  }

  Future<void> reopen(WidgetTester t, _Upload api) async {
    await t.pumpWidget(const SizedBox());
    await t.pumpAndSettle();
    await t.pumpWidget(MaterialApp(home: Home(api, () {})));
    await t.pumpAndSettle();
    final dynamic home = t.state(find.byType(Home));
    home.goSpace('nlp', 'Test workspace', 4);
    await t.pumpAndSettle();
    for (final label in [
      'AI',
      'Workspace chat',
      'Test conversation',
      'Open workspace chat',
    ]) {
      await tap(t, label);
    }
  }

  testWidgets(
    'Provider document from Drives converts and removes the upload before sending text',
    (t) async {
      final api = _Upload();
      await reopen(t, api);
      final button = find.byWidgetPredicate(
        (w) =>
            w is PopupMenuButton<String> &&
            w.tooltip == 'Attach file' &&
            w.enabled,
      );
      await t.waitForControl(button.hitTestable());
      await t.tap(button);
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      for (final label in ['Drives', 'Research data', 'Load more']) {
        await tap(t, label);
      }
      await t.waitForControl(find.text('notes.pdf').hitTestable());
      await t.tap(find.text('notes.pdf'));
      for (final label in ['Copy into chat draft?', 'Upload to fixture?']) {
        await t.waitForControl(find.text(label));
        await t.pump(const Duration(milliseconds: 500));
        await t.tap(find.text('Confirm'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
      }
      await t.waitForControl(find.text('notes.pdf'));
      expect(api.ops, ['Create', 'Append', 'ConvertToMarkdown', 'Delete']);
      expect(api.events, ['openThread']);
      await t.enterText(find.byType(TextField).last, 'Summarize');
      await t.tap(find.byTooltip('Send'));
      await t.pump(const Duration(milliseconds: 500));
      expect(api.events, ['openThread', 'chatComposer']);
      expect(api.messages.last, [
        ...text('chatComposer'),
        ...text('click'),
        ...encodeFixture({
          'prompt': 'Summarize',
          'attachments': [
            {
              'kind': 'text',
              'fileName': 'notes.pdf',
              'text': 'Synthetic speaker · Test sentence',
              'attachmentId': '',
              'url': '',
            },
          ],
        }),
      ]);
      await t.pumpWidget(const SizedBox());
    },
  );
  if (native) return;
  Future<void> attach(
    WidgetTester t, {
    bool pdf = false,
    bool stall = false,
  }) async {
    final bytes = pdf
        ? utf8.encode('%PDF-1.6')
        : base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVQYV2NgAAIAAAUAAarVyFEAAAAASUVORK5CYII=',
          );
    t.widget<DropTarget>(find.byType(DropTarget).last).onDragDone!(
      DropDoneDetails(
        files: [
          DropItemFile.fromData(
            Uint8List.fromList(bytes),
            path: pdf ? 'notes.pdf' : 'image.png',
            length: bytes.length,
          ),
        ],
        localPosition: Offset.zero,
        globalPosition: Offset.zero,
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 450));
    await t.tap(find.text('Confirm'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    if (!stall) await t.pumpAndSettle();
  }

  const review = 'Review unfinished uploads (1)';
  testWidgets(
    'Unfinished provider upload survives a new view, stays scoped and requires cleanup confirmation',
    (t) async {
      final api = _Upload()..stall = true;
      await reopen(t, api);
      await attach(t, stall: true);
      expect(api.ops, ['Create', 'Append']);
      final host = api.address;
      api.address = 'https://other.invalid/inference/playground';
      await reopen(t, api);
      expect(find.text(review), findsNothing);
      api.address = host;
      await reopen(t, api);
      await tap(t, review);
      await tap(t, 'Cancel');
      expect(api.ops, ['Create', 'Append']);
      api.failRemove = true;
      await tap(t, review);
      await tap(t, 'Confirm');
      await reopen(t, api);
      api.failRemove = false;
      await tap(t, review);
      await tap(t, 'Confirm');
      await reopen(t, api);
      expect(find.text(review), findsNothing);
      expect(api.ops, ['Create', 'Append', 'Delete', 'Delete']);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final pdf in [false, true]) {
    testWidgets(
      'An unacknowledged message never offers removal of sent media · PDF $pdf',
      (t) async {
        final api = _Upload();
        await reopen(t, api);
        await attach(t, pdf: pdf);
        expect(find.text(pdf ? 'notes.pdf' : 'image.png'), findsOneWidget);
        await t.enterText(find.byType(TextField).last, 'Describe the example.');
        await t.tap(find.byTooltip('Send'));
        await t.pump();
        expect(api.events.where((v) => v == 'chatComposer'), hasLength(1));
        await reopen(t, api);
        expect(find.text(review), findsNothing);
        expect(api.ops, [
          'Create',
          'Append',
          if (pdf) ...['ConvertToMarkdown', 'Delete'],
        ]);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
