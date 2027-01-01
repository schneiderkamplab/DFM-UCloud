import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart' show Json, Preview, Problem;
import 'package:ucloud_app/job_index.dart';
import 'package:ucloud_app/scan_automation.dart';
import 'package:ucloud_app/scan_journal.dart';
import 'package:ucloud_app/temporary_scan.dart';

class _Store extends ScanJournal {
  _Store() : super('fixture', 'alex');
  Json? data;
  @override
  Future<Json?> load() async => data;
  @override
  Future<void> save(Json? snapshot) async {
    data = snapshot;
  }
}

class _Api extends Preview {
  @override
  bool get demo => false;
  bool writable = true,
      wrongOwner = false,
      lost = false,
      queue = false,
      ended = false,
      readOnly = false;
  int starts = 0, stops = 0, price = 1;
  Json? submission;
  Json get job => {
    'id': '57',
    'owner': {'project': 'lab', 'createdBy': wrongOwner ? 'other' : user},
    'status': {
      'state': ended
          ? 'SUCCESS'
          : queue
          ? 'IN_QUEUE'
          : 'RUNNING',
    },
    'specification':
        submission ??
        {
          'name': 'work',
          'resources': [
            {'type': 'file', 'path': '/d', 'readOnly': readOnly},
          ],
        },
  };
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    expect(project, 'lab');
    final permissions = {
      'myself': [if (writable) 'EDIT'],
    };
    switch (path) {
      case 'files/collections/retrieve':
        return {
          'id': 'd',
          'owner': {'project': project},
          'permissions': permissions,
          'specification': {
            'title': 'Data',
            'product': {'provider': 'cpu'},
          },
        };
      case 'files/retrieve':
        return {
          'id': '/d',
          'permissions': permissions,
          'status': {'type': 'DIRECTORY'},
        };
      case 'products/v2/browse':
        return {
          'items': [
            for (final name in ['foreign', 'gpu', 'small', 'big'])
              {
                'name': name,
                'category': {
                  'name': 'standard',
                  'provider': name == 'foreign' ? 'other' : 'cpu',
                },
                'cpu': name == 'big' ? 8 : 2,
                if (name == 'gpu') 'gpu': 1,
                'price': price,
              },
          ],
        };
      case 'hpc/apps/byNameAndVersion':
        return {
          'metadata': {'name': 'terminal-ubuntu', 'version': '1'},
          'invocation': {'parameters': []},
        };
      case 'jobs/requestDynamicParameters':
        return {'parametersByProvider': <String, dynamic>{}};
      case 'jobs/browse':
        return {
          'items': [job],
        };
      case 'jobs':
        starts++;
        submission = body!['items'].single;
        if (lost) throw const FormatException();
        return {
          'responses': [
            {'id': '57'},
          ],
        };
      case 'jobs/retrieve':
        expect(query['id'], '57');
        return job;
      case 'jobs/terminate':
        expect(body, {
          'items': [
            {'id': '57'},
          ],
        });
        stops++;
        ended = true;
        return {
          'responses': [null],
        };
      default:
        fail('Unexpected request $path');
    }
  }
}

void main() {
  for (final outcome in [
    'success',
    'failure',
    'cancel',
    'mount failure',
    'lost reply',
    'identity mismatch',
  ]) {
    test('Temporary job · $outcome', () async {
      final api = _Api();
      final plan = await ScanLaunch.prepare(api, 'lab', '/d');
      api.queue = outcome == 'cancel';
      api.lost = outcome == 'lost reply';
      api.wrongOwner = outcome == 'identity mismatch';
      var cancel = false, scans = 0;
      ScanReceipt? pending;
      final text = await runTemporaryScan(
        api,
        plan,
        current: () => true,
        cancelled: () => cancel,
        persist: (r) async {
          pending = r;
          if (r != null && outcome == 'mount failure') {
            api.submission!['resources'] = [];
          }
        },
        report: (s) {
          if (api.queue) cancel = true;
        },
        delay: Duration.zero,
        scan: (mount) async {
          expect(mount.job, '57');
          scans++;
          if (outcome == 'failure') {
            throw const FormatException();
          }
          return true;
        },
      );
      expect(api.starts, 1);
      expect(api.submission!['product']['id'], 'small');
      expect(api.submission!['timeAllocation']['hours'], 1);
      expect(
        api.submission!['resources'].length,
        outcome == 'mount failure' ? 0 : 1,
      );
      expect(api.submission!['sshEnabled'], false);
      expect(scans, ['success', 'failure'].contains(outcome) ? 1 : 0);
      expect(api.stops, api.lost || api.wrongOwner ? 0 : 1);
      expect(pending != null, api.wrongOwner);
      expect(
        text,
        contains(
          api.lost
              ? 'not confirmed'
              : api.wrongOwner
              ? 'unconfirmed'
              : 'ended',
        ),
      );
    });
  }
  test('Changed price or revoked access cannot start a scan', () async {
    final api = _Api();
    final plan = await ScanLaunch.prepare(api, 'lab', '/d');
    api.price++;
    await expectLater(plan.verify(api), throwsA(isA<Problem>()));
    api.writable = false;
    await expectLater(
      ScanLaunch.prepare(api, 'lab', '/d'),
      throwsA(isA<Problem>()),
    );
    expect(api.starts, 0);
  });
  test('Schedules persist, coalesce missed intervals and require the same writable job', () async {
    final api = _Api(), store = _Store();
    var scans = 0;
    ScanAutomation controller() => ScanAutomation(
      api,
      (id) => id == 'lab',
      () => false,
      (s, current) async {
        expect(current(), isTrue);
        scans++;
        return true;
      },
      storage: store,
    );
    final first = controller();
    final mount = (await fallbackMounts(api, 'lab', '/d', () => true)).single;
    await first.configure('lab', '/d', mount, 15);
    first.dispose();
    final next = controller();
    addTearDown(next.dispose);
    await next.start();
    final due = next.schedule('lab', '/d')!.next;
    await next.tick(due.subtract(const Duration(seconds: 1)));
    expect(scans, 0);
    await next.tick(due);
    await next.tick(due);
    expect(scans, 1);
    api.readOnly = true;
    await next.tick(due.add(const Duration(hours: 2)));
    expect(scans, 1);
    api.readOnly = false;
    await next.tick(due.add(const Duration(hours: 3)));
    expect(scans, 2);
    await next.configure('lab', '/d', null, 0);
    await next.tick(due.add(const Duration(hours: 4)));
    expect(scans, 2);
    expect(api.starts + api.stops, 0);
  });
  test(
    'Recovery cleans up only a previously confirmed temporary job',
    () async {
      final api = _Api(), store = _Store();
      final plan = await ScanLaunch.prepare(api, 'lab', '/d');
      const name = '${temporaryScanPrefix}abc';
      api.submission = plan.request(name);
      expect(await runningIndexJobs(api, 'lab'), isEmpty);
      store.data = {
        'pending': ScanReceipt('lab', api.user, name, '57').encode(),
      };
      final controller = ScanAutomation(
        api,
        (_) => true,
        () => false,
        (_, _) async => fail('no scan'),
        storage: store,
      );
      addTearDown(controller.dispose);
      api.wrongOwner = true;
      await controller.start();
      expect(api.stops, 0);
      controller.dismiss();
      expect(controller.message, contains('Shutdown unconfirmed'));
      expect(store.data!['pending'], isNotNull);
      api.wrongOwner = false;
      await controller.tick(DateTime.now());
      expect(controller.unconfirmed, isFalse);
      expect(api.stops, 1);
      expect(store.data!['pending'], isNull);
    },
  );
}
