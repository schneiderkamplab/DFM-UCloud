import 'package:flutter/foundation.dart';
import 'package:xterm/xterm.dart';

/// Consume the modifier on user input only. Terminal protocol replies bypass it.
class ShellTerminal extends Terminal {
  ShellTerminal() : super(maxLines: 5000);
  final ctrl = ValueNotifier(false);

  @override
  bool keyInput(
    TerminalKey key, {
    bool shift = false,
    bool alt = false,
    bool ctrl = false,
  }) {
    if (this.ctrl.value) {
      if (key.index >= TerminalKey.keyA.index &&
          key.index <= TerminalKey.keyZ.index) {
        textInput(String.fromCharCode(65 + key.index - TerminalKey.keyA.index));
        return true;
      }
      if (super.keyInput(key, shift: shift, alt: alt, ctrl: true)) {
        this.ctrl.value = false;
        return true;
      }
      return false;
    }
    return super.keyInput(key, shift: shift, alt: alt, ctrl: ctrl);
  }

  @override
  void textInput(String text) {
    if (ctrl.value && text.isNotEmpty) {
      ctrl.value = false;
      final code = text.codeUnitAt(0);
      if (text.length == 1) {
        if (code >= 64 && code <= 95 ||
            code >= 97 && code <= 122 ||
            code == 32) {
          text = String.fromCharCode(code & 31);
        } else if (code == 63) {
          text = '\x7f';
        }
      } else if (const [
        '\x1b[A',
        '\x1b[B',
        '\x1b[C',
        '\x1b[D',
      ].contains(text)) {
        text = '\x1b[1;5${text[2]}';
      }
    }
    super.textInput(text);
  }
}
