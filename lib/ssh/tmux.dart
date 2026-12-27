import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

typedef Pane = ({
  String id,
  String label,
  int window,
  bool active,
  int width,
  int height,
  int x,
  int y,
});

enum TmuxAction {
  create('New window', 'c', 'new-window'),
  next('Next window', 'n', 'next-window'),
  previous('Previous window', 'p', 'previous-window'),
  horizontal('Split left/right', '%', 'split-window -h'),
  vertical('Split top/bottom', '"', 'split-window -v'),
  cycle('Next pane', 'o', 'select-pane -t :.+'),
  zoom('Toggle pane zoom', 'z', 'resize-pane -Z'),
  detach('Detach', 'd', 'detach-client');

  const TmuxAction(this.label, this.key, this.command);
  final String label, key, command;
}

typedef _Reply = ({
  void Function(List<String>) success,
  void Function()? error,
});

/// One control client, scoped to the attached session. Keep protocol traffic
/// out of the terminal emulator, including responses to typed input.
class TmuxControl {
  TmuxControl(this.send, this.paint, this.changed, this.failure, {this.notice});
  final void Function(String)? notice;
  bool prefix = false;
  bool exited = false;
  final void Function(String) send;
  final void Function(String) paint;
  final void Function() changed;
  final void Function(String) failure;
  final _pending = Queue<_Reply>();
  List<Pane> panes = [];
  Pane? selected;
  bool ready = false, _listing = false, _again = false, _failed = false;
  String? _block;
  final _lines = <String>[];
  int _length = 0;
  late final _decoder = const Utf8Decoder(allowMalformed: true)
      .startChunkedConversion(_Sink(paint));

  void _command(
    String text, [
    void Function(List<String>)? reply,
    void Function()? error,
  ]) {
    if (_failed) return;
    _pending.add((success: reply ?? (_) {}, error: error));
    send('$text\n');
  }

  void resize(int cols, int rows) {
    if (ready) _command('refresh-client -C ${cols}x$rows');
  }

  void refresh() {
    if (!ready) return;
    if (_listing) {
      _again = true;
      return;
    }
    _listing = true;
    _command(
      "list-panes -s -F '#{pane_id} #{window_index} #{pane_index} #{pane_width} #{pane_height} #{cursor_x} #{cursor_y} #{window_active}#{pane_active}'",
      (lines) {
        _listing = false;
        Pane? active;
        final found = <Pane>[];
        for (final line in lines) {
          final v = line.split(' ');
          if (v.length != 8 ||
              !RegExp(r'^%[0-9]+$').hasMatch(v.first) ||
              !v.skip(1).every((n) => RegExp(r'^[0-9]{1,8}$').hasMatch(n))) {
            continue;
          }
          final p = (
            id: v[0],
            window: int.parse(v[1]),
            active: v.last.endsWith("1"),
            label: 'Window ${v[1]} · Pane ${v[2]}',
            width: int.parse(v[3]),
            height: int.parse(v[4]),
            x: int.parse(v[5]),
            y: int.parse(v[6]),
          );
          if (p.width < 1 || p.width > 1000 || p.height < 1 || p.height > 500) {
            continue;
          }
          found.add(p);
          if (v.last == '11') active = p;
        }
        panes = found;
        if (found.isEmpty) return _fail();
        final next = active ?? found.first;
        if (next.id != selected?.id ||
            next.width != selected?.width ||
            next.height != selected?.height) {
          _show(next);
        } else {
          changed();
        }
        if (_again) {
          _again = false;
          refresh();
        }
      },
    );
  }

  void select(Pane p) {
    if (!panes.contains(p)) return;
    _action(
      'select-window -t ${p.id}',
      () => _action('select-pane -t ${p.id}'),
    );
  }

  void _show(Pane p) {
    selected = p;
    changed();
    _command('capture-pane -pe -t ${p.id}', (lines) {
      if (selected?.id != p.id) return;
      paint(
        '\x1b[?1049l\x1b[0m\x1b[2J\x1b[H${lines.join('\r\n')}\x1b[0m\x1b[${p.y + 1};${p.x + 1}H',
      );
    }, refresh);
  }

