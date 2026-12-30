import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'catalog.dart';
import 'progress.dart';

/// Stable target for controls whose displayed label changes with state.
class GuideAnchor extends StatelessWidget {
  const GuideAnchor(this.label, this.child, {super.key});
  final String label;
  final Widget child;
  @override
  Widget build(BuildContext context) => child;
}

Future<void> spotlight(
  BuildContext source,
  GuideBook book,
  Guide guide, {
  List<Lesson>? lessons,
  Future<void> Function(Lesson)? prepare,
  void Function(String)? navigate,
  int? from,
  bool detail = false,
}) async {
  await book.load();
  if (!source.mounted) return;
  final items = lessons ?? tours[guide]!;
  final index = from ?? (detail ? 0 : book.step(guide));
  await showGeneralDialog<void>(
    context: source,
    barrierColor: Colors.transparent,
    transitionDuration: Duration.zero,
    pageBuilder: (_, a, b) => _Spotlight(
      source,
      book,
      guide,
      items,
      index.clamp(0, items.length - 1),
      prepare,
      navigate,
      detail,
    ),
  );
}

class _Spotlight extends StatefulWidget {
  const _Spotlight(
    this.source,
    this.book,
    this.guide,
    this.steps,
    this.start,
    this.prepare,
    this.navigate,
    this.detail,
  );
  final BuildContext source;
  final GuideBook book;
  final Guide guide;
  final List<Lesson> steps;
  final int start;
  final Future<void> Function(Lesson)? prepare;
  final void Function(String)? navigate;
  final bool detail;
  @override
  State<_Spotlight> createState() => _SpotlightState();
}

