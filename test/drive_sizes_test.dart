import 'dart:async';
import 'dart:io';

import 'package:ucloud_app/apple_transport.dart';

import 'package:desktop_drop/desktop_drop.dart';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';

class _Sizes extends Preview {
  final reads = <String>[];
  final hiddenFilters = <String?>[];
  Completer<Json>? blocked;
  Json folder(String id, [int? total]) => {
    'id': id,
    'status': {
      'type': 'DIRECTORY',
      'sizeInBytes': 4096,
      'sizeIncludingChildrenInBytes': ?total,
    },
  };
  Json file(String id, int bytes) => {
    'id': id,
    'status': {'type': 'FILE', 'sizeInBytes': bytes},
  };
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    expect(body, isNull);
    if (path != 'files/browse') {
      return super.request(path, project: project, query: query);
    }
    expect(project, 'nlp');
    expect(query['includeSizes'], 'true');
    final dir = query['path']!;
    reads.add(dir);
    if (dir != '/1') hiddenFilters.add(query['filterHiddenFiles']);
    switch (dir) {
      case '/1':
        return {
          'items': [
            folder('/1/empty', 0),
            folder('/1/big', 2048),
            folder('/1/archive'),
            file('/1/small', 500),
            folder('/1/denied'),
          ],
        };
      case '/1/archive':
        if (blocked != null) return blocked!.future;
        if (query['next'] == null) {
          return {
            'items': [
              folder('/1/archive/known', 1024),
              if (query['filterHiddenFiles'] != 'true')
                file('/1/archive/.a-hidden', 512),
            ],
            'next': 'more',
          };
        }
        return {
          'items': [folder('/1/archive/nested')],
        };
      case '/1/archive/nested':
        return {
          'items': [file('/1/archive/nested/a', 1536)],
        };
      case '/1/denied':
        throw Problem('Read denied');
      default:
        throw StateError('Unexpected listing');
    }
  }
}

class _Roots extends _Sizes {
  final writes = <(String, String?, Object?, Object?)>[];
  @override
  Future<Json> bulk(String path, String? project, Json item) async {
    writes.add((path, project, item['id'], item['conflictPolicy']));
    throw Problem('Fixture unavailable.');
  }

  final filters = <String?>[];
  final roots = <String>[];
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    expect(body, isNull);
    if (path == 'files/collections/browse' && project == 'nlp') {
      filters.add(query['filterMemberFiles']);
      return {
        'items': [
          for (final (id, name) in [
            ('3', 'Archive'),
            ('2', 'Zeta'),
            ('1', 'Beta'),
            ('4', 'Member Files: Alex'),
            ('5', 'My preferred drive'),
          ])
            {
              'id': id,
              'specification': {'title': name},
              'status': {'preferredDrive': id == '5'},
            },
        ],
      };
    }
    if (path == 'files/retrieve') {
      expect(project, 'nlp');
      expect(query['includeSizes'], 'true');
      final id = query['id']!;
      roots.add(id);
      if (id == '/1') throw Problem('Unavailable');
      return folder(id, id == '/2' ? 4096 : 0);
    }
    if (path == 'files/browse' && query['path'] == '/1') {
      reads.add('/1');
      return {
        'items': [file('/1/report', 2048)],
      };
    }
    return super.request(path, project: project, query: query);
  }
}

class _PersistentRoots extends _Roots {
  @override
  bool get demo => false;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'files/browse' && query['path'] == '/2') {
      return {
        'items': [folder('/2/A', 600), file('/2/Z', 30)],
      };
    }
    return super.request(
      path,
      project: path.startsWith('files/') ? 'nlp' : project,
      body: body,
      query: query,
    );
  }
}

