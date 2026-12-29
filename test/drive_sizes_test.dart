import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';

class _Sizes extends Preview {
  final reads = <String>[];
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
    if (dir != '/1') expect(query['filterHiddenFiles'], 'false');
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
              file('/1/archive/.hidden', 512),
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
      expect(y('archive'), lessThan(y('big')));
      expect(find.text('Size unavailable'), findsOneWidget);
      await sort(t, 'smallest');
      expect(y('empty'), lessThan(y('small')));
      expect(y('small'), lessThan(y('big')));
      expect(y('archive'), lessThan(y('denied')));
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
