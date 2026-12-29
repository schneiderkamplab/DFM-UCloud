import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/initialization.dart';

class _Transition extends Preview {
  String permission = 'EDIT';
  int reads = 0;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    expect(
      (path, project, query['id'], body),
      ('jobs/retrieve', 'p', '1', null),
    );
    return {
      'id': '1',
      'owner': {'project': project},
      'permissions': {
        'myself': [permission],
      },
      'status': {
        'state': ++reads == 1 ? 'RUNNING' : 'SUSPENDED',
        'resolvedSupport': {
          'support': {
            'virtualMachine': {'suspension': true},
          },
        },
      },
    };
  }
}

void main() {
  test('JobViz split progress, malformed frames, reset and serial output', () {
    final s = Initialization();
    void feed(String text) => s.receive({
      'log': [
        {'channel': 'ui', 'stdout': text},
      ],
    });
    feed(
      'invalid\n{"action":0}\n{"id":"ucloud-init-stage","type":0}\n{"text":"Installing"}\n{"action":1}\n{"id":"ucloud-init-progress","type":1}\n{"prog',
    );
    expect(s.stage, 'Installing');
    expect(s.progress, isNull);
    feed('ress":0.45}\n');
    expect(s.progress, 0.45);
    s.receive({
      'log': [
        {'channel': 'serial', 'stdout': 'starting'},
      ],
    });
    expect(s.log, 'starting');
    feed('{"action":2}\n{"id":"ucloud-init-stage"}\n');
    expect(s.stage, isNull);
    s.receive({
      'initialJob': {
        'status': {'state': 'IN_QUEUE'},
      },
    });
    expect((s.log, s.progress, s.state), ('', null, 'IN_QUEUE'));
  });
  test(
    'VM restart waits for suspension and refuses a stale scope or lost access',
    () async {
      final api = _Transition();
      Future<void> check({bool active = true, int attempts = 3}) =>
          waitForSuspension(
            api,
            'p',
            '1',
            () => active,
            attempts: attempts,
            interval: Duration.zero,
          );
      await expectLater(check(active: false), throwsA(isA<Problem>()));
      expect(api.reads, 0);
      await check();
      expect(api.reads, 2);
      api.reads = 0;
      await expectLater(check(attempts: 1), throwsA(isA<Problem>()));
      api.permission = 'READ';
      await expectLater(check(), throwsA(isA<Problem>()));
    },
  );
}
