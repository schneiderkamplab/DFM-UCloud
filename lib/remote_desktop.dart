part of 'main.dart';

class ProviderDesktop extends StatefulWidget {
  final Json response;
  final String job;
  final int rank;
  final bool Function() active;
  final Future<InteractiveWire> Function(Uri) connect;
  const ProviderDesktop(
    this.response,
    this.job,
    this.rank,
    this.active, {
    super.key,
    this.connect = connectInteractive,
  });
  @override
  State<ProviderDesktop> createState() => _DesktopState();
}

class _DesktopState extends State<ProviderDesktop> {
  RemoteFrame? remote;
  ui.Image? image;
  String? failure;
  final focus = FocusNode();
  final held = <PhysicalKeyboardKey, int>{};
  bool pan = false;
  static final special = {
    LogicalKeyboardKey.enter: 0xff0d,
    LogicalKeyboardKey.numpadEnter: 0xff0d,
    LogicalKeyboardKey.tab: 0xff09,
    LogicalKeyboardKey.escape: 0xff1b,
    LogicalKeyboardKey.backspace: 0xff08,
    LogicalKeyboardKey.delete: 0xffff,
    LogicalKeyboardKey.controlLeft: 0xffe3,
    LogicalKeyboardKey.controlRight: 0xffe4,
    LogicalKeyboardKey.shiftLeft: 0xffe1,
    LogicalKeyboardKey.shiftRight: 0xffe2,
    LogicalKeyboardKey.altLeft: 0xffe9,
    LogicalKeyboardKey.altRight: 0xffea,
    LogicalKeyboardKey.arrowLeft: 0xff51,
    LogicalKeyboardKey.arrowRight: 0xff53,
    LogicalKeyboardKey.arrowUp: 0xff52,
    LogicalKeyboardKey.arrowDown: 0xff54,
    LogicalKeyboardKey.home: 0xff50,
    LogicalKeyboardKey.end: 0xff57,
    LogicalKeyboardKey.pageUp: 0xff55,
    LogicalKeyboardKey.pageDown: 0xff56,
  };
  @override
  void initState() {
    super.initState();
    connect();
  }

  void fail() {
    remote?.close();
    if (mounted && failure == null) {
      setState(
        () => failure = 'Remote desktop disconnected. Check the provider and reopen the connection.',
      );
    }
  }

  Future<void> connect() async {
    try {
      final uri = desktopAddress(widget.response, widget.job, widget.rank);
      final wire = await widget.connect(uri);
      if (!mounted || !widget.active()) {
        wire.close();
        return;
      }
      final client = remote = RemoteFrame(wire);
      await client
          .initialize(widget.response['session']['password'])
          .timeout(const Duration(seconds: 25));
      while (mounted && widget.active() && failure == null) {
        await client.next(initial: image == null);
        if (!mounted || failure != null) return;
        final done = Completer<ui.Image>();
        ui.decodeImageFromPixels(
          client.pixels,
          client.width,
          client.height,
          ui.PixelFormat.rgba8888,
          done.complete,
        );
        final picture = await done.future;
        if (!mounted || failure != null) {
          picture.dispose();
          return;
        }
        image?.dispose();
        setState(() => image = picture);
      }
    } catch (_) {
      fail();
    }
  }

  void send(Future<void> Function(RemoteFrame) action) {
    final r = remote;
    if (r != null &&
        mounted &&
        widget.active() &&
        image != null &&
        failure == null) {
      action(r).catchError((_) => fail());
    }
  }

  int symbol(int code) => code < 256 ? code : code | 0x1000000;
  KeyEventResult key(FocusNode _, KeyEvent e) {
    int? code = special[e.logicalKey] ?? held[e.physicalKey];
    if (code == null && e.character?.runes.length == 1) {
      code = symbol(e.character!.runes.first);
    }
    if (code == null) return KeyEventResult.ignored;
    final value = code, down = e is! KeyUpEvent;
    if (down) {
      held[e.physicalKey] = value;
    } else {
      held.remove(e.physicalKey);
    }
    send((c) => c.key(value, down));
    return KeyEventResult.handled;
  }

  void releaseKeys() {
    for (final value in held.values) {
      send((c) => c.key(value, false));
    }
    held.clear();
  }

  void pointer(Offset p, int mask) {
    if (pan) return;
    focus.requestFocus();
    send((c) => c.pointer(p.dx.floor(), p.dy.floor(), mask));
  }

  @override
  void dispose() {
    remote?.close();
    image?.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (failure != null) return Center(child: Text(failure!));
    if (image == null) return const Center(child: CircularProgressIndicator());
    return Column(
      children: [
        Expanded(
          child: Focus(
            focusNode: focus,
            autofocus: true,
            onKeyEvent: key,
            onFocusChange: (v) {
              if (!v) releaseKeys();
            },
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 10,
              panEnabled: pan,
              scaleEnabled: pan,
              child: FittedBox(
                fit: BoxFit.contain,
                child: Listener(
                  onPointerDown: (e) =>
                      pointer(e.localPosition, e.buttons == 2 ? 4 : 1),
                  onPointerMove: (e) =>
                      pointer(e.localPosition, e.buttons == 2 ? 4 : 1),
                  onPointerUp: (e) => pointer(e.localPosition, 0),
                  onPointerCancel: (e) => pointer(e.localPosition, 0),
                  onPointerHover: (e) => pointer(e.localPosition, 0),
                  onPointerSignal: (e) {
                    if (e is PointerScrollEvent) {
                      pointer(e.localPosition, e.scrollDelta.dy < 0 ? 8 : 16);
                      pointer(e.localPosition, 0);
                    }
                  },
                  child: RawImage(image: image),
                ),
              ),
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              FilterChip(
                label: const Text('Pan and zoom'),
                selected: pan,
                onSelected: (v) => setState(() => pan = v),
              ),
              TextButton.icon(
                icon: const Icon(Icons.keyboard),
                label: const Text('Type text'),
                onPressed: () async {
                  final value = await _input(
                    context,
                    'Send text to desktop',
                    'Text',
                    action: 'Send',
                  );
                  if (value == null || !mounted) return;
                  for (final rune in value.runes) {
                    send((c) => c.key(symbol(rune), true));
                    send((c) => c.key(symbol(rune), false));
                  }
                },
              ),
              for (final e in {
                'Enter': 0xff0d,
                'Tab': 0xff09,
                'Escape': 0xff1b,
                'Backspace': 0xff08,
              }.entries)
                TextButton(
                  onPressed: () {
                    send((c) => c.key(e.value, true));
                    send((c) => c.key(e.value, false));
                  },
                  child: Text(e.key),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