  void _action(String command, [void Function()? then]) {
    if (selected == null) return;
    _command(command, (_) => (then ?? refresh)(), () {
      notice?.call(
        'tmux could not perform this action. Check the pane size and available windows.',
      );
      refresh();
    });
  }

  void perform(TmuxAction action) {
    prefix = false;
    _action(
      action.command,
      action == TmuxAction.detach
          ? () {
              exited = true;
            }
          : null,
    );
  }

  // Control clients send keys directly into panes, bypassing tmux key bindings.
  // Never interpolate arbitrary input or interpret pasted command strings.
  void input(String text) {
    if (selected == null || text.isEmpty) return;
    if (prefix) {
      prefix = false;
      changed();
      final action = TmuxAction.values.where((a) => a.key == text).firstOrNull;
      if (action != null) return perform(action);
      if (RegExp(r'^[0-9]$').hasMatch(text)) {
        return _action('select-window -t :$text');
      }
      const directions = {
        '\x1b[A': 'U',
        '\x1b[B': 'D',
        '\x1b[C': 'R',
        '\x1b[D': 'L',
      };
      final direction = directions[text];
      if (direction != null) return _action('select-pane -$direction');
      if (text == '\x1b') return;
      if (text != '\x02') {
        notice?.call(
          'Unsupported shortcut. Use the tmux menu or standard tmux for custom bindings.',
        );
        return;
      }
    } else if (text == '\x02') {
      prefix = true;
      changed();
      return;
    }
    final id = selected?.id;
    if (id == null) return;
    final bytes = utf8.encode(text);
    for (var i = 0; i < bytes.length; i += 128) {
      final hex = bytes
          .skip(i)
          .take(128)
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join(' ');
      _command('send-keys -H -t $id $hex');
    }
  }

  void _fail() {
    if (_failed) return;
    _failed = true;
    failure(
      'tmux control failed. Check that the job supports tmux -CC or try plain SSH.',
    );
  }

  /// Receive lines decoded as Latin-1 to preserve arbitrary byte boundaries
  /// across consecutive %output records, including split UTF-8 characters.
  void line(String raw) {
    if (_failed) return;
    if (_block != null) {
      final error = raw == '%error $_block';
      if (error || raw == '%end $_block') {
        if (error &&
            (!ready || _pending.isEmpty || _pending.first.error == null)) {
          return _fail();
        }
        _block = null;
        if (!ready) {
          ready = true;
          changed();
          refresh();
        } else if (_pending.isNotEmpty) {
          final reply = _pending.removeFirst();
          if (error) {
            reply.error!();
          } else {
            reply.success(List.of(_lines));
          }
        }
        _lines.clear();
        _length = 0;
      } else {
        _length += raw.length + 1;
        if (_length > 2000000) return _fail();
        _lines.add(utf8.decode(latin1.encode(raw), allowMalformed: true));
      }
      return;
    }
    final start = RegExp(r'%begin (\d+ \d+ \d+)$').firstMatch(raw);
    if (start != null) {
      _block = start[1];
    } else if (raw.startsWith('%output ') && selected != null) {
      final prefix = '%output ${selected!.id} ';
      if (!raw.startsWith(prefix)) return;
      final data = raw
          .substring(prefix.length)
          .replaceAllMapped(
            RegExp(r'\\([0-3][0-7]{2})'),
            (m) => String.fromCharCode(int.parse(m[1]!, radix: 8)),
          );
      _decoder.add(Uint8List.fromList(data.codeUnits));
    } else if (raw == '%exit' || raw.startsWith('%exit ')) {
      exited = true;
      send('\n');
    } else if (RegExp(
      r'^%(layout-change|window-add|window-close|session-window-changed|window-pane-changed) ',
    ).hasMatch(raw)) {
      refresh();
    }
  }
}

class _Sink implements Sink<String> {
  final void Function(String) output;
  _Sink(this.output);
  @override
  void add(String obj) => output(obj);
  @override
  void close() {}
}
