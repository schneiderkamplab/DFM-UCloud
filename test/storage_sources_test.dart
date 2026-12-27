import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';

class DriveFixture extends Preview {
  final reads = <(String, String?)>[];
  bool denied = false;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    expect(body, isNull);
    reads.add((path, project));
    final drive = {
      'id': '88',
      'specification': {
        'title': 'Data',
        'product': {'provider': 'east'},
      },
      'permissions': {
        'myself': ['READ', 'EDIT'],
      },
    };
    if (path == 'files/metadata/browse') {
      expect(query['filterTemplate'], 'Favorite');
      return {
        'items': [
          {'path': '/88/raw'},
          {'path': '/99/denied'},
        ],
      };
    }
    if (path == 'files/retrieve') {
      expect(query['id'], '/88/raw');
      return {
        'id': '/88/raw',
        'status': {'type': 'DIRECTORY'},
      };
    }
    if (path == 'files/collections/browse') {
      return {
        'items': [drive],
      };
    }
    if (path == 'files/collections/retrieve' && !denied) return drive;
    throw Problem('Access denied.');
  }
}

void main() {
  test('Browsing another workspace rechecks the submitting scope and keeps MCP isolated', () async {
    final api = DriveFixture();
    final store = StorageSources(api, 'a', 'Compute', false);
    store.names['b'] = 'Storage';
    store.choose('b', '/88/raw');
    expect(store.lastPath, '/88/raw');
    store.choose('b', '/88/raw/file.txt', file: true);
    expect(store.lastPath, '/88/raw');
    expect(store.label('/88/raw'), 'Storage');
    final files = <Json>[
      {'path': '/88/raw', 'readOnly': false},
    ];
    await store.validate(files, 'east');
    expect(api.reads, [
      ('files/collections/browse', 'b'),
      ('files/collections/retrieve', 'a'),
    ]);
    await expectLater(store.validate(files, 'west'), throwsA(isA<Problem>()));
    files.first['readOnly'] = true;
    await expectLater(store.validate(files, 'east'), throwsA(isA<Problem>()));
    api.denied = true;
    await expectLater(store.validate(files, 'east'), throwsA(isA<Problem>()));
    final agent = StorageSources(api, 'a', 'Compute', true);
    final n = api.reads.length;
    await expectLater(agent.read('b'), throwsA(isA<Problem>()));
    expect(api.reads, hasLength(n));
  });

  test('Favorites and member shortcuts are restricted to the browsed workspace and provider', () async {
    final api = DriveFixture();
    final store = StorageSources(api, 'a', 'Compute', false);
    await store.read('b');
    expect(
      await store.shortcuts(
        'b',
        favorites: true,
        files: false,
        providerName: 'east',
      ),
      {'/88/raw': true},
    );
    expect(
      await store.shortcuts(
        'b',
        favorites: false,
        files: false,
        providerName: 'east',
      ),
      {'/88': true},
    );
    expect(
      await store.shortcuts(
        'b',
        favorites: false,
        files: false,
        providerName: 'west',
      ),
      isEmpty,
    );
    expect(api.reads.every((r) => r.$2 == 'b'), true);
  });
}
