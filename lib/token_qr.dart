import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr/qr.dart';

import 'cloud.dart';
import 'ssh/frames.dart';

Future<void> showTokenQr(BuildContext context, WorkspaceToken token) =>
    showTransferQr(context, WorkspaceTransfer([token]));

Future<void> showTransferQr(BuildContext context, WorkspaceTransfer transfer) =>
    showDialog<void>(context: context, builder: (_) => _Reveal(transfer));

class _Reveal extends StatefulWidget {
  const _Reveal(this.token);
  final WorkspaceTransfer token;
  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> {
  QrImage? image;
  Timer? timer;
  late final AppLifecycleListener lifecycle;

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onInactive: hide, onHide: hide);
  }

  void hide() {
    timer?.cancel();
    if (image != null) setState(() => image = null);
  }

  void reveal() {
    final remaining = widget.token.expires.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      setState(() {});
      return;
    }
    setState(() => image = widget.token.transferQr());
    const limit = Duration(minutes: 1);
    timer = Timer(remaining < limit ? remaining : limit, hide);
  }

  @override
  void dispose() {
    timer?.cancel();
    lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final expired = !widget.token.expires.isAfter(DateTime.now());
    return AlertDialog(
      scrollable: true,
      title: Text(widget.token.title),
      content: SizedBox(
        width: widget.token.tokens.length > 1
            ? (MediaQuery.sizeOf(context).height - 270).clamp(240.0, 540.0)
            : 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (expired)
              const Text('This token has expired.')
            else if (image case final qr?) ...[
              AspectRatio(
                aspectRatio: 1,
                child: CustomPaint(painter: QrPainter(qr)),
              ),
              const SizedBox(height: 12),
              const Text(
                'Select Scan a transfer code on your other device. Hides within 60 seconds. Copies remain valid until expiry or revocation.',
              ),
            ] else
              const Text(
                'This QR code contains reusable API credentials. Anyone who scans or photographs it can use your workspace permissions. Stop screen sharing and keep the code private.',
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            hide();
            Navigator.pop(context);
          },
          child: const Text('Close'),
        ),
        if (!expired)
          FilledButton(
            onPressed: image == null ? reveal : hide,
            child: Text(image == null ? 'Reveal QR code' : 'Hide code'),
          ),
      ],
    );
  }
}

class QrPainter extends CustomPainter {
  const QrPainter(this.qr);
  final QrImage qr;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..isAntiAlias = false
      ..color = Colors.white;
    canvas.drawRect(Offset.zero & size, paint);
    paint.color = Colors.black;
    // Leave a four-module quiet zone on every side.
    final unit = size.shortestSide / (qr.moduleCount + 8);
    for (var y = 0; y < qr.moduleCount; y++) {
      for (var x = 0; x < qr.moduleCount; x++) {
        if (qr.isDark(y, x)) {
          canvas.drawRect(
            Rect.fromLTWH((x + 4) * unit, (y + 4) * unit, unit, unit),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(QrPainter oldDelegate) => oldDelegate.qr != qr;
}

Future<String?> scanTokenQr(BuildContext context) => Navigator.push<String>(
  context,
  MaterialPageRoute(builder: (_) => const _Scan()),
);

String? scannedToken(BarcodeCapture capture) => scannedCode(capture, null);

String? scannedCode(BarcodeCapture capture, String? prefix) {
  if (capture.barcodes.length != 1) return null;
  final barcode = capture.barcodes.single;
  final text = barcode.rawValue;
  if (barcode.format != BarcodeFormat.qrCode ||
      text == null ||
      (prefix == null
          ? WorkspaceTransfer.decode(text) == null
          : !(text.startsWith(prefix) ||
                    (prefix == SshFrames.box &&
                        text.startsWith(SshFrames.prefix))) ||
                text.length > 2000)) {
    return null;
  }
  return text;
}

Future<String?> scanSshQr(BuildContext context, String prefix, String title) =>
    Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => _Scan(prefix: prefix, title: title),
      ),
    );

class _Scan extends StatefulWidget {
  final String? prefix;
  final String title;
  const _Scan({this.prefix, this.title = 'Scan token QR code'});
  @override
  State<_Scan> createState() => _ScanState();
}

class _ScanState extends State<_Scan> {
  bool invalid = false;
  bool get receiving => widget.prefix == SshFrames.box;
  bool get camera => Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  Future<void> paste() async {
    final value = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (value != null &&
        value.length <= (receiving ? 11018 : 100) &&
        value.startsWith(widget.prefix!)) {
      Navigator.pop(context, value);
    } else {
      setState(() => invalid = true);
    }
  }

  final frames = SshFrames();
  void detect(BarcodeCapture capture) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final token = scannedCode(capture, widget.prefix);
    if (token != null) {
      if (widget.prefix == SshFrames.box) {
        try {
          final complete = frames.add(token);
          if (complete == null) {
            setState(() => invalid = false);
            return;
          }
          Navigator.pop(context, complete);
        } on FormatException {
          setState(() => invalid = true);
        }
      } else {
        Navigator.pop(context, token);
      }
    } else if (!invalid) {
      setState(() => invalid = true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: !camera && widget.prefix != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        receiving
                            ? 'Copy the full encrypted transfer on the sender and paste it here.'
                            : 'Choose Receive SSH key on the other device. Copy its public pairing code and paste it here.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : MobileScanner(
                    onDetect: detect,
                    errorBuilder: (_, _) => const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Camera unavailable. Check camera access in Settings or return to the previous screen.',
                        ),
                      ),
                    ),
                  ),
          ),
          if (widget.prefix != null)
            TextButton.icon(
              icon: const Icon(Icons.content_paste),
              onPressed: paste,
              label: Text(
                receiving ? 'Paste encrypted transfer' : 'Paste pairing code',
              ),
            ),
          if (frames.total > 0) ...[
            LinearProgressIndicator(value: frames.received / frames.total),
            Text('Scanned ${frames.received} of ${frames.total} frames'),
            TextButton(
              onPressed: () => setState(() {
                frames.reset();
                invalid = false;
              }),
              child: const Text('Restart scan'),
            ),
          ],
          if (camera || invalid || widget.prefix == null)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                invalid
                    ? 'Invalid code. Check both versions and use one matching transfer code.'
                    : widget.prefix == SshFrames.box
                    ? 'Scan the sender’s animation. Missing frames repeat. Verify the fingerprint before saving.'
                    : widget.prefix != null
                    ? 'Scan only the matching SSH code on your own device.'
                    : 'Scan only a code you revealed on your own device. Verification starts automatically after scanning.',
              ),
            ),
        ],
      ),
    ),
  );
}
