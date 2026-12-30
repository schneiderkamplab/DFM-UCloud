import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

import 'package:flutter/services.dart';

import 'transfer.dart';
import '../cloud.dart';
import '../token_qr.dart';
import 'identities.dart';
import 'frames.dart';

String pairingId(String request) =>
    sha256.convert(utf8.encode(request)).toString().substring(0, 12);

Future<bool> reviewKey(
  BuildContext context,
  String title,
  String detail,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(action),
          ),
        ],
      ),
    ) ==
    true;

Future<String?> receiveKey(BuildContext context) async {
  final receiver = await TransferReceiver.create();
  try {
    final pair = await receiver.pairing();
    if (!context.mounted) return null;
    final next = await showDialog<bool>(
      context: context,
      builder: (_) => _Qr(
        pair,
        'Pair with another device',
        'On the sender, scan or paste this public code. Compare the pairing ID on both devices.\n\nPairing ID  ${pairingId(pair)}',
        'Receive encrypted key',
      ),
    );
    if (next != true || !context.mounted) return null;
    final box = await scanSshQr(
      context,
      SshFrames.box,
      'Receive encrypted key',
    );
    if (box == null) return null;
    try {
      return await receiver.open(box);
    } catch (_) {
      throw Problem('Transfer expired or code did not match. Pair again.');
    }
  } finally {
    receiver.close();
  }
}

Future<void> sendKey(
  BuildContext context,
  DeviceKey key,
  Future<String?> Function() authorizedKey,
) async {
  final pair = await scanSshQr(context, pairingFamily, 'Pair with receiver');
  if (pair == null || !context.mounted) return;
  try {
    pairingBytes(pair);
  } on FormatException {
    throw Problem('Invalid pairing code. Pair again.');
  }
  if (!await reviewKey(
        context,
        'Check the pairing ID',
        '${pairingId(pair)}\n\nCheck this ID directly on the receiving device. Only continue if it matches. Sending a copy of the private key grants the receiver the same SSH access.\n\n${key.fingerprint}',
        'Send encrypted key',
      ) ||
      !context.mounted) {
    return;
  }
  final pem = await authorizedKey();
  if (pem == null || !context.mounted) return;
  if (utf8.encode(pem).length > 8192) {
    throw Problem('Key exceeds the 8 KiB encrypted QR size limit.');
  }
  final String box;
  try {
    box = await sealTransfer(pem, pair);
  } catch (_) {
    throw Problem('Invalid pairing or unsupported key. Pair again.');
  }
  if (context.mounted) {
    await showDialog<bool>(
      context: context,
      builder: (_) => _Qr(
        box,
        'Encrypted SSH key',
        'Scan on the receiving device or paste the encrypted transfer there. Compare this fingerprint before saving.\n\n${key.fingerprint}',
        'Done',
      ),
    );
  }
}

class _Qr extends StatefulWidget {
  const _Qr(this.value, this.title, this.detail, this.action);
  final String value, title, detail, action;
  @override
  State<_Qr> createState() => _QrState();
}

class _QrState extends State<_Qr> {
  late final images = SshFrames.split(widget.value)
      .map(
        (text) => QrImage(
          QrCode.fromData(data: text, errorCorrectLevel: QrErrorCorrectLevel.M),
        ),
      )
      .toList();
  int frame = 0;
  bool copied = false;
  bool get pairing => widget.value.startsWith(pairingPrefix);
  int delay = 650;
  void animate(int ms) {
    animation?.cancel();
    delay = ms;
    if (ms > 0) {
      animation = Timer.periodic(Duration(milliseconds: ms), (_) => step(1));
    }
  }

  void step(int by) => setState(() => frame = (frame + by) % images.length);
  Timer? animation;
  late final Timer timer;
  late final AppLifecycleListener life;
  @override
  void initState() {
    super.initState();
    if (images.length > 1) animate(delay);
    timer = Timer(const Duration(seconds: 150), dismiss);
    life = AppLifecycleListener(onInactive: hide, onHide: hide);
  }

  void hide() {
    // Allow switching apps to pass the public pairing string. No private
    // material is displayed. The receiving session still expires.
    if (!pairing) dismiss();
  }

  void dismiss() {
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context, false);
    }
  }

  @override
  void dispose() {
    animation?.cancel();
    timer.cancel();
    life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    insetPadding: const EdgeInsets.all(12),
    contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
    title: Text(widget.title),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            pairing ? 'Receiver · 1 of 2' : 'Sender · 2 of 2',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          Text(
            pairing
                ? 'Let the sender scan this code. Then scan their encrypted key here.'
                : 'Keep this open until the receiver confirms the key.',
          ),
          const SizedBox(height: 10),
          AspectRatio(
            aspectRatio: 1,
            child: CustomPaint(painter: QrPainter(images[frame])),
          ),
          if (images.length > 1) ...[
            LinearProgressIndicator(value: (frame + 1) / images.length),
            Text('Showing frame ${frame + 1} of ${images.length}'),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Previous frame',
                  onPressed: () {
                    animate(0);
                    step(-1);
                  },
                  icon: const Icon(Icons.skip_previous),
                ),
                IconButton(
                  tooltip: delay == 0 ? 'Play' : 'Pause',
                  onPressed: () =>
                      setState(() => animate(delay == 0 ? 650 : 0)),
                  icon: Icon(delay == 0 ? Icons.play_arrow : Icons.pause),
                ),
                IconButton(
                  tooltip: 'Next frame',
                  onPressed: () {
                    animate(0);
                    step(1);
                  },
                  icon: const Icon(Icons.skip_next),
                ),
                TextButton(
                  onPressed: () =>
                      setState(() => animate(delay == 1300 ? 650 : 1300)),
                  child: Text(delay == 1300 ? 'Normal' : 'Slow'),
                ),
              ],
            ),
          ],
          TextButton.icon(
            icon: const Icon(Icons.copy),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: widget.value));
              if (mounted) setState(() => copied = true);
            },
            label: Text(
              copied
                  ? 'Copied'
                  : pairing
                  ? 'Copy pairing code'
                  : 'Copy encrypted transfer',
            ),
          ),
          SelectableText(widget.detail),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: dismiss, child: const Text('Close')),
      FilledButton(
        onPressed: () => Navigator.pop(context, true),
        child: Text(widget.action),
      ),
    ],
  );
}
