import 'package:flutter/material.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';

import 'fixture_controls.dart';
import 'task_feed.dart';

class _Files extends Preview with TaskFeed {
  bool batch = false;
  final writes = <(String, String?, Json)>[];
  String destination = 'south';
  bool conflict = false,
      hidden = true,
      missing = false,
      malformed = false,
      locked = false,
      readable = true,
      lost = false;
  int version = 1, sourceVersion = 5;
  Json entry(String id, {bool folder = true}) => {
    'id': id,
    'specification': {
      'product': {'provider': id.startsWith('/1') ? 'north' : destination},
    },
    'status': {
      'type': folder ? 'DIRECTORY' : 'FILE',
      'modifiedAt': id.startsWith('/1') ? sourceVersion : version,
      'sizeInBytes': 33,
      if (id == '/1/Trash') 'icon': 'DIRECTORY_TRASH',
      if (locked && id.startsWith('/2'))
        'resolvedSupport': {
          'support': {
            'files': {'isReadOnly': true},
          },
        },
    },
    'permissions': {
      'myself': [if (readable || !id.startsWith('/1')) 'EDIT'],
    },
  };
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (body != null) {
      writes.add((path, project, body));
      if (lost || batch && writes.length == 2) throw Problem('Lost response');
      return path == 'files/transfer'
          ? {}
          : {
              'responses': [null],
            };
    }
    if (path == 'files/collections/browse') {
      final dest = project == 'vision';
      return {
        'items': [
          {
            'id': dest ? '2' : '1',
            'specification': {
              'title': dest ? 'Archive drive' : 'Research data',
              'product': {'provider': dest ? destination : 'north'},
            },
          },
        ],
      };
    }
    if (path == 'files/retrieve') {
      final id = query['id']!;
      if (missing && id == '/2') throw Problem('Missing destination');
      return entry(id, folder: !id.endsWith('.csv'));
    }
    if (path == 'files/browse') {
      if (query['path'] == '/1') {
        return {
          'items': [
            entry('/1/Training'),
            if (batch) ...[entry('/1/Validation'), entry('/1/Weights')],
          ],
        };
      }
      if (query['path'] != '/2') throw StateError('Unexpected fixture folder');
      if (query['filterHiddenFiles'] != 'false') hidden = false;
      if (query['next'] == null) return {'items': [], 'next': 'p2'};
      return {
        'items': [
          if (malformed) entry('/7/Bad'),
          if (conflict) ...[
            entry('/2/Training'),
            entry('/2/Training.zip', folder: false),
            entry('/2/.table.csv', folder: false),
          ],
        ],
      };
    }
    return super.request(path, project: project, query: query);
  }

  FilePlan plan({bool transfer = true, bool restore = false}) => FilePlan(
    this,
    from: 'nlp',
    to: 'vision',
    source: transfer
        ? '/1/Training'
        : restore
        ? '/1/Trash/.table.csv'
        : '/1/.table.csv',
    target: transfer ? '/2/Training' : '/2/.table.csv',
    move: restore,
    transfer: transfer,
    restore: restore,
    active: () => true,
  );
}

