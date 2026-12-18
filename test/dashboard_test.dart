import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';

class BoardFixture extends Preview {
  bool fail = false;
  bool remove = false;
  int reads = 0;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (body != null) throw StateError('Unexpected write');
    reads++;
    if (fail && project == 'nlp' && path == 'jobs/browse') {
      throw Problem('Read denied');
    }
    final data = await super.request(path, project: project, query: query);
    if (remove && path == 'projects/v2/browse') data['items'] = [];
    if (path == 'accounting/v2/browseWallets' && project == 'vision') {
      data['items'].first['activeUsage'] = 91;
      data['items'].first['activeQuota'] = 100;
    }
    return data;
  }
}

void main() {
  Future<void> start(
    WidgetTester t,
    Preview fixture, [
    Size size = const Size(1080, 740),
  ]) async {
    await t.binding.setSurfaceSize(size);
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(home: Home(fixture, () {})));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String label) async {
    await t.tap(find.text(label).first);
    await t.pumpAndSettle();
  }

  testWidgets(
    'Compact rows keep identities and return to the expanded presentation',
    (t) async {
      await start(t, Preview());
      await t.tap(find.byTooltip('Show compact rows'));
      await t.pumpAndSettle();
      expect(find.textContaining('#23'), findsOneWidget);
      expect(find.textContaining('SSH 22441'), findsWidgets);
      await t.tap(find.byTooltip('Show expanded rows'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Show compact rows'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Compact navigation dismisses the drawer on workspace switch', (
    t,
  ) async {
    await start(t, Preview(), const Size(420, 600));
    await t.tap(find.byIcon(Icons.menu));
    await t.pumpAndSettle();
    await tap(t, 'My workspace');
    await t.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Language lab'),
    );
    await t.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    expect(find.text('Corpus analysis'), findsOneWidget);
    expect(find.text('Model training'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Global run opens its own project and back preserves the search',
    (t) async {
      final api = BoardFixture();
      await start(t, api);
      expect(find.text('Model training'), findsOneWidget);
      expect(find.text('Segmentation'), findsOneWidget);
      await tap(t, 'Mine');
      expect(find.text('Corpus analysis'), findsNothing);
      await tap(t, 'Mine');
      await t.enterText(find.byType(TextField), 'corpus');
      await t.pumpAndSettle();
      await tap(t, 'Corpus analysis');
      expect(t.widget<JobView>(find.byType(JobView)).project, 'nlp');
      expect(find.text('No output yet'), findsNothing);
      await t.scrollUntilVisible(
        find.text('Recent output'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await tap(t, 'Recent output');
      expect(find.text('No output yet'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('corpus'), findsOneWidget);
      expect(find.text('Model training'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Workspace queue and allocation drill-down preserve project', (
    t,
  ) async {
    await start(t, BoardFixture());
    await tap(t, 'Queued');
    expect(find.text('Model training'), findsNothing);
    expect(find.text('Data preparation'), findsNWidgets(3));
    await tap(t, 'Near limit');
    expect(find.text('Medical imaging'), findsOneWidget);
    await tap(t, 'Medical imaging');
    expect(find.text('91% used'), findsOneWidget);
    await tap(t, 'Overview');
    await tap(t, 'Queued');
    expect(find.text('Segmentation'), findsNothing);
    await tap(t, 'Running');
    expect(find.text('Segmentation'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Refresh removes failed rows and revoked workspaces', (t) async {
    final api = BoardFixture();
    await start(t, api);
    api.fail = true;
    await t.tap(find.byIcon(Icons.refresh));
    await t.pumpAndSettle();
    expect(find.text('Corpus analysis'), findsNothing);
    expect(find.text('1 incomplete'), findsOneWidget);
    expect(find.text('Model training'), findsOneWidget);
    await tap(t, '1 incomplete');
    expect(find.textContaining('Unavailable'), findsOneWidget);
    api.remove = true;
    await t.tap(find.byIcon(Icons.refresh));
    await t.pumpAndSettle();
    await tap(t, 'Workspaces');
    expect(find.text('Medical imaging'), findsNothing);
    expect(find.text('Language lab'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Small Mac window and narrow layout support filters and details',
    (t) async {
      await start(t, Preview(), const Size(420, 500));
      await tap(t, 'Running');
      await tap(t, 'Corpus analysis');
      await t.binding.setSurfaceSize(const Size(360, 620));
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, 'Queued');
      await tap(t, 'Workspaces');
      await tap(t, 'Language lab');
      await t.pumpWidget(const SizedBox());
    },
  );
}