class _SpotlightState extends State<_Spotlight> with WidgetsBindingObserver {
  late int index = widget.start;
  Lesson get lesson => widget.steps[index];
  Rect? hole;
  bool locating = true;
  int ticket = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) locate();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) locate();
    });
  }

  Element? target() {
    if (!widget.source.mounted) return null;
    Element? found;
    void visit(Element e) {
      if (found != null) return;
      final w = e.widget;
      if (w is Offstage && w.offstage) return;
      if (w is Visibility && !w.visible) return;
      final name = switch (w) {
        GuideAnchor() => w.label,
        Tooltip() => w.message,
        Tab() => w.text,
        Text() => w.data,
        IconButton() => w.tooltip,
        _ => null,
      };
      if (name == lesson.target &&
          (widget.guide != Guide.discover || !lesson.tap || w is GuideAnchor)) {
        final box = e.findRenderObject();
        if (box is RenderBox &&
            box.attached &&
            box.hasSize &&
            !box.size.isEmpty) {
          found = e;
          return;
        }
      }
      e.visitChildren(visit);
    }

    widget.source.visitChildElements(visit);
    return found;
  }

  Future<void> locate() async {
    final id = ++ticket;
    if (!widget.detail) widget.book.save(widget.guide, 'progress/$index');
    await widget.prepare?.call(lesson);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || id != ticket) return;
    final element = target();
    if (element != null) {
      await Scrollable.ensureVisible(
        element,
        alignment: .45,
        duration: Duration.zero,
      );
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted || id != ticket) return;
    final box = target()?.findRenderObject();
    Rect? rect;
    if (box is RenderBox && box.hasSize && box.attached) {
      final frame = Offset.zero & MediaQuery.sizeOf(context);
      final r = (box.localToGlobal(Offset.zero) & box.size)
          .inflate(6)
          .intersect(frame.deflate(3));
      if (r.isFinite &&
          r.width > 8 &&
          r.height > 8 &&
          r.height < frame.height * .52) {
        rect = r;
      }
    }
    setState(() {
      hole = rect;
      locating = false;
    });
  }

  void go(int n) {
    if (locating) return;
    if (n == widget.steps.length) {
      exit('done');
      return;
    }
    if (n < 0) return;
    setState(() {
      index = n;
      hole = null;
      locating = true;
    });
    locate();
  }

  void advance() {
    if (locating) return;
    if (lesson.tap && hole != null) widget.navigate?.call(lesson.target);
    go(index + 1);
  }

  void exit(String reason) {
    if (!widget.detail) {
      if (reason == 'later') {
        widget.book.later(widget.guide, index);
      } else if (reason != 'pause') {
        widget.book.save(widget.guide, reason);
      }
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final m = MediaQuery.of(context), size = m.size;
    final bounds = Rect.fromLTRB(
      m.padding.left + 10,
      m.padding.top + 10,
      size.width - m.padding.right - 10,
      size.height - m.padding.bottom - 10,
    );
    final r = hole;
    var area = bounds;
    if (r != null) {
      final right = bounds.right - r.right, left = r.left - bounds.left;
      if (math.max(right, left) > 360 && size.width > 670) {
        area = right >= left
            ? Rect.fromLTRB(
                r.right + 16,
                bounds.top,
                bounds.right,
                bounds.bottom,
              )
            : Rect.fromLTRB(
                bounds.left,
                bounds.top,
                r.left - 16,
                bounds.bottom,
              );
      } else {
        area = r.center.dy < bounds.center.dy
            ? Rect.fromLTRB(
                bounds.left,
                r.bottom + 12,
                bounds.right,
                bounds.bottom,
              )
            : Rect.fromLTRB(bounds.left, bounds.top, bounds.right, r.top - 12);
      }
    }
    final scheme = Theme.of(context).colorScheme;
    final active = lesson.tap && widget.navigate != null;
    final last = index + 1 == widget.steps.length;
    final card = Material(
      color: scheme.surface,
      elevation: 10,
      borderRadius: BorderRadius.circular(20),
      child: SingleChildScrollView(
        key: ValueKey(index),
        padding: const EdgeInsets.fromLTRB(18, 10, 14, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${index + 1} of ${widget.steps.length}',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'End tour',
                  onPressed: () => exit('pause'),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            LinearProgressIndicator(
              value: (index + 1) / widget.steps.length,
              borderRadius: BorderRadius.circular(6),
            ),
            const SizedBox(height: 14),
            if (r == null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(widget.guide.icon),
                    const SizedBox(width: 10),
                    Expanded(child: Text('Example · ${lesson.target}')),
                  ],
                ),
              ),
            Semantics(
              liveRegion: true,
              header: true,
              child: Text(
                lesson.title,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 6),
            Text(lesson.body, style: const TextStyle(height: 1.4)),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 6,
              children: [
                PopupMenuButton<String>(
                  tooltip: 'Tour options',
                  icon: const Icon(Icons.more_horiz),
                  onSelected: exit,
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'pause',
                      child: Text('End tour'),
                    ),
                    if (!widget.detail) ...[
                      const PopupMenuItem(
                        value: 'later',
                        child: Text('Remind me later'),
                      ),
                      const PopupMenuItem(
                        value: 'dismissed',
                        child: Text("Don't show again"),
                      ),
                    ],
                  ],
                ),
                if (index > 0)
                  OutlinedButton(
                    onPressed: () => go(index - 1),
                    child: const Text('Back'),
                  ),
                FilledButton(
                  autofocus: true,
                  onPressed: advance,
                  child: Text(last ? 'Finish' : 'Next'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): advance,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            go(index - 1),
        const SingleActivator(LogicalKeyboardKey.escape): () => exit('pause'),
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(painter: _Shade(r)),
          if (!locating && r != null)
            Positioned.fromRect(
              rect: r,
              child: Semantics(
                label: lesson.target,
                button: active,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: active ? advance : null,
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(index),
                    tween: Tween(begin: 1.13, end: 1),
                    duration: m.disableAnimations
                        ? Duration.zero
                        : const Duration(milliseconds: 330),
                    builder: (_, scale, child) =>
                        Transform.scale(scale: scale, child: child),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: const Color(0xff47efce),
                          width: 3,
                        ),
                        borderRadius: BorderRadius.circular(_radius(r)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (!locating)
            Positioned.fromRect(
              rect: area,
              child: Align(
                alignment: r == null || area.height == bounds.height
                    ? Alignment.center
                    : r.center.dy < bounds.center.dy
                    ? Alignment.topCenter
                    : Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 390),
                  child: card,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

double _radius(Rect rect) =>
    rect.width <= rect.height * 1.25 ? rect.shortestSide / 2 : 12;

class _Shade extends CustomPainter {
  const _Shade(this.hole);
  final Rect? hole;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    if (hole case final r?) {
      path.addRRect(RRect.fromRectAndRadius(r, Radius.circular(_radius(r))));
    }
    canvas.drawPath(path, Paint()..color = const Color(0xB0000B1C));
  }

  @override
  bool shouldRepaint(_Shade old) => hole != old.hole;
}
