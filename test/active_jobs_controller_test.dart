import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/active_jobs_controller.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/workspace_snapshot.dart';

SpaceSnapshot _space(String scope, List<Json> jobs) =>
    SpaceSnapshot(scope, scope, jobs, const [], const [], const [], const []);
void main() {
  test('detail, submission, and cached rows follow workspace access', () {
    final c = ActiveJobsController();
    final a = Preview.job('1', 'Alpha', 'App', 'RUNNING');
    final b = Preview.job('1', 'Beta', 'App', 'RUNNING');
    final spaces = [
      _space('a', [a]),
      _space('b', [b]),
    ];
    final rows = c.active(spaces, query: '', revision: 1);
    c.submittedJob('b', '1');
    expect(c.matches(rows).first.$2, same(b));
    expect(c.detail('a', [a], []), isNull);
    expect(c.detail('b', [], [b]), same(b));
    expect(c.active(spaces, query: '', revision: 1), same(rows));
    c.retainScopes({'a': 'Alpha'});
    expect(c.rows, isEmpty);
    expect(c.submitted, isNull);
    expect(c.selected, isNull);
    c.select('a', '1');
    c.enterWorkspace('a', 'b');
    expect(c.selected, isNull);
  });
  test('date cutoff is inclusive and expiry sorting puts unknowns last', () {
    final now = DateTime.utc(2026, 1, 2);
    final c = ActiveJobsController(now: () => now);
    Json row(String id, int age, int? expiry) {
      final j = Preview.job(id, 'Example', 'App', 'RUNNING');
      j['createdAt'] = now
          .subtract(Duration(hours: age))
          .millisecondsSinceEpoch;
      if (expiry == null) {
        j['status'].remove('expiresAt');
      } else {
        j['status']['expiresAt'] = expiry;
      }
      return j;
    }

    final spaces = [
      _space('a', [row('1', 24, null), row('2', 25, 1), row('3', 1, 5)]),
    ];
    c.selection = (owner: null, days: 1, order: 'Expires first');
    final rows = c.active(spaces, query: '', revision: 2);
    expect(rows.map((r) => r.$2['id']), ['3', '1']);
    c.status = 'Queued';
    expect(c.matches(rows), isEmpty);
    c.selection = defaultJobSelection;
    expect(c.active(spaces, query: '#2', revision: 2).single.$2['id'], '2');
  });
}