class _ReadOnlyFile implements File {
  final List<int> data;
  _ReadOnlyFile(this.data);
  @override
  Future<int> length() async => data.length;
  @override
  Stream<List<int>> openRead([int? start, int? end]) =>
      Stream.fromIterable([data.take(1).toList(), data.skip(1).toList()]);
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

class _Recovery extends _Roots {
  int downloads = 0, stamp = 1;
  bool change = false;
  List<int> bytes = [97, 99];
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'files/retrieve' && query['id'] == '/1/archive/queue.txt') {
      expect(project, 'nlp');
      return {
        'id': '/1/archive/queue.txt',
        'status': {'type': 'FILE', 'sizeInBytes': 2, 'modifiedAt': stamp},
      };
    }
    if (path == 'files/browse') {
      if (query['path'] == '/1') {
        return {
          'items': [folder('/1/big', 2048), folder('/1/archive')],
        };
      }
      if (query['path'] == '/1/archive') {
        return {
          'items': [
            file('/1/archive/notes.txt', 16),
            file('/1/archive/other.txt', 3056),
          ],
        };
      }
    }
    return super.request(path, project: project, body: body, query: query);
  }

  @override
  Future<List<int>> fileBytes(
    String? project,
    String path, {
    int limit = 1048576,
  }) async {
    expect(project, 'nlp');
    expect(path, startsWith('/1/archive/'));
    return 'Synthetic report'.codeUnits;
  }

  @override
  Future<void> withTemporaryDownload(
    String? project,
    String path,
    RequestClient client, {
    required bool Function() active,
    required void Function(int, int) progress,
    required Future<void> Function(File) consume,
  }) async {
    expect(active(), isTrue);
    expect(project, 'nlp');
    expect(path, '/1/archive/queue.txt');
    downloads++;
    progress(2, 2);
    await consume(_ReadOnlyFile(bytes));
    if (change) stamp++;
  }
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  Future<_Sizes> open(WidgetTester t, [_Roots? roots]) async {
    await t.binding.setSurfaceSize(const Size(1100, 1050));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final api = roots ?? _Sizes();
    await t.pumpWidget(MaterialApp(home: Home(api, () {})));
    await t.pumpAndSettle();
    final dynamic home = t.state(find.byType(Home));
    home.goSpace('nlp', 'Lab', 5);
    await t.pumpAndSettle();
    if (roots != null) return api;
    await t.tap(find.text('Research data'));
    await t.pumpAndSettle();
    return api;
  }

  testWidgets(
    'Ctrl and Shift select a visible range and filtering removes hidden selections',
    (t) async {
      await open(t);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.tap(find.text('archive'));
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.tap(find.text('denied'));
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pumpAndSettle();
      expect(find.text('3 selected'), findsOneWidget);
      final dynamic panel = (t.state(find.byType(Home)) as dynamic).drivePanel;
      final oldPath = panel.path,
          oldOrder = panel.ordering,
          oldRevision = panel.rev;
      final modifier = Platform.isMacOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await t.sendKeyDownEvent(modifier);
      await t.sendKeyEvent(LogicalKeyboardKey.keyR);
      await t.sendKeyUpEvent(modifier);
      await t.pumpAndSettle();
      expect(panel.rev, oldRevision + 1);
      expect(panel.path, oldPath);
      expect(panel.ordering, oldOrder);
      expect(find.text('3 selected'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, 'Find files'), 'big');
      await t.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'another folder tab keeps the original location and can be closed',
    (t) async {
      await open(t);
      await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await t.tap(find.text('archive'));
      await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await t.pumpAndSettle();
      expect(find.text('nested'), findsOneWidget);
      expect(find.byType(InputChip), findsNWidgets(2));
      await t.tap(find.byType(InputChip).first);
      await t.pumpAndSettle();
      expect(find.text('big'), findsOneWidget);
      await t.tap(find.byTooltip('Close folder tab').last);
      await t.pumpAndSettle();
      expect(find.byType(InputChip), findsNothing);
      expect(find.text('big'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Find below includes nested pages and respects hidden files', (
    t,
  ) async {
    final api = await open(t);
    await t.tap(find.text('Find below'));
    await t.pumpAndSettle();
    await t.enterText(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          )
          .first,
      'a',
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(find.text('/1/archive/nested/a'), findsOneWidget);
    expect(find.text('/1/archive/.a-hidden'), findsNothing);
    expect(api.hiddenFilters, everyElement('true'));
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Drive map separates unknown sizes and shows named entries', (
    t,
  ) async {
    await open(t, _Roots());
    await t.tap(find.byTooltip('File tools'));
    await t.pumpAndSettle();
    await t.tap(find.text('Compare drive sizes'));
    await t.pumpAndSettle();
    expect(find.text('4 of 5'), findsOneWidget);
    expect(find.text('Calculate missing sizes (1)'), findsOneWidget);
    expect(find.text('Zeta · 4 KiB'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  Future<void> sort(WidgetTester t, String direction) async {
    await t.tap(find.byTooltip('Sort'));
    await t.pumpAndSettle();
    await t.tap(
      find.ancestor(
        of: find.text('Size · $direction first'),
        matching: find.byType(CheckedPopupMenuItem<String>),
      ),
    );
    await t.pumpAndSettle();
  }

  for (final platform in TargetPlatform.values.where(
    (v) => v != TargetPlatform.fuchsia,
  )) {
    testWidgets(
      'Sort order survives relaunch separately by list, user and workspace $platform',
      (t) async {
        SharedPreferences.setMockInitialValues({});
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          loginChannel,
          (_) async => null,
        );
        await t.binding.setSurfaceSize(const Size(1100, 1050));
        addTearDown(() => t.binding.setSurfaceSize(null));
        Future<void> reopen(String? scope, {String user = 'alex'}) async {
          await t.pumpWidget(const SizedBox());
          await t.pumpAndSettle();
          final api = _PersistentRoots()..user = user;
          await t.pumpWidget(MaterialApp(home: Home(api, () {})));
          await t.pumpAndSettle();
          final dynamic home = t.state(find.byType(Home));
          home.goSpace(scope, 'Fixture', 5);
          await t.pumpAndSettle();
        }

        double y(String name) => t.getTopLeft(find.text(name)).dy;
        Future<void> enterDrive() async {
          await t.tap(find.text('Zeta'));
          await t.pumpAndSettle();
        }

        await reopen('nlp');
        await sort(t, 'largest');
        expect(y('Zeta'), lessThan(y('Archive')));
        await enterDrive();
        expect(y('A'), lessThan(y('Z')));
        await sort(t, 'smallest');
        expect(y('Z'), lessThan(y('A')));
        final prefs = await SharedPreferences.getInstance();
        final saved = {
          for (final key in prefs.getKeys().where(
            (k) => k.startsWith('fileOrder.'),
          ))
            key: prefs.getString(key)!,
        };
        expect(saved.values, unorderedEquals(['Size', 'Size ascending']));
        SharedPreferences.setMockInitialValues(saved);
        final dynamic current = t.state(find.byType(Home));
        current.goSpace('vision', 'Fixture', 5);
        await t.pumpAndSettle();
        expect(y('Archive'), lessThan(y('Zeta')));
        for (final space in <String?>[null, 'vision']) {
          await reopen(space);
          expect(y('Archive'), lessThan(y('Zeta')));
          await enterDrive();
          expect(y('A'), lessThan(y('Z')));
        }
        await reopen('nlp', user: 'other');
        expect(y('Archive'), lessThan(y('Zeta')));
        await reopen('nlp');
        expect(y('Zeta'), lessThan(y('Archive')));
        await enterDrive();
        expect(y('Z'), lessThan(y('A')));
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(platform),
    );
  }
  Future<void> interrupt(
    WidgetTester t,
    _Roots api, {
    String folder = '/1',
  }) async {
    final drop = t.widget<DropTarget>(find.byType(DropTarget).last);
    drop.onDragDone!(
      DropDoneDetails(
        files: [
          DropItemFile.fromData(
            Uint8List.fromList([97, 98]),
            path: 'queue.txt',
            length: 2,
          ),
        ],
        localPosition: Offset.zero,
        globalPosition: Offset.zero,
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Upload?'), findsOneWidget);
    expect(
      find.textContaining('2 B to upload · Available storage unknown'),
      findsOneWidget,
    );
    expect(api.writes.length, 0);
    await t.tap(find.widgetWithText(FilledButton, 'Upload').last);
    await t.pumpAndSettle();
    expect(api.writes.single, (
      'files/upload',
      'nlp',
      '$folder/queue.txt',
      'REJECT',
    ));
  }

  testWidgets(
    'Largest folder to file preview and recovery after lost receipt',
    (t) async {
      final api = _Recovery();
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await open(t, api);
      await tap(find.text('Beta'));
      await sort(t, 'largest');
      await tap(find.text('Calculate missing sizes (1)'));
      expect(find.text('3 KiB total'), findsOneWidget);
      expect(
        t.getTopLeft(find.text('archive')).dy,
        lessThan(t.getTopLeft(find.text('big')).dy),
      );
      await tap(find.text('archive'));
      await tap(find.byTooltip('Actions').last);
      await tap(find.text('Preview text'));
      expect(find.text('Synthetic report'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await interrupt(t, api, folder: '/1/archive');
      await t.pumpWidget(const SizedBox());
      await open(t, api);
      await tap(find.text('Beta'));
      Future<void> verify({bool cancel = false}) async {
        await tap(find.byTooltip('Transfers'));
        await tap(find.text('Verify destination'));
        await tap(find.text(cancel ? 'Cancel' : 'Confirm'));
      }

      await verify(cancel: true);
      expect(api.downloads, 0);
      await verify();
      expect(api.downloads, 1);
      api.bytes = [97, 98];
      api.change = true;
      await verify();
      expect(api.downloads, 2);
      api.change = false;
      await verify();
      expect(api.downloads, 3);
      await t.pumpWidget(const SizedBox());
      await open(t, api);
      await tap(find.text('Beta'));
      await tap(find.byTooltip('Transfers'));
      expect(find.textContaining('No pending uploads'), findsOneWidget);
      expect(api.writes, hasLength(1));
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'A dropped file waits for approval and stays in the queue after an interruption',
    (t) async {
      final api = _Roots();
      await open(t, api);
      await t.tap(find.text('Beta'));
      await t.pumpAndSettle();
      await interrupt(t, api);
      await t.tap(find.byTooltip('Transfers'));
      await t.pumpAndSettle();
      expect(find.text('queue.txt'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      // A new widget tree can see only the saved manifest, never the chunk capability.
      await open(t, api);
      await t.tap(find.text('Beta'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Transfers'));
      await t.pumpAndSettle();
      expect(find.text('queue.txt'), findsOneWidget);
      expect(find.text('Reselect files'), findsOneWidget);
      expect(
        find.textContaining('Check queue.txt in the destination'),
        findsOneWidget,
      );
      expect(find.text('Skip first entry'), findsOneWidget);
      expect(find.text('Resume'), findsNothing);
      expect(api.writes, hasLength(1));
      await t.tap(find.text('Forget list'));
      await t.pumpAndSettle();
      await t.tap(find.text('Confirm'));
      await t.pumpAndSettle();
      expect(api.writes.single, (
        'files/upload',
        'nlp',
        '/1/queue.txt',
        'REJECT',
      ));
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Drive size sort keeps unknown last and scans only on request', (
    t,
  ) async {
    final api = _Roots();
    await open(t, api);
    double y(String name) => t.getTopLeft(find.text(name)).dy;
    expect(y('Archive'), lessThan(y('Zeta')));
    expect(find.text('4 KiB total'), findsOneWidget);
    await sort(t, 'largest');
    expect(y('Zeta'), lessThan(y('Archive')));
    expect(y('Archive'), lessThan(y('Beta')));
    await sort(t, 'smallest');
    expect(y('Archive'), lessThan(y('Zeta')));
    expect(y('Zeta'), lessThan(y('Beta')));
    expect(api.reads, isEmpty);
    expect(api.roots.length, 5);
    await t.tap(find.text('Calculate missing sizes (1)'));
    await t.pumpAndSettle();
    expect(api.reads, ['/1']);
    expect(find.text('2 KiB total'), findsOneWidget);
    expect(y('Beta'), lessThan(y('Zeta')));
  });

  testWidgets(
    'Member file filter hides both kinds of member drives before metadata reads',
    (t) async {
      final api = _Roots();
      await open(t, api);
      expect(find.text('Member Files: Alex'), findsOneWidget);
      expect(find.text('My preferred drive'), findsOneWidget);
      api.roots.clear();
      await t.tap(find.text('Show member files'));
      await t.pumpAndSettle();
      expect(api.filters.last, 'SHOW_ONLY_MINE');
      expect(api.roots, unorderedEquals(['/1', '/2', '/3']));
      expect(find.text('Member Files: Alex'), findsNothing);
      expect(find.text('My preferred drive'), findsNothing);
      await t.tap(find.text('Beta'));
      await t.pumpAndSettle();
      await t.tap(find.text('All drives'));
      await t.pumpAndSettle();
      expect(find.text('Recent folders'), findsOneWidget);
      expect(find.text('Member Files: Alex'), findsNothing);
      await t.tap(find.text('Show member files'));
      await t.pumpAndSettle();
      expect(api.filters.last, 'DONT_FILTER_COLLECTIONS');
      expect(find.text('Member Files: Alex'), findsOneWidget);
    },
  );

  testWidgets(
    'Size sorts files with recursive folder totals, unavailable last',
    (t) async {
      final api = await open(t);
      double y(String name) => t.getTopLeft(find.text(name)).dy;
      expect(find.text('2 KiB total'), findsOneWidget);
      expect(find.text('0 B total'), findsOneWidget);
      expect(find.text('Size unavailable'), findsNWidgets(2));
      await sort(t, 'largest');
      expect(y('big'), lessThan(y('small')));
      expect(y('empty'), lessThan(y('archive')));
      expect(api.reads, ['/1']);
      await t.tap(find.text('Calculate missing sizes (2)'));
      await t.pumpAndSettle();
      expect(api.reads, [
        '/1',
        '/1/archive',
        '/1/archive',
        '/1/archive/nested',
        '/1/denied',
      ]);
      expect(find.text('3 KiB total'), findsOneWidget);
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      expect(y('archive'), lessThan(y('big')));
      expect(find.text('Size unavailable'), findsOneWidget);
      await sort(t, 'smallest');
      expect(y('empty'), lessThan(y('small')));
      expect(y('small'), lessThan(y('big')));
      expect(y('archive'), lessThan(y('denied')));
      expect(api.hiddenFilters, everyElement('false'));
      expect(api.reads.length, 5);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Cancelling a recursive scan ignores a late page and stops further reads',
    (t) async {
      final api = await open(t);
      api.blocked = Completer<Json>();
      await sort(t, 'largest');
      await t.tap(find.text('Calculate missing sizes (2)'));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      api.blocked!.complete({
        'items': [api.file('/1/archive/x', 999)],
      });
      await t.pumpAndSettle();
      expect(find.text('999 B total'), findsNothing);
      expect(find.text('Size unavailable'), findsNWidgets(2));
      expect(api.reads, ['/1', '/1/archive']);
      await t.pumpWidget(const SizedBox());
    },
  );
}
