import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/connections.dart';
import 'package:ucloud_app/ssh_target.dart';
import 'package:ucloud_app/terminal.dart';

void main() {
  final target = SshTarget.parse('ssh ucloud@gateway.example -p 22441')!;
  test('SSH uses validated fields and never includes shell text', () {
    expect(
      target.command(ShellMode.plain, ''),
      'ssh -a -x -p 22441 -l ucloud -- gateway.example',
    );
    expect(
      SshTarget.parse('ssh -p2222 -l me [2001:db8::1]')!.endpoint,
      '[2001:db8::1]:2222',
    );
    expect(SshTarget.parse('ssh me@host')!.port, 22);
    for (final input in [
      'ssh -o ProxyCommand=bad me@host',
      'ssh -i file me@host',
      'ssh -l user me@host',
      'ssh me@-p22',
      'ssh a@b@c',
      'ssh -p 0 host',
      'ssh host -p 65536',
      'ssh host -p 22 -p 23',
      'ssh host;echo',
      'ssh host whoami',
      'ssh bad|user@host',
      r'ssh $(bad)@host',
      'ssh host\nother',
    ]) {
      expect(SshTarget.parse(input), isNull, reason: input);
    }
    for (final name in [
      '-x',
      '',
      'test.name',
      'foo:1',
      'x;ls',
      'name with spaces',
      'x' * 65,
    ]) {
      expect(() => target.command(ShellMode.tmux, name), throwsFormatException);
    }
  });
  test('Failure and invalid updates clear previous endpoints', () {
    final info = JobConnections({}, []);
    for (final line in ['SSH: Failure!', 'SSH Access: ssh a@host;bad']) {
      info.updates([
        {'status': 'SSH Access: ssh -p 2200 me@host.example'},
      ]);
      expect(info.target?.user, 'me');
      expect(info.agentData['sshEndpoint'], 'host.example:2200');
      info.updates([
        {'status': line},
      ]);
      expect(info.target, isNull);
      expect(info.agentData.containsKey('sshPort'), isFalse);
    }
  });

  Future<void> dialog(
    WidgetTester t, {
    bool demo = false,
    bool Function()? current,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => showDialog<void>(
                context: c,
                builder: (_) => TerminalDialog(
                  target: target,
                  jobId: '42',
                  demo: demo,
                  current: current ?? () => true,
                ),
              ),
              child: const Text('SSH'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('SSH'));
    await t.pumpAndSettle();
  }

  testWidgets('Offline demo only previews commands', (t) async {
    await dialog(t, demo: true);
    expect(find.text('Copy command'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.textContaining('gateway.example:22441'), findsOneWidget);
  });

  testWidgets(
    'Dialog offers embedded control mode and platform apps',
    (t) async {
      FlutterSecureStorage.setMockInitialValues({});
      await t.binding.setSurfaceSize(const Size(370, 690));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await dialog(t);
      await t.tap(
        find
            .text(
              defaultTargetPlatform == TargetPlatform.macOS
                  ? 'Terminal'
                  : 'Embedded terminal',
            )
            .last,
      );
      await t.pumpAndSettle();
      final alternative = switch (defaultTargetPlatform) {
        TargetPlatform.macOS => 'iTerm2',
        TargetPlatform.windows => 'Windows Terminal',
        TargetPlatform.linux => 'System terminal',
        TargetPlatform.iOS => 'Blink Shell',
        _ => 'ConnectBot',
      };
      expect(find.text(alternative), findsWidgets);
      await t.tap(find.text('Embedded terminal').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Plain SSH').last);
      await t.pumpAndSettle();
      await t.tap(find.textContaining('Window and pane picker').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(find.text('tmux -CC new-session -A -s ucloud-42'), findsOneWidget);
      expect(find.text('Minimum terminal size'), findsOneWidget);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );
  final mac = TargetPlatformVariant.only(TargetPlatform.macOS);

  const channel = MethodChannel('ucloud/terminal');
  final requests = <MethodCall>[];
  setUp(() {
    requests.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'preferences') {
            return {'available': true, 'preferITerm': false};
          }
          requests.add(call);
          return 'Terminal';
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );

  testWidgets(
    'iTerm2 native integration falls back to regular tmux on Terminal',
    (t) async {
      await dialog(t);
      Future<void> tap(String text) async {
        final item = find.text(text).last;
        await t.ensureVisible(item);
        await t.pumpAndSettle();
        await t.tap(item);
        await t.pumpAndSettle();
      }

      await tap('Terminal');
      await tap('iTerm2');
      await tap('Plain SSH');
      await tap('tmux · iTerm2 windows');
      expect(find.text('ucloud-42'), findsOneWidget);
      await t.enterText(find.byType(TextFormField), 'x;bad');
      await t.pumpAndSettle();
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await t.enterText(find.byType(TextFormField), 'work');
      await t.pumpAndSettle();
      await tap('Open iTerm2');
      expect(requests.single.arguments, {
        'command': 'ssh -a -x -t -p 22441 -l ucloud -- gateway.example tmux -CC new-session -A -s work',
        'fallback': 'ssh -a -x -t -p 22441 -l ucloud -- gateway.example tmux new-session -A -s work',
        'iTerm': true,
      });
      expect(find.textContaining('Opened Terminal'), findsOneWidget);
    },
    variant: mac,
  );

  testWidgets('Changed job blocks handoff', (t) async {
    await dialog(t, current: () => false);
    await t.tap(find.text('Open Terminal'));
    await t.pumpAndSettle();
    expect(requests, isEmpty);
    expect(find.textContaining('address changed'), findsOneWidget);
  }, variant: mac);
}