void registerGuidedTransfer({bool native = false}) {
  testWidgets(
    'Guided transfer recovers from a read-only destination and reviews conflicts',
    (t) async {
      final api = _Files()
        ..destination = 'north'
        ..locked = true
        ..conflict = true;
      if (!native) {
        await t.binding.setSurfaceSize(const Size(980, 1080));
        addTearDown(() => t.binding.setSurfaceSize(null));
      }
      await t.pumpWidget(MaterialApp(home: Home(api, () {})));
      await t.pumpAndSettle();
      final dynamic home = t.state(find.byType(Home));
      home.goSpace('nlp', 'Language lab', 5);
      await t.pumpAndSettle();
      Future<void> tap(String label) => t.tapControl(find.text(label).last);
      await tap('Research data');
      await t.tapControl(
        find.descendant(
          of: find.widgetWithText(Card, 'Training'),
          matching: find.byTooltip('Actions'),
        ),
      );
      await tap('Select');
      await tap('Guided transfer');
      await tap('Copy to folder');
      await tap('Browse folders in · Language lab');
      await tap('Medical imaging');
      await tap('Archive drive');
      await tap('Use entire drive');
      expect(find.textContaining('no longer writable'), findsOneWidget);
      api.locked = false;
      await tap('Change destination');
      await tap('Use entire drive');
      await tap('Keep both · rename incoming item');
      await tap('Review transfer');
      expect(find.textContaining('To Medical imaging'), findsOneWidget);
      await tap('Cancel');
      expect(api.writes, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
    variant: native
        ? const DefaultTestVariant()
        : TargetPlatformVariant.all(excluding: {TargetPlatform.fuchsia}),
  );
}

void main() {
  registerGuidedTransfer();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  registerArchiveReview();
  for (final change in [
    'provider',
    'permission',
    'readonly',
    'file',
    'parent',
    'collision',
    'page',
    'user',
    'receipt',
  ]) {
    test(
      'Transfer stops after changed $change without fallback or retry',
      () async {
        final api = _Files();
        final r = (await FilePlan.prepare([api.plan()])).single;
        switch (change) {
          case 'provider':
            api.destination = 'north';
          case 'permission':
            api.readable = false;
          case 'readonly':
            api.locked = true;
          case 'file':
            api.sourceVersion++;
          case 'parent':
            api.missing = true;
          case 'collision':
            api.conflict = true;
          case 'page':
            api.malformed = true;
          case 'user':
            api.user = 'someone else';
          case 'receipt':
            api.lost = true;
        }
        await expectLater(
          r.send(FileDecision.keepBoth),
          throwsA(isA<Problem>()),
        );
        if (change == 'receipt') {
          api.lost = false;
          await expectLater(
            r.send(FileDecision.keepBoth),
            throwsA(isA<Problem>()),
          );
        }
        expect(api.writes, hasLength(change == 'receipt' ? 1 : 0));
        expect(api.hidden, isTrue);
      },
    );
  }
  for (final which in [
    'skip',
    'rename',
    'replace',
    'stale',
    'restore',
    'missing',
  ]) {
    test('Hidden destination on page two · $which', () async {
      final api = _Files()
        ..destination = 'north'
        ..conflict = true;
      final r = (await FilePlan.prepare([
        api.plan(
          transfer: false,
          restore: ['restore', 'missing'].contains(which),
        ),
      ])).single;
      expect(r.collision, isTrue);
      expect(r.canReplace, !['restore', 'missing'].contains(which));
      if (which == 'stale') api.version++;
      if (which == 'missing') api.missing = true;
      final decision = switch (which) {
        'skip' => FileDecision.skip,
        'replace' || 'stale' => FileDecision.replace,
        _ => FileDecision.keepBoth,
      };
      if (['stale', 'missing'].contains(which)) {
        await expectLater(r.send(decision), throwsA(isA<Problem>()));
        expect(api.writes, isEmpty);
      } else {
        await r.send(decision);
        if (which == 'skip') {
          expect(api.writes, isEmpty);
          return;
        }
        expect(
          api.writes.single.$1,
          which == 'restore' ? 'files/move' : 'files/copy',
        );
        expect(
          api.writes.single.$3['items'].single['conflictPolicy'],
          which == 'replace' ? 'REPLACE' : 'RENAME',
        );
      }
      expect(api.hidden, isTrue);
    });
  }

  testWidgets(
    'A lost batch receipt leaves remaining files alone and lists individual outcomes',
    (t) async {
      final api = _Files()
        ..batch = true
        ..destination = 'north';
      await t.binding.setSurfaceSize(const Size(980, 1080));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(home: Home(api, () {})));
      await t.pumpAndSettle();
      final dynamic home = t.state(find.byType(Home));
      home.goSpace('nlp', 'Language lab', 5);
      await t.pumpAndSettle();
      Future<void> tap(String label) => t.tapControl(find.text(label).last);
      await tap('Research data');
      await t.tapControl(
        find.descendant(
          of: find.widgetWithText(Card, 'Training'),
          matching: find.byTooltip('Actions'),
        ),
      );
      await tap('Select');
      await tap('Validation');
      await tap('Weights');
      await t.tapControl(
        find
            .descendant(
              of: find.widgetWithText(Wrap, 'Clear selection').last,
              matching: find.byTooltip('Actions'),
            )
            .first,
      );
      await tap('Copy to folder');
      await tap('Choose folder');
      await tap('Browse folders in · Language lab');
      await tap('Medical imaging');
      await tap('Archive drive');
      await tap('Use entire drive');
      expect(api.writes, isEmpty);
      await t.tapControl(find.widgetWithText(FilledButton, 'Copy to folder'));
      expect(api.writes.map((w) => w.$2), ['vision', 'vision']);
      expect(
        find.textContaining(
          'Request accepted · /2/Training',
          findRichText: true,
        ),
        findsWidgets,
      );
      expect(
        find.textContaining('Check before retrying', findRichText: true),
        findsWidgets,
      );
      expect(find.text('Not attempted', findRichText: true), findsWidgets);
      await t.pumpWidget(const SizedBox());
    },
  );
  registerFolderTransfer();
}

void registerFolderTransfer({bool native = false}) {
  testWidgets(
    'Folder transfer shows both workspaces and never moves the source',
    (t) async {
      final api = _Files();
      if (!native) {
        await t.binding.setSurfaceSize(const Size(420, 930));
        addTearDown(() => t.binding.setSurfaceSize(null));
      }
      await t.pumpWidget(MaterialApp(home: Home(api, () {})));
      await t.pumpAndSettle();
      final dynamic home = t.state(find.byType(Home));
      home.goSpace('nlp', 'Language lab', 5);
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        if (native) return t.tapControl(f.last);
        expect(f, findsWidgets);
        await t.ensureVisible(f.last);
        await t.pumpAndSettle();
        await t.tap(f.last);
        await t.pumpAndSettle();
      }

      await tap(find.text('Research data'));
      await tap(find.byTooltip('Actions'));
      await tap(find.text('Transfer to provider'));
      expect(find.textContaining('Run and charge'), findsNothing);
      await tap(find.text('Browse folders in · Language lab'));
      await tap(find.text('Medical imaging'));
      await tap(find.text('Archive drive'));
      await tap(find.text('Use entire drive'));
      expect(find.textContaining('/1/Training · north'), findsOneWidget);
      expect(find.textContaining('/2/Training · south'), findsOneWidget);
      expect(api.writes, isEmpty);
      await tap(find.widgetWithText(FilledButton, 'Transfer to provider'));
      expect(api.writes.single.$1, 'files/transfer');
      expect(api.writes.single.$2, 'nlp');
      expect(api.writes.single.$3, {
        'items': [
          {'sourcePath': '/1/Training', 'destinationPath': '/2/Training'},
        ],
      });
      expect(find.text('Folder transfer requests'), findsOneWidget);
      expect(find.text('Background tasks'), findsOneWidget);
      await tap(find.text('Background tasks'));
      await t.waitForControl(find.text('Finished'));
      api.event(10);
      await t.waitForControl(find.text('Copying folder'));
      api.event(100, state: 'SUCCESS');
      api.event(20);
      await t.pumpAndSettle();
      expect(find.text('Copying folder'), findsNothing);
      await tap(find.text('Finished'));
      await t.waitForControl(find.textContaining('SUCCESS'));
      expect(find.text('Copying folder'), findsOneWidget);
      expect(api.writes, hasLength(1));
      await t.pumpWidget(const SizedBox());
    },
    variant: native
        ? const DefaultTestVariant()
        : TargetPlatformVariant.all(excluding: {TargetPlatform.fuchsia}),
  );
}

void registerArchiveReview() {
  test('Archive review checks a second page before launch, the payer and a writable parent', () async {
    final api = _Files();
    final target = ArchiveTarget.fromSpec({
      'application': {'name': 'archiver'},
      'openedFile': '/2/Training',
      'parameters': {'format': 'ZIP'},
    })!;
    expect(target.destination, '/2/Training.zip');
    Future<void> check() => target.checkDestination(api, 'vision', () => true);
    await check();
    api.conflict = true;
    await expectLater(check(), throwsA(isA<Problem>()));
    api.conflict = false;
    api.locked = true;
    await expectLater(check(), throwsA(isA<Problem>()));
    expect(api.writes, isEmpty);
  });
}
