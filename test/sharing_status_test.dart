import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/agent.dart';

class _LocalFixture extends Fake implements AgentServer {
  @override
  bool active = true;
  @override
  String get url => 'http://127.0.0.1:51234/mcp';
  @override
  String get token => 'synthetic-example';
  @override
  AgentJobs? get access => null;
  @override
  AgentProjects? get projects => null;
  @override
  DateTime? get expires => null;
}

void main() {
  testWidgets(
    'Key is hidden until requested, copy keeps access open, inactive and expired hide it',
    (t) async {
      final fixture = _LocalFixture();
      final copies = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copies.add(call.arguments['text']);
          }
          return null;
        },
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: SharingStatus(server: fixture)),
        ),
      );
      Future<void> tap(String tooltip) async {
        final button = find.byTooltip(tooltip);
        await t.ensureVisible(button);
        await t.pumpAndSettle();
        await t.tap(button);
        await t.pumpAndSettle();
      }

      expect(find.text(fixture.token), findsNothing);
      await tap('Copy server URL');
      await tap('Copy MCP key');
      expect(copies, [fixture.url, fixture.token]);
      expect(find.text(fixture.token), findsNothing);
      await tap('Show MCP key');
      expect(find.text(fixture.token), findsOneWidget);
      await tap('Hide MCP key');
      expect(find.text(fixture.token), findsNothing);
      await tap('Show MCP key');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(find.text(fixture.token), findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tap('Show MCP key');
      await t.tap(find.text('Stop access'));
      await t.pumpAndSettle();
      expect(find.text('Stop agent access?'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(find.text(fixture.token), findsNothing);
      await tap('Show MCP key');
      fixture.active = false;
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Expired'), findsOneWidget);
      expect(find.text(fixture.token), findsNothing);
      expect(find.byTooltip('Copy MCP key'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Paused saved access has scope but no credential or copy actions',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SharingStatus(
              server: null,
              grant: SavedSharing('lab', 'Lab', 51234, 'fake', true, false),
              reason: 'Port unavailable',
            ),
          ),
        ),
      );
      expect(find.text('Paused'), findsOneWidget);
      expect(find.text('Lab · lab'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.byTooltip('Show MCP key'), findsNothing);
      expect(find.text('fake'), findsNothing);
    },
  );
}
