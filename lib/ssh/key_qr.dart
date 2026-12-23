import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

import '../apple_transport.dart';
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
  final call = AppleCall();
  try {
    final pair = await call.send('pairKey', {}) as String;
    if (!context.mounted) return null;
    final next = await showDialog<bool>(
      context: context,
      builder: (_) => _Qr(
        pair,
        'Pair with your Mac',
        'On your Mac, scan this code and compare the pairing ID before sending.\n\nPairing ID  ${pairingId(pair)}',
        'Scan encrypted key',
      ),
    );
    if (next != true || !context.mounted) return null;
    final box = await scanSshQr(
      context,
      SshFrames.box,
      'Scan encrypted SSH key',
    );
    if (box == null) return null;
    final pem = await call.send('openKey', {'box': box}) as String?;
    if (pem == null) {
      throw Problem('Transfer expired or code did not match. Pair again.');
    }
    return pem;
  } finally {
    call.close();
  }
}

Future<void> sendKey(BuildContext context, String pem, DeviceKey key) async {
  if (utf8.encode(pem).length > 8192) {
    throw Problem('Key exceeds the 8 KiB encrypted QR size limit.');
  }
  final pair = await scanSshQr(
    context,
    'DFM-SSH-PAIR-1:',
    'Scan iPhone pairing code',
  );
  if (pair == null || !context.mounted) return;
  if (!await reviewKey(
        context,
        'Check the pairing ID',
        '${pairingId(pair)}\n\nOnly continue if this matches your iPhone. The phone will receive a copy of this private key and can use it wherever it is authorized.\n\n${key.fingerprint}',
        'Show encrypted QR',
      ) ||
      !context.mounted) {
    return;
  }
  final box = await keyOperation('sealKey', {'pem': pem, 'pair': pair});
  if (box == null) throw Problem('Invalid pairing code. Pair again.');
  if (context.mounted) {
    await showDialog<bool>(
      context: context,
      builder: (_) => _Qr(
        box,
        'Scan with your iPhone',
        'Keep the camera on the code until complete. Compare this fingerprint before saving.\n\n${key.fingerprint}',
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
  Timer? animation;
  late final Timer timer;
  late final AppLifecycleListener life;
  @override
  void initState() {
    super.initState();
    if (images.length > 1) {
      animation = Timer.periodic(
        const Duration(milliseconds: 650),
        (_) => setState(() => frame = (frame + 1) % images.length),
      );
    }
    timer = Timer(const Duration(seconds: 90), dismiss);
    life = AppLifecycleListener(onInactive: dismiss, onHide: dismiss);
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
    title: Text(widget.title),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: CustomPaint(painter: QrPainter(images[frame])),
          ),
          if (images.length > 1)
            Text(
              'Frame ${frame + 1} of ${images.length} · repeats automatically',
            ),
          Text(widget.detail),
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
