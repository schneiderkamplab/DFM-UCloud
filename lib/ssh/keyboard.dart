import 'package:flutter/foundation.dart';
import 'package:xterm/xterm.dart';

enum ShellModifier { shift, ctrl, meta }

/// One-shot modifiers only affect keystrokes, never terminal protocol replies.
class ShellTerminal extends Terminal {
  ShellTerminal() : super(maxLines: 5000);
  final modifiers = ValueNotifier<Set<ShellModifier>>(const {});

  void toggle(ShellModifier key) {
    final next = {...modifiers.value};
    if (!next.remove(key)) next.add(key);
    modifiers.value = next;
  }

  static const _special = {
    TerminalKey.enter: '\r',
    TerminalKey.numpadEnter: '\r',
    TerminalKey.tab: '\t',
    TerminalKey.escape: '\x1b',
    TerminalKey.space: ' ',
    TerminalKey.backspace: '\x7f',
    TerminalKey.arrowUp: '\x1b[A',
    TerminalKey.arrowDown: '\x1b[B',
    TerminalKey.arrowRight: '\x1b[C',
    TerminalKey.arrowLeft: '\x1b[D',
  };

  @override
  bool keyInput(
    TerminalKey key, {
    bool shift = false,
    bool alt = false,
    bool ctrl = false,
  }) {
    final armed = modifiers.value;
    if (armed.isNotEmpty ||
        key == TerminalKey.enter ||
        key == TerminalKey.numpadEnter) {
      var text = _special[key];
      if (key.index >= TerminalKey.keyA.index &&
          key.index <= TerminalKey.keyZ.index) {
        text = String.fromCharCode(97 + key.index - TerminalKey.keyA.index);
      }
      if (text != null) {
        _send(text, shift: shift, alt: alt, ctrl: ctrl);
        return true;
      }
    }
    final handled = super.keyInput(
      key,
      shift: shift || armed.contains(ShellModifier.shift),
      alt: alt || armed.contains(ShellModifier.meta),
      ctrl: ctrl || armed.contains(ShellModifier.ctrl),
    );
    if (handled && armed.isNotEmpty) modifiers.value = const {};
    return handled;
  }

  @override
  void paste(String text) {
    // A paste of one LF is still data, never a Return keystroke.
    if (bracketedPasteMode) {
      super.paste(text);
    } else {
      super.textInput(text);
    }
  }

  @override
  void textInput(String text) {
    // Mobile IMEs can insert LF instead of dispatching a key event.
    if (text == '\n' || text == '\r\n') text = '\r';
    if (text.isEmpty) return;
    _send(text);
  }

  void _send(
    String text, {
    bool ctrl = false,
    bool shift = false,
    bool alt = false,
  }) {
    final armed = modifiers.value;
    if (armed.isNotEmpty) modifiers.value = const {};
    ctrl = ctrl || armed.contains(ShellModifier.ctrl);
    shift = shift || armed.contains(ShellModifier.shift);
    alt = alt || armed.contains(ShellModifier.meta);

    if (ctrl || shift || alt) {
      if (text.length == 3 &&
          text.startsWith('\x1b[') &&
          'ABCD'.contains(text[2])) {
        final n = 1 + (shift ? 1 : 0) + (alt ? 2 : 0) + (ctrl ? 4 : 0);
        text = '\x1b[1;$n${text[2]}';
      } else if (text.length == 1) {
        if (shift) text = _shifted(text);
        if (ctrl) {
          final code = text.codeUnitAt(0);
          if (code >= 64 && code <= 95 ||
              code >= 97 && code <= 122 ||
              code == 32) {
            text = String.fromCharCode(code & 31);
          } else if (code == 63) {
            text = '\x7f';
          }
        }
        // Traditional terminal Meta is an Escape prefix, including on Apple.
        if (alt) text = '\x1b$text';
      }
    }
    super.textInput(text);
  }

  static String _shifted(String key) {
    if (key == '\r') return '\n';
    if (key == '\t') return '\x1b[Z';
    const plain = "`1234567890-=[]\\;',./";
    const shifted = "~!@#\$%^&*()_+{}|:\"<>?";
    final i = plain.indexOf(key);
    if (i >= 0) return shifted[i];
    return key.toUpperCase();
  }
}
