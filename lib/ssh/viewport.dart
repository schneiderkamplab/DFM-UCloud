import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

import 'keyboard.dart';

bool get isDesktopShell =>
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.linux ||
    defaultTargetPlatform == TargetPlatform.windows;

/// The keyboard and pinch transform only change the visible rectangle.
/// A larger display can request more cells than the user-configured floor.
class TerminalViewport extends StatefulWidget {
  const TerminalViewport(
    this.terminal, {
    this.initialZoom = 1,
    this.onZoom,
    required this.minCols,
    required this.minRows,
    required this.resize,
    super.key,
  });
  final double initialZoom;
  final ValueChanged<double>? onZoom;
  final Terminal terminal;
  final int minCols, minRows;
  final void Function(int, int) resize;
  @override
  State<TerminalViewport> createState() => _TerminalViewportState();
}

class _TerminalViewportState extends State<TerminalViewport> {
  final view = GlobalKey<TerminalViewState>();
  final focus = FocusNode();
  final history = ScrollController();
  static const style = TerminalStyle(fontSize: 15);
  late double zoom = widget.initialZoom.clamp(.65, 4.0);
  double initial = 1;
  Offset offset = Offset.zero;
  Size? requested;
  late final Size cell = _measure();

  Size _measure() {
    final painter = TextPainter(
      text: TextSpan(text: 'mmmmmmmmmm', style: style.toTextStyle()),
      textDirection: TextDirection.ltr,
    )..layout();
    final size = Size(painter.width / 10, painter.height);
    painter.dispose();
    return size;
  }

  @override
  void dispose() {
    focus.dispose();
    history.dispose();
    super.dispose();
  }

  Offset clamp(Offset p, Size viewport, Size grid) => Offset(
    p.dx.clamp(math.min(0.0, viewport.width - grid.width * zoom), 0.0),
    p.dy.clamp(math.min(0.0, viewport.height - grid.height * zoom), 0.0),
  );

  void revealCursor(Size viewport, Size grid) {
    final buffer = widget.terminal.buffer;
    if (history.hasClients) history.jumpTo(history.position.maxScrollExtent);
    setState(() {
      offset = clamp(
        Offset(
          viewport.width * .45 - buffer.cursorX * cell.width * zoom,
          viewport.height * .65 - buffer.cursorY * cell.height * zoom,
        ),
        viewport,
        grid,
      );
    });
  }

  void wheel(PointerSignalEvent event, Size viewport, Size grid) {
    if (event is! PointerScrollEvent) return;
    final keyboard = HardwareKeyboard.instance;
    final delta = event.scrollDelta;
    final scale = keyboard.isControlPressed;
    initial = zoom;
    pan(
      ScaleUpdateDetails(
        localFocalPoint: event.localPosition,
        focalPointDelta: scale
            ? Offset.zero
            : keyboard.isShiftPressed
            ? Offset(-delta.dy, 0)
            : -delta,
        scale: scale ? math.pow(1.1, -delta.dy.sign).toDouble() : 1,
        pointerCount: 1,
      ),
      viewport,
      grid,
    );
  }

  void pan(ScaleUpdateDetails event, Size viewport, Size grid) {
    final next = (initial * event.scale).clamp(.65, 4.0);
    final point = event.localFocalPoint;
    final delta = event.focalPointDelta;
    final desired = point - (point - delta - offset) * (next / zoom);
    if (next != zoom) widget.onZoom?.call(next);
    setState(() {
      zoom = next;
      offset = clamp(desired, viewport, grid);
    });
    if (event.pointerCount == 1 && history.hasClients) {
      final overflow = desired.dy - offset.dy;
      final p = history.position;
      if (overflow != 0) {
        history.jumpTo(
          (p.pixels - overflow / zoom).clamp(
            p.minScrollExtent,
            p.maxScrollExtent,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final viewport = c.biggest;
      final width = math.max(
        widget.minCols,
        (viewport.width / cell.width).floor(),
      );
      final height = math.max(
        widget.minRows,
        ((viewport.height +
                    MediaQueryData.fromView(View.of(context))
                        .viewInsets
                        .bottom) /
                cell.height)
            .floor(),
      );
      final size = Size(width.toDouble(), height.toDouble());
      if (requested != size) {
        requested = size;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && requested == size) widget.resize(width, height);
        });
      }
      final grid = Size(
        widget.terminal.viewWidth * cell.width + .1,
        widget.terminal.viewHeight * cell.height + .1,
      );
      offset = clamp(offset, viewport, grid);
      return Listener(
        onPointerSignal: (event) => wheel(event, viewport, grid),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (isDesktopShell) {
              focus.requestFocus();
            } else {
              view.currentState?.requestKeyboard();
            }
          },
          onLongPress: () => revealCursor(viewport, grid),
          onDoubleTap: () => setState(() {
            widget.onZoom?.call(1);
            zoom = 1;
            offset = Offset.zero;
          }),
          onScaleStart: (_) => initial = zoom,
          onScaleUpdate: (event) => pan(event, viewport, grid),
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: grid.width,
              maxWidth: grid.width,
              minHeight: grid.height,
              maxHeight: grid.height,
              child: Transform.translate(
                offset: offset,
                child: Transform.scale(
                  scale: zoom,
                  alignment: Alignment.topLeft,
                  child: IgnorePointer(
                    child: TerminalView(
                      widget.terminal,
                      key: view,
                      focusNode: focus,
                      autofocus: isDesktopShell,
                      hardwareKeyboardOnly: isDesktopShell,
                      autoResize: false,
                      textStyle: style,
                      textScaler: TextScaler.noScaling,
                      scrollController: history,
                      deleteDetection: true,
                      simulateScroll: false,
                      alwaysShowCursor: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class KeyBar extends StatelessWidget {
  final ShellTerminal terminal;
  const KeyBar(this.terminal, {super.key});
  static const keys = {
    'Enter': '\r',
    'Esc': '\x1b',
    'Tab': '\t',
    '←': '\x1b[D',
    '↑': '\x1b[A',
    '↓': '\x1b[B',
    '→': '\x1b[C',
  };
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 44,
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        IconButton(
          tooltip: 'Hide keyboard',
          onPressed: () => FocusManager.instance.primaryFocus?.unfocus(),
          icon: const Icon(Icons.keyboard_hide),
        ),
        for (final key in ShellModifier.values)
          ValueListenableBuilder<Set<ShellModifier>>(
            valueListenable: terminal.modifiers,
            builder: (_, selected, _) {
              final active = selected.contains(key);
              final label = switch (key) {
                ShellModifier.shift => 'Shift',
                ShellModifier.ctrl => 'Ctrl',
                ShellModifier.meta => 'Meta',
              };
              return Semantics(
                selected: active,
                hint: key == ShellModifier.meta
                    ? 'Option or Alt · Terminal Meta modifier'
                    : null,
                child: TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    backgroundColor: active
                        ? Theme.of(context).colorScheme.primary
                        : null,
                    foregroundColor: active
                        ? Theme.of(context).colorScheme.onPrimary
                        : null,
                  ),
                  onPressed: () => terminal.toggle(key),
                  child: Text(label),
                ),
              );
            },
          ),
        for (final e in keys.entries)
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 40),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: () => terminal.textInput(e.value),
            child: Text(e.key),
          ),
      ],
    ),
  );
}
