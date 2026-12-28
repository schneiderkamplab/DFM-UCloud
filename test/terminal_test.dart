import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/connections.dart';
import 'package:ucloud_app/ssh_target.dart';
import 'package:ucloud_app/terminal.dart';
import 'package:ucloud_app/ssh/preferences.dart';
import 'package:ucloud_app/ssh/external.dart';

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
                  account: 'fixture',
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
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('Copy command'), findsNothing);
      await t.tap(find.text('Continue to login'));
      await t.pumpAndSettle();
      expect(find.text('ucloud-42'), findsOneWidget);
      expect(find.text('Browse existing tmux sessions'), findsOneWidget);
      await t.enterText(find.byType(TextFormField), '-invalid');
      await t.pumpAndSettle();
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Connect'))
            .onPressed,
        isNull,
      );
      expect(find.text('SSH command'), findsNothing);
      expect(find.text('Browse existing tmux sessions'), findsOneWidget);
      await t.enterText(find.byType(TextFormField), 'new-name');
      await t.pumpAndSettle();
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Connect'))
            .onPressed,
        isNotNull,
      );
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.text('Minimum terminal size'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      final previous = await TerminalPreferences(
        'fixture',
        '42',
      ).load(available: [], fallback: null);
      expect(previous.mode, ShellMode.plain);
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
  String? clipboard;
  String opened = 'Terminal';
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    requests.clear();
    clipboard = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = call.arguments['text'];
          }
          return null;
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'preferences') {
            return {'available': true, 'preferITerm': false};
          }
          requests.add(call);
          return opened;
        });
  });
  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  for (final result in ['iTerm2', 'Terminal']) {
    testWidgets('iTerm2 control mode handoff via $result', (t) async {
      await dialog(t);
      Future<void> tap(String text) async {
        final item = find.text(text).last;
        await t.ensureVisible(item);
        await t.pumpAndSettle();
        await t.tap(item);
        await t.pumpAndSettle();
      }

      opened = result;
      await tap('Terminal');
      await tap('iTerm2');
      await tap('Plain SSH');
      await tap('tmux -CC · Tabs in a new window');
      expect(find.textContaining('Run in New Window'), findsOneWidget);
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
        'host': 'gateway.example',
        'port': 22441,
        'user': 'ucloud',
        'iTerm': true,
        'tmuxSession': 'work',
      });
      if (result == 'Terminal') {
        expect(clipboard, 'tmux new-session -A -s work');
        expect(find.textContaining('Opened Terminal'), findsOneWidget);
      } else {
        expect(clipboard, isNull);
        await tap('SSH');
        expect(find.text('Open iTerm2'), findsOneWidget);
        expect(find.text('tmux -CC · Tabs in a new window'), findsOneWidget);
        expect(find.text('work'), findsOneWidget);
        expect(requests, hasLength(1));
      }
    }, variant: mac);
  }

  test(
    'Last app and mode survive reload, session names stay job-specific',
    () async {
      const options = [SshApp.terminal, SshApp.iTerm];
      final first = TerminalPreferences('a', '42');
      await first.save(SshApp.iTerm, ShellMode.integrated, 'work');
      await (await SharedPreferences.getInstance()).reload();
      final second = await TerminalPreferences(
        'a',
        '43',
      ).load(available: options, fallback: SshApp.terminal);
      expect(second, (
        app: SshApp.iTerm,
        mode: ShellMode.integrated,
        session: 'ucloud-43',
      ));
      await TerminalPreferences('a', '43').save(null, ShellMode.plain, '');
      expect(await first.load(available: options, fallback: SshApp.terminal), (
        app: SshApp.iTerm,
        mode: ShellMode.integrated,
        session: 'work',
      ));
      final different = await TerminalPreferences(
        'b',
        '42',
      ).load(available: options, fallback: SshApp.terminal);
      expect(different, (
        app: SshApp.terminal,
        mode: ShellMode.plain,
        session: 'ucloud-42',
      ));
      final unavailable = await first.load(
        available: [SshApp.terminal],
        fallback: SshApp.terminal,
      );
      expect(unavailable, (
        app: SshApp.terminal,
        mode: ShellMode.tmux,
        session: 'work',
      ));
      await first.save(null, ShellMode.plain, '');
      expect(await first.load(available: options, fallback: SshApp.iTerm), (
        app: null,
        mode: ShellMode.plain,
        session: 'work',
      ));
      await first.save(null, ShellMode.integrated, 'ucloud-42');
      expect(
        (await first.load(
          available: options,
          fallback: SshApp.terminal,
        )).session,
        'ucloud-42',
      );
    },
  );
  test('Last connected session survives reopening and stays scoped to the job and account', () async {
    final prefs = TerminalPreferences('demo', '42');
    await prefs.connected(ShellMode.integrated, 'research');
    await (await SharedPreferences.getInstance()).reload();
    final saved = await TerminalPreferences(
      'demo',
      '42',
    ).load(available: [], fallback: null);
    expect(saved.session, 'research');
    expect(saved.mode, ShellMode.integrated);
    expect(await prefs.lastSession(['newer', 'research']), 'research');
    await prefs.connected(ShellMode.integrated, 'data set');
    expect(await prefs.lastSession(['research', 'data set']), 'data set');
    expect(
      await TerminalPreferences('demo', '43').lastSession(['data set']),
      isNull,
    );
    expect(
      await TerminalPreferences('other', '42').lastSession(['data set']),
      isNull,
    );
    expect(await prefs.lastSession(['research']), isNull);
  });
  testWidgets('Embedded tmux edits and copies the session only at login', (
    t,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final prefs = TerminalPreferences('fixture', '42');
    await prefs.save(null, ShellMode.tmux, 'previous');
    await dialog(t);
    expect(find.text('previous'), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
    await t.tap(find.text('Continue to login'));
    await t.pumpAndSettle();
    expect(find.text('previous'), findsOneWidget);
    expect(find.text('Browse existing tmux sessions'), findsOneWidget);
    final username = find.widgetWithText(TextField, 'SSH username');
    await t.enterText(username, 'bad;name');
    await t.pumpAndSettle();
    expect(find.text('SSH command'), findsNothing);
    await t.enterText(username, 'scientist');
    await t.enterText(find.byType(TextFormField), 'research');
    await t.pumpAndSettle();
    await t.tap(find.text('SSH command'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Copy command'));
    await t.pumpAndSettle();
    await t.tap(find.text('Copy command'));
    await t.pumpAndSettle();
    expect(
      clipboard,
      target.withUser('scientist')!.command(ShellMode.tmux, 'research'),
    );
    expect(
      (await prefs.load(available: [], fallback: null)).session,
      'research',
    );
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tap(find.text('Continue to login'));
    await t.pumpAndSettle();
    expect(find.text('research'), findsOneWidget);
    await t.tap(find.text('Browse existing tmux sessions'));
    await t.pumpAndSettle();
    expect(find.textContaining('To list sessions'), findsOneWidget);
    expect(requests, isEmpty);
  });
  testWidgets('Copy remembers session, Close discards later edits', (t) async {
    await dialog(t);
    await t.tap(find.text('Plain SSH'));
    await t.pumpAndSettle();
    await t.tap(find.text('tmux').last);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), 'custom');
    await t.pumpAndSettle();
    await t.tap(find.text('Copy command'));
    await t.pumpAndSettle();
    await t.tap(find.text('SSH'));
    await t.pumpAndSettle();
    expect(find.text('custom'), findsOneWidget);
    await t.enterText(find.byType(TextFormField), 'unused');
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    await t.tap(find.text('SSH'));
    await t.pumpAndSettle();
    expect(find.text('custom'), findsOneWidget);
    expect(requests, isEmpty);
  }, variant: mac);
  testWidgets('Plain SSH sends only the address and leaves clipboard alone', (
    t,
  ) async {
    await dialog(t);
    await t.tap(find.text('Open Terminal'));
    await t.pumpAndSettle();
    expect(requests.single.arguments, {
      'host': 'gateway.example',
      'port': 22441,
      'user': 'ucloud',
      'iTerm': false,
    });
    expect(clipboard, isNull);
  }, variant: mac);
  testWidgets('Changed job blocks handoff', (t) async {
    await dialog(t, current: () => false);
    await t.tap(find.text('Open Terminal'));
    await t.pumpAndSettle();
    expect(requests, isEmpty);
    expect(find.textContaining('address changed'), findsOneWidget);
  }, variant: mac);
}
