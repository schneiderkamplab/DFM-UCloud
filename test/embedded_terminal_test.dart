import 'dart:io';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/ssh/connection.dart';
import 'package:ucloud_app/ssh/diagnostics.dart';
import 'package:ucloud_app/ssh/keyboard.dart';
import 'package:ucloud_app/ssh/external.dart';
import 'package:ucloud_app/ssh/shell.dart';
import 'package:ucloud_app/ssh/tmux.dart';
import 'package:ucloud_app/ssh/sessions.dart';
import 'package:ucloud_app/ssh/viewport.dart';
import 'package:ucloud_app/ssh_target.dart';
import 'package:xterm/xterm.dart';

import 'terminal_surface.dart';

void main() {
  terminalSurfaceTest();
  test('SSH log accepts only known failures and resets on manual retry', () {
    final log = SshLog()..begin(useKey: true, retry: false);
    expect(SshEvent.failure('key'), SshEvent.invalidKey);
    expect(SshEvent.failure('ssh'), SshEvent.protocol);
    expect(SshEvent.failure('ready'), SshEvent.failed);
    log.add(SshEvent.failure('synthetic sensitive text'));
    log.begin(useKey: true, retry: true);
    expect(log.text, contains('Attempt ended'));
    expect(log.text, isNot(contains('sensitive')));
    log.begin(useKey: false, retry: false);
    expect(log.text, isNot(contains('Attempt ended')));
  });
  final target = SshTarget.parse('ssh -p 2222 me@fixture.invalid')!;
  test('Desktop OpenSSH handoffs use fixed executable paths and validated arguments', () async {
    final request = ExternalSsh(target, ShellMode.tmux, 'check');
    final programs = <String>[];
    final arguments = <List<String>>[];
    Future<void> start(String program, List<String> args) async {
      programs.add(program);
      arguments.add(args);
      if (program.endsWith('x-terminal-emulator')) {
        throw ProcessException(program, args);
      }
    }

    expect(await request.openDesktop(SshApp.linux, {}, start), true);
    expect(programs, [
      '/usr/bin/x-terminal-emulator',
      '/usr/bin/gnome-terminal',
    ]);
    expect(arguments.last, [
      '--',
      '/usr/bin/ssh',
      ...target.arguments(ShellMode.tmux, 'check'),
    ]);
    expect(await request.openDesktop(SshApp.windows, {}, start), false);
    expect(
      await request.openDesktop(SshApp.windows, {
        'LOCALAPPDATA': r'C:\Local Data',
        'SystemRoot': r'C:\Windows',
      }, start),
      true,
    );
    expect(programs.last, r'C:\Local Data\Microsoft\WindowsApps\wt.exe');
    expect(arguments.last, [
      'new-tab',
      r'C:\Windows\System32\OpenSSH\ssh.exe',
      ...target.arguments(ShellMode.tmux, 'check'),
    ]);
    expect(arguments.last.last, 'tmux new-session -A -s check');
  });

  testWidgets('Desktop keyboard input and wheel zoom preserve grid', (t) async {
    final out = StringBuffer();
    double? changedZoom;
    final term = Terminal()..onOutput = out.write;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            height: 180,
            child: TerminalViewport(
              term,
              initialZoom: 1.5,
              onZoom: (v) => changedZoom = v,
              minCols: 80,
              minRows: 24,
              resize: (_, _) {},
            ),
          ),
        ),
      ),
    );
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.keyX, character: 'x');
    expect(out.toString(), 'x');
    final view = find.byType(TerminalView);
    final before = t.getRect(view);
    Future<void> wheel() async {
      await t.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(120, 80),
          scrollDelta: Offset(0, -50),
        ),
      );
      await t.pump();
    }

    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await wheel();
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(t.getRect(view).width, greaterThan(before.width));
    expect(changedZoom, closeTo(1.65, .001));
    expect(term.viewWidth, 80);
    expect(term.viewHeight, 24);
  }, variant: TargetPlatformVariant.desktop());
  test('control mode decodes bytes, scopes input to a pane and hides protocol frames', () {
    final sent = <String>[], out = StringBuffer();
    final tmux = TmuxControl(sent.add, out.write, () {}, fail);
    void reply(List<String> lines) {
      tmux.line('\x1bP1000p%begin 1 2 1');
      for (final l in lines) {
        tmux.line(l);
      }
      tmux.line('%end 1 2 1');
    }

    reply([]);
    expect(sent.single, startsWith('list-panes -s'));
    reply([
      '%1 0 0 90 30 1 2 00',
      '%7 1 0 80 25 0 0 11',
      '%8;bad 1 2 80 20 0 0 00',
    ]);
    expect(tmux.panes.length, 2);
    expect(sent.last, 'capture-pane -pe -t %7\n');
    reply(['fixture']);
    tmux.line('%output %1 hidden');
    tmux.line(r'%output %7 \342\202');
    tmux.line(r'%output %7 \254\015\012\134');
    expect(out.toString(), endsWith('€\r\n\\'));
    expect(out.toString(), isNot(contains('hidden')));
    tmux.input('a;\n');
    expect(sent.last, 'send-keys -H -t %7 61 3b 0a\n');
    reply([]);
    tmux.select(tmux.panes.first);
    expect(sent.last, 'select-window -t %1\n');
    reply([]);
    expect(sent.last, 'select-pane -t %1\n');
    reply([]);
    reply(['%1 0 0 90 30 1 2 11', '%7 1 0 80 25 0 0 00']);
    expect(sent.last, 'capture-pane -pe -t %1\n');
    reply(['%output %7 text']);
    expect(out.toString(), contains('%output %7 text'));
    tmux.resize(110, 35);
    expect(sent.last, 'refresh-client -C 110x35\n');
    reply([]);
    tmux.perform(TmuxAction.detach);
    expect(sent.last, 'detach-client\n');
    expect(tmux.exited, isFalse);
    reply([]);
    expect(tmux.exited, isTrue);
  });
  testWidgets(
    'tmux menu, mobile prefix and rejected actions keep the shell usable',
    (t) async {
      final sent = <String>[], notices = <String>[];
      final control = TmuxControl(
        sent.add,
        (_) {},
        () {},
        fail,
        notice: notices.add,
      );
      void reply([String? line, bool error = false]) {
        control.line('%begin 1 2 1');
        if (line != null) control.line(line);
        control.line(error ? '%error 1 2 1' : '%end 1 2 1');
      }

      reply();
      reply('%1 0 0 90 30 1 2 11');
      reply();
      final terminal = ShellTerminal()..onOutput = control.input;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [TmuxMenu(control, control.input), KeyBar(terminal)],
            ),
          ),
        ),
      );
      await t.tap(find.byTooltip('tmux windows and panes'));
      await t.pumpAndSettle();
      await t.tap(find.text('New window'));
      await t.pumpAndSettle();
      expect(sent.last, 'new-window\n');
      reply('private fixture error', true);
      expect(notices.single, isNot(contains('private')));
      expect(sent.last, startsWith('list-panes'));
      reply('%1 0 0 90 30 1 2 11');
      await t.tap(find.text('Ctrl'));
      terminal.keyInput(TerminalKey.keyB);
      expect(control.prefix, isTrue);
      terminal.textInput('c');
      expect(sent.last, 'new-window\n');
      reply();
      reply('%1 0 0 90 30 1 2 00');
      final before = sent.length;
      control.input('\x02');
      control.input('c; kill-server');
      expect(sent.length, before);
      control.input('\x02');
      control.input('\x02');
      expect(sent.last, 'send-keys -H -t %1 02\n');
    },
  );
  testWidgets(
    'Window tabs group panes and select the active pane in each window',
    (t) async {
      final sent = <String>[];
      final mux = TmuxControl(sent.add, (_) {}, () {}, fail);
      for (final line in [
        '%begin 1 1 1',
        '%end 1 1 1',
        '%begin 1 2 1',
        '%1 0 0 80 25 0 0 11',
        '%2 1 0 80 25 0 0 00',
        '%3 1 1 80 25 0 0 01',
        '%end 1 2 1',
        '%begin 1 3 1',
        '%end 1 3 1',
      ]) {
        mux.line(line);
      }
      for (final brightness in Brightness.values) {
        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: brightness,
              textButtonTheme: TextButtonThemeData(
                style: TextButton.styleFrom(backgroundColor: Colors.white),
              ),
            ),
            home: Scaffold(body: TmuxTabs(mux, 'research')),
          ),
        );
        await t.pumpAndSettle();
        final backgrounds = <Color>{};
        for (final index in [0, 1]) {
          final label = find.text('Window $index');
          expect(label, findsOneWidget);
          final background = t
              .widget<Material>(
                find.ancestor(of: label, matching: find.byType(Material)).first,
              )
              .color!;
          backgrounds.add(background);
          final foreground = DefaultTextStyle.of(t.element(label)).style.color!;
          final levels = [
            background.computeLuminance(),
            foreground.computeLuminance(),
          ]..sort();
          expect(
            (levels.last + .05) / (levels.first + .05),
            greaterThanOrEqualTo(7),
          );
        }
        expect(backgrounds, hasLength(2));
      }
      await t.tap(find.text('Window 1'));
      expect(sent.last, 'select-window -t %3\n');
    },
  );
  testWidgets('existing sessions rank by activity and attach by numeric ID', (
    t,
  ) async {
    final sessions = await TmuxSession.read(
      Stream.value(
        utf8.encode(
          'banner\r\nuc-session \$8 111 2 0 old\r\nuc-session \$2 999 3 1 latest; example\r\nuc-session \$x 999 1 1 bad\r\n',
        ),
      ),
    );
    expect(sessions.map((s) => s.name), ['latest; example', 'old']);
    expect(
      sessions.first.attach(ShellMode.integrated),
      "tmux -CC attach-session -t '\$2'",
    );
    expect(
      sessions.first.attach(ShellMode.tmux),
      "tmux attach-session -t '\$2'",
    );
    await t.pumpWidget(MaterialApp(home: SessionPicker(sessions, last: "old")));
    expect(
      t.getTopLeft(find.text('latest; example')).dy,
      lessThan(t.getTopLeft(find.text('old')).dy),
    );
  });
  testWidgets('Empty session list offers creation and cancel', (t) async {
    var create = false;
    await t.pumpWidget(
      MaterialApp(home: SessionPicker(const [], create: () => create = true)),
    );
    expect(find.text('Cancel').hitTestable(), findsOneWidget);
    await t.tap(find.text('Create first session'));
    expect(create, isTrue);
  });
  test('tmux errors never expose raw provider text', () {
    final errors = <String>[];
    final tmux = TmuxControl((_) {}, (_) {}, () {}, errors.add);
    tmux.line('%begin 1 2 0');
    tmux.line('sensitive fixture');
    tmux.line('%error 1 2 0');
    expect(errors.single, isNot(contains('sensitive')));
  });
  test('refuses stale target before socket creation', () async {
    final errors = <String>[];
    final link = SshConnection(
      target: target,
      mode: ShellMode.plain,
      session: '',
      current: () => false,
      verify: (_) async => false,
      changed: () {},
      ended: (m, l) => errors.add(m),
      cols: 80,
      rows: 24,
    );
    await link.connect('fixture', null, null);
    expect(errors.single, contains('changed'));
  });
  test('external links carry only endpoint fields and use standard tmux', () {
    final choice = ExternalSsh(target, ShellMode.integrated, 'fixture');
    expect(choice.iosDestination(SshApp.blink).scheme, 'blinkshell');
    expect(choice.iosDestination(SshApp.termius).queryParameters, {
      'name': 'Open Termius',
    });
    expect(choice.iosDestination(SshApp.handler), choice.uri);
    expect(choice.uri.toString(), 'ssh://me@fixture.invalid:2222');
    expect(
      choice.blinkCommand,
      'ssh -p 2222 -t me@fixture.invalid tmux new-session -A -s fixture',
    );
    expect(
      ExternalSsh(
        SshTarget.parse('ssh [::1]')!,
        ShellMode.plain,
        '',
      ).uri.toString(),
      'ssh://[::1]:22',
    );
  });
  testWidgets('Android handoffs explicitly choose ConnectBot or Termius', (
    t,
  ) async {
    const channel = MethodChannel('ucloud/ssh');
    final calls = <MethodCall>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final external = ExternalSsh(target, ShellMode.plain, '');
    for (final app in [SshApp.connectBot, SshApp.termius]) {
      expect(await external.open(app, ios: false), true);
      expect(calls.last.arguments, {
        'app': app.name,
        'uri': 'ssh://me@fixture.invalid:2222',
      });
    }
  });
  testWidgets(
    'Soft Return submits once in a shell and tmux control mode',
    (t) async {
      final sent = <String>[];
      final term = ShellTerminal()..onOutput = sent.add;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TerminalViewport(
              term,
              minCols: 80,
              minRows: 24,
              resize: (_, _) {},
            ),
          ),
        ),
      );
      await t.tapAt(const Offset(150, 90));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump();
      expect(t.testTextInput.isVisible, isTrue);
      t.testTextInput.enterText('  \n');
      await t.pump();
      expect(sent, ['\r']);
      final mux = TmuxControl(sent.add, term.write, () {}, fail);
      for (final frame in [
        '%begin 1 1 0',
        '%end 1 1 0',
        '%begin 2 2 1',
        '%7 1 0 100 30 0 0 11',
        '%end 2 2 1',
        '%begin 3 3 1',
        '%end 3 3 1',
      ]) {
        mux.line(frame);
      }
      term.onOutput = mux.input;
      sent.clear();
      t.testTextInput.enterText('  \n');
      await t.pump();
      expect(sent, ['send-keys -H -t %7 0d\n']);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(sent, ['send-keys -H -t %7 0d\n', 'send-keys -H -t %7 0d\n']);
      await t.pumpWidget(const SizedBox());
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );
  test(
    'Return normalization preserves intentional line feeds and pasted text',
    () {
      final sent = <String>[];
      final term = ShellTerminal()..onOutput = sent.add;
      term.textInput('\r\n');
      term.toggle(ShellModifier.ctrl);
      term.textInput('j');
      term.textInput('one\ntwo');
      term.paste('\n');
      term.keyInput(TerminalKey.enter);
      term.keyInput(TerminalKey.numpadEnter);
      expect(sent, ['\r', '\n', 'one\ntwo', '\n', '\r', '\r']);
    },
  );
  testWidgets(
    'One-shot Shift and Meta combine with Ctrl, arrows and Return',
    (t) async {
      final sent = <String>[];
      final term = ShellTerminal()..onOutput = sent.add;
      await t.pumpWidget(MaterialApp(home: Scaffold(body: KeyBar(term))));
      Future<void> tap(String label) async {
        await t.tap(find.textContaining(label));
        await t.pump();
      }

      const meta = 'Meta';
      expect(
        t.getCenter(find.text('Shift')).dx,
        lessThan(t.getCenter(find.text('Ctrl')).dx),
      );
      expect(
        t.getCenter(find.text('Ctrl')).dx,
        lessThan(t.getCenter(find.text(meta)).dx),
      );
      await tap(meta);
      await tap('→');
      await tap('Shift');
      await tap('Enter');
      await tap('Enter');
      await tap('Shift');
      await tap('Tab');
      await tap('Meta');
      term.keyInput(TerminalKey.keyB);
      await tap('Shift');
      term.textInput('5');
      await tap('Ctrl');
      await tap('Shift');
      await tap('Meta');
      await tap('←');
      await tap('Meta');
      await tap('Ctrl');
      term.textInput('x');
      await tap('Meta');
      await tap('Meta');
      term.textInput('b');
      term.keyInput(TerminalKey.enter, shift: true);
      expect(sent, [
        '\x1b[1;3C',
        '\n',
        '\r',
        '\x1b[Z',
        '\x1bb',
        '%',
        '\x1b[1;8D',
        '\x1b\x18',
        'b',
        '\n',
      ]);
      expect(term.modifiers.value, isEmpty);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );
  terminalGestureTest();
  testWidgets('touch keyboard and control keys send input to the terminal', (
    t,
  ) async {
    final output = StringBuffer();
    final term = ShellTerminal()..onOutput = output.write;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Expanded(
                child: TerminalViewport(
                  term,
                  minCols: 80,
                  minRows: 24,
                  resize: (_, _) {},
                ),
              ),
              KeyBar(term),
            ],
          ),
        ),
      ),
    );
    await t.tapAt(const Offset(150, 90));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    expect(t.testTextInput.isVisible, true);
    t.testTextInput.enterText('  x');
    await t.pump();
    await t.tap(find.text('Ctrl'));
    t.testTextInput.enterText('  c');
    await t.pump();
    expect(output.toString(), endsWith('x\x03'));
    await t.tap(find.text('Ctrl'));
    await t.pump();
    expect(t.testTextInput.isVisible, true);
    t.testTextInput.enterText('  a');
    await t.pump();
    expect(output.toString(), endsWith('\x01'));
    await t.tap(find.text('Ctrl'));
    t.testTextInput.enterText('  b');
    await t.pump();
    expect(t.testTextInput.isVisible, true);
    t.testTextInput.enterText('  c');
    await t.pump();
    expect(output.toString(), endsWith('\x02c'));
    await t.ensureVisible(find.text('Enter'));
    await t.pumpAndSettle();
    await t.tap(find.text('Enter'));
    await t.pump();
    expect(output.toString(), endsWith('\x02c\r'));
    await t.pumpWidget(
      MaterialApp(home: Scaffold(body: TmuxMenu(null, output.write))),
    );
    await t.tap(find.byTooltip('tmux windows and panes'));
    await t.pumpAndSettle();
    await t.tap(find.text('Next window'));
    await t.pumpAndSettle();
    expect(output.toString(), endsWith('\x02n'));
  });
  testWidgets(
    'Embedded login restores method and username only for this account, job and endpoint',
    (t) async {
      final id = sha256.convert(
        utf8.encode(
          jsonEncode(['account', '42', target.host, target.port, target.user]),
        ),
      );
      FlutterSecureStorage.setMockInitialValues({
        'ssh.login.$id': jsonEncode({'user': 'custom', 'useKey': false}),
      });
      Future<void> open(String job) async {
        await t.pumpWidget(
          MaterialApp(
            home: EmbeddedShell(
              key: ValueKey(job),
              account: 'account',
              jobId: job,
              target: target,
              mode: ShellMode.plain,
              session: '',
              current: () => false,
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      await open('42');
      expect(find.text('custom'), findsOneWidget);
      expect(
        t
            .widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>))
            .selected,
        {false},
      );
      expect(
        t
            .widgetList<TextField>(find.byType(TextField))
            .where((f) => f.obscureText)
            .single
            .controller!
            .text,
        isEmpty,
      );
      await open('43');
      expect(find.text('custom'), findsNothing);
      expect(find.text('me'), findsOneWidget);
    },
  );
  testWidgets(
    'Forgetting trust keeps address identity and job login, then asks before trusting again',
    (t) async {
      FlutterSecureStorage.setMockInitialValues({});
      await t.pumpWidget(
        MaterialApp(
          home: EmbeddedShell(
            target: target,
            account: 'fixture',
            jobId: '42',
            mode: ShellMode.plain,
            session: 'fixture',
            current: () => true,
          ),
        ),
      );
      await t.pumpAndSettle();
      final dynamic shell = t.state(find.byType(EmbeddedShell));
      const storage = FlutterSecureStorage();
      await storage.write(key: shell.host, value: 'fixture-pin');
      await storage.write(key: shell.loginPreference, value: 'fixture-login');
      await shell.identity.save('fixture-identity');
      expect(await shell.verify('fixture-pin'), isTrue);
      Future<void> tap(String text) async {
        final f = find.text(text);
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap('Host trust');
      await tap('Forget host fingerprint');
      await tap('Forget');
      expect(await storage.read(key: shell.host), isNull);
      expect(await storage.read(key: shell.loginPreference), 'fixture-login');
      expect(await shell.identity.exists(), isTrue);
      final verification = shell.verify('fixture-pin');
      await t.pumpAndSettle();
      expect(find.text('Verify SSH host key'), findsOneWidget);
      await tap('Cancel');
      expect(await verification, isFalse);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Failed SSH setup offers a private in-memory log', (t) async {
    FlutterSecureStorage.setMockInitialValues({});
    await t.pumpWidget(
      MaterialApp(
        home: EmbeddedShell(
          target: target,
          account: 'fixture',
          jobId: '42',
          mode: ShellMode.plain,
          session: 'fixture',
          current: () => true,
        ),
      ),
    );
    await t.pumpAndSettle();

    await t.pumpAndSettle();
    await t.tap(find.text('Connect'));
    await t.pumpAndSettle();
    expect(find.text('Enter a private key.'), findsOneWidget);
    await t.tap(find.text('View SSH log'));
    await t.pumpAndSettle();
    final log = t
        .widget<SelectableText>(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(SelectableText),
          ),
        )
        .data!;
    expect(log, contains('Key could not be loaded'));
    expect(log, isNot(contains('fixture')));
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });
  testWidgets('stored grid and minimum validation without connecting', (
    t,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'ssh.grid': '113x39'});
    await t.pumpWidget(
      MaterialApp(
        home: EmbeddedShell(
          account: 'fixture',
          jobId: '42',
          target: target,
          mode: ShellMode.integrated,
          session: 'fixture',
          current: () => false,
        ),
      ),
    );
    await t.pumpAndSettle();
    final size = find.text('Minimum terminal size');
    await t.ensureVisible(size);
    await t.pumpAndSettle();
    await t.tap(size);
    await t.pumpAndSettle();
    expect(find.text('113'), findsOneWidget);
    expect(find.text('39'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Columns'), '8');
    await t.pumpAndSettle();
    await t.tap(find.text('Connect'));
    await t.pumpAndSettle();
    expect(find.textContaining('40–300'), findsOneWidget);
  });
}
