import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ucloud_app/allocation.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';

import 'fixture_controls.dart';
import 'research_fixture.dart';

class _ProjectGroups extends ResearchFixture {
  bool demoted = false;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Map<String, String> query = const {},
    Json? body,
  }) async {
    if (body != null &&
        const {
          'projects/v2/renameGroup',
          'projects/v2/groupMembers',
          'projects/v2/deleteGroup',
        }.contains(path)) {
      writes.add((path, project, body));
      return {};
    }
    final result = await super.request(
      path,
      project: project,
      query: query,
      body: body,
    );
    if (path == 'projects/v2/retrieve' && demoted) {
      result['status']['myRole'] = 'USER';
    }
    return result;
  }
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });
  test('Paged research account preserves provider, dates, scale and personal scope', () async {
    final api = ResearchFixture();
    final projects = await api.workspaceProjects();
    expect(projects, hasLength(17));
    expect(projects.map((p) => p['id']).toSet(), hasLength(17));
    expect(
      projects.where((p) => p['specification']['title'] == 'Imaging'),
      hasLength(2),
    );
    final wallets = await api.list(
      'accounting/v2/browseWallets',
      project: 'nlp',
    );
    expect(wallets.map(Allocation.from).map((w) => w.description), [
      '142.5 / 150 GPU-hours',
      '100 / 100 GPU-hours',
      '4 / 800 GB',
    ]);
    final periods = fundingPeriods(wallets, api.today);
    expect(
      periods.map((v) => v['state']),
      unorderedEquals([
        'Expired',
        'Upcoming',
        'Period unavailable',
        'Current period',
        'Current period',
        'Current period',
      ]),
    );
    expect(
      fundingPeriods(
        wallets,
        api.today,
        grant: 'nlp-2',
      ).map((v) => v['resource']),
      unorderedEquals(['north · GPU', 'south · GPU']),
    );
    expect(fundingPeriods(wallets, api.today, grant: 'vision-2'), isEmpty);
    Future<Allocation> balance(String? id) async => Allocation.from(
      (await api.list('accounting/v2/browseWallets', project: id)).single,
    );
    expect((await balance('ai')).description, '8.75 / 12.5 Credits');
    expect((await balance('storage')).unknown, isTrue);
    expect((await balance('archive')).nextExpiry, isNull);
    expect((await balance(null)).description, '5 / 10 CPU-hours');
    expect(api.writes, isEmpty);
  });
  testWidgets(
    'Follow a historic grant through revision changes to credited periods and switch roles',
    (t) async {
      final api = ResearchFixture();
      await t.binding.setSurfaceSize(const Size(1240, 950));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(home: Home(api, () {})));
      await t.pumpAndSettle();
      final dynamic home = t.state(find.byType(Home));
      Future<void> tap(String label) => t.tapControl(find.text(label).last);
      await t.tapControl(find.widgetWithText(ListTile, 'Resources').first);
      for (final id in ['nlp', 'vision', 'shared', 'empty']) {
        await t.tapControl(
          find.byTooltip('Switch workspace').hitTestable().first,
        );
        await t.fillControl(
          find.widgetWithText(TextField, 'Find a workspace'),
          id,
        );
        await t.tapControl(find.widgetWithText(ListTile, id));
        expect(home.project, id);
        expect(home.errors, isEmpty);
        if (id == 'empty') {
          await tap('Allocations');
          expect(
            find.text('No allocations in this workspace.'),
            findsOneWidget,
          );
          expect(find.textContaining('GPU-hours'), findsNothing);
          break;
        }
        await tap('Grant applications');
        expect(api.pages, contains(('grants/v2/browse', id, 4)));
        await tap('Application #$id-2');
        expect(find.text('Extended analysis for $id-2'), findsOneWidget);
        expect(
          find.text('Renew this application'),
          id == 'vision' ? findsNothing : findsOneWidget,
        );
        await tap('Revision 2');
        expect(
          find.textContaining('Before · Pilot work for $id-2'),
          findsOneWidget,
        );
        if (id == 'nlp') {
          await tap('Check credited allocations');
          expect(find.text('Funding for #nlp-2'), findsOneWidget);
          expect(find.textContaining('north · GPU'), findsOneWidget);
          expect(find.textContaining('south · GPU'), findsOneWidget);
          expect(find.textContaining('nlp-3'), findsNothing);
          await t.pageBack();
          await t.pumpAndSettle();
        }
        await tap('Close');
      }
      expect(api.writes, isEmpty);
    },
  );

  for (final action in ['Rename', 'Add member', 'Delete group']) {
    testWidgets('Project groups review $action and recheck current role', (
      t,
    ) async {
      final api = _ProjectGroups();
      await t.binding.setSurfaceSize(const Size(1240, 900));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(home: Home(api, () {})));
      await t.pumpAndSettle();
      final dynamic home = t.state(find.byType(Home));
      home.goSpace('nlp', 'Language lab', 2);
      await t.pumpAndSettle();
      Future<void> tap(String label) => t.tapControl(find.text(label).last);
      await tap('Groups');
      await tap('Analysts');
      expect(find.text('No members'), findsOneWidget);
      await tap('Close');
      await t.tapControl(find.byTooltip('Actions').last);
      await tap(action);
      if (action == 'Rename') {
        await t.enterText(find.byType(TextFormField).last, 'Reviewers');
        await tap('Continue');
      } else if (action == 'Add member') {
        await tap(api.user);
      }
      expect(api.writes, isEmpty);
      api.demoted = action == 'Delete group';
      await tap(action);
      if (api.demoted) {
        expect(api.writes, isEmpty);
        expect(find.textContaining('Project access changed'), findsOneWidget);
      } else {
        final (route, scope, payload) = api.writes.single;
        expect(scope, 'nlp');
        expect(
          route,
          action == 'Rename'
              ? 'projects/v2/renameGroup'
              : 'projects/v2/groupMembers',
        );
        expect(payload['items'].single, {
          'group': 'nlp-team',
          if (action == 'Rename')
            'newTitle': 'Reviewers'
          else
            'username': api.user,
        });
      }
    });
  }

  testWidgets(
    'Invitation access checks the selected group again after review',
    (t) async {
      final api = ResearchFixture();
      await t.binding.setSurfaceSize(const Size(1240, 900));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(home: Home(api, () {})));
      await t.pumpAndSettle();
      final dynamic home = t.state(find.byType(Home));
      home.goSpace('nlp', 'Language lab', 2);
      await t.pumpAndSettle();
      Future<void> tap(String label) => t.tapControl(find.text(label).last);
      await tap('Pending invitations');
      await tap('Invitation links');
      for (final stale in [true, false]) {
        await t.tapControl(find.byTooltip('Actions').last);
        await tap('Edit access');
        await tap('Analysts');
        await tap('Keep expiry');
        await tap('7 days');
        await tap('Review');
        expect(find.textContaining('Groups: Analysts'), findsOneWidget);
        expect(api.writes, isEmpty);
        api.removedGroup = stale;
        await tap('Update invitation');
        if (stale) {
          expect(
            find.textContaining('Group membership changed'),
            findsOneWidget,
          );
          api.removedGroup = false;
        }
      }
      final (path, scope, request) = api.writes.single;
      expect(path, 'projects/v2/updateInviteLink');
      expect(scope, 'nlp');
      expect(request['role'], 'USER');
      expect(request['groups'], ['nlp-team']);
    },
  );
}
