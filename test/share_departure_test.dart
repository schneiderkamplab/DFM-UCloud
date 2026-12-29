import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';

Json row([String target = '/2']) => {
  'id': '3',
  'owner': {'createdBy': 'owner'},
  'specification': {'sharedWith': 'recipient', 'sourceFilePath': '/1/data'},
  'status': {'state': 'APPROVED', 'shareAvailableAt': target},
};

class _Shares extends Preview {
  Json fresh = row();
  int removed = 0;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    expect(
      (path, project, query['id'], body),
      ('shares/retrieve', 'test', '3', null),
    );
    return fresh;
  }

  @override
  Future<void> removeResource(String type, String? project, String id) async {
    expect((type, project, id), ('shares', 'test', '3'));
    removed++;
  }
}

void main() {
  test('Only the recipient can leave a reviewed unchanged share', () async {
    final api = _Shares()..user = 'recipient';
    expect(incomingShare(row(), 'owner'), isNull);
    expect(incomingShare(row(), 'other'), isNull);
    expect(
      incomingShare(row()..['status']['state'] = 'PENDING', api.user),
      isNull,
    );
    api.fresh = row('/4');
    await expectLater(
      leaveShare(api, 'test', row(), () => true),
      throwsStateError,
    );
    api.fresh = row();
    var calls = 0;
    await expectLater(
      leaveShare(api, 'test', row(), () => ++calls == 1),
      throwsStateError,
    );
    expect(api.removed, 0);
    await leaveShare(api, 'test', row(), () => true);
    expect(api.removed, 1);
  });
}
