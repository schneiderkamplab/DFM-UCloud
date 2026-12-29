import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';

class _Trash extends Preview {
  bool authorized = true, real = true, locked = false;
  int stamp = 9;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    expect(path, 'files/retrieve');
    expect(project, 'scope');
    expect(body, isNull);
    final root = query['id'] == '/1/Trash';
    return {
      'id': query['id'],
      'permissions': {
        'myself': [authorized ? 'EDIT' : 'READ'],
      },
      'status': {
        if (locked)
          'resolvedSupport': {
            'support': {
              'files': {'isReadOnly': true},
            },
          },
        'type': root ? 'DIRECTORY' : 'FILE',
        if (root && real) 'icon': 'DIRECTORY_TRASH',
        'modifiedAt': stamp,
      },
    };
  }
}

void main() {
  test(
    'Empty trash requires a confirmed drive root with writable support',
    () async {
      final api = _Trash();
      Future<void> check(String path) =>
          verifyTrashRoot(api, 'scope', path, () => true);
      await check('/1/Trash');
      for (final path in ['/1/Trash/folder', '/1/folder/Trash', '/1/Other']) {
        await expectLater(check(path), throwsA(isA<Problem>()));
      }
      api.locked = true;
      await expectLater(check('/1/Trash'), throwsA(isA<Problem>()));
    },
  );

  test('Only descendants in the drive trash are valid deletion candidates', () {
    for (final path in [
      '/1/Trash',
      '/1/Trash/../outside',
      '/1/folder/Trash/file',
      '/1/Trash/',
      '/1/Trash//file',
      '/1/Trashcan/file',
    ]) {
      expect(trashRoot(path), isNull, reason: path);
    }
    expect(trashRoot('/1/Trash/a/file'), '/1/Trash');
    expect(
      trashIdentity({
        'id': '/1/Trash/a',
        'status': {'type': 'FILE'},
      }),
      isNull,
    );
  });
  test(
    'Stale, read-only and unverified trash entries cannot be removed',
    () async {
      final api = _Trash();
      Future<void> check() => removeTrashItem(api, 'scope', (
        id: '/1/Trash/a',
        type: 'FILE',
        modified: 9,
      ), () => true);
      api.stamp = 10;
      await expectLater(
        check(),
        throwsA(
          isA<Problem>().having(
            (e) => e.text,
            'change',
            contains('File changed'),
          ),
        ),
      );
      api.stamp = 9;
      api.authorized = false;
      await expectLater(
        check(),
        throwsA(
          isA<Problem>().having(
            (e) => e.text,
            'rights',
            contains('permissions'),
          ),
        ),
      );
      api.authorized = true;
      api.real = false;
      await expectLater(
        check(),
        throwsA(
          isA<Problem>().having(
            (e) => e.text,
            'root',
            contains('not verified'),
          ),
        ),
      );
    },
  );
}
