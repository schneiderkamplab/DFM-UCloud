import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';

class _Directory extends Preview {
  final writes = <(String, String?, Json)>[];
  _Directory() {
    people.add({'username': 'Sam', 'role': 'ADMIN'});
  }
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (body != null) writes.add((path, project, body['items'].single as Json));
    return super.request(path, project: project, body: body, query: query);
  }
}

void main() {
  Future<void> tap(WidgetTester t, String label) async {
    final target = find.text(label).first;
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  Future<_Directory> start(WidgetTester t, {String project = 'nlp'}) async {
    final api = _Directory();
    await t.pumpWidget(MaterialApp(home: Home(api, () {})));
    await t.pumpAndSettle();
    final dynamic home = t.state(find.byType(Home));
    home.goSpace(project, 'Test project', 2);
    await t.pumpAndSettle();
    return api;
  }

  testWidgets('Compact Members filters by role, labels self and protects PI', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final api = await start(t);
    expect(find.text('Manage ›'), findsNWidgets(2));
    expect(find.text('You'), findsOneWidget);
    expect(
      t.getTopLeft(find.text('alex')).dy,
      lessThan(t.getTopLeft(find.text('Sam')).dy),
    );
    await tap(t, 'Admins  1');
    expect(find.text('Nora Jensen'), findsNothing);
    expect(find.text('Sam'), findsOneWidget);
    await tap(t, 'All  3');
    await t.enterText(find.byType(TextField), 'principal');
    await t.pumpAndSettle();
    expect(find.text('Manage ›'), findsNothing);
    expect(find.text('alex'), findsOneWidget);
    expect(api.writes, isEmpty);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Ordinary members can search but cannot invite or manage', (
    t,
  ) async {
    await start(t, project: 'vision');
    expect(find.text('Your role · Member'), findsOneWidget);
    expect(find.text('Invite member'), findsNothing);
    expect(find.text('Manage ›'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Invite rejects duplicates, reviews project and waits for confirmation',
    (t) async {
      final api = await start(t);
      await tap(t, 'Invite member');
      final input = find.byType(TextField).last;
      await t.enterText(input, 'Sam');
      await t.pumpAndSettle();
      expect(find.text('Already a member'), findsOneWidget);
      await t.enterText(input, ' lee ');
      await t.pumpAndSettle();
      await tap(t, 'Review invitation');
      expect(find.text('nlp'), findsOneWidget);
      expect(find.text('lee'), findsOneWidget);
      expect(api.writes, isEmpty);
      await tap(t, 'Send invitation');
      final write = api.writes.single;
      expect(write.$1, 'projects/v2/invites');
      expect(write.$2, 'nlp');
      expect(write.$3, {'recipient': 'lee'});
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Removal is separate, cancellable and blocked if role changed during review',
    (t) async {
      final api = await start(t);
      await tap(t, 'Manage ›');
      await tap(t, 'Remove from project');
      await tap(t, 'Cancel');
      expect(api.writes, isEmpty);
      await tap(t, 'Manage ›');
      await tap(t, 'Remove from project');
      api.people.last['role'] = 'PI';
      await tap(t, 'Confirm removal');
      expect(api.writes, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
}
