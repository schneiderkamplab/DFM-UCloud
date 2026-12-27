import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/token_qr.dart';

import 'platform_tokens_test.dart' show verify, metadata, fixture;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('SSH scanner separates pairing, encrypted keys and token codes', () {
    const pair = 'DFM-SSH-PAIR-1:', box = 'DFM-SSH-BOX-1:';
    BarcodeCapture capture(String text) => BarcodeCapture(
      barcodes: [Barcode(format: BarcodeFormat.qrCode, rawValue: text)],
    );
    expect(scannedCode(capture('${pair}fixture'), pair), '${pair}fixture');
    expect(scannedCode(capture('${box}fixture'), pair), isNull);
    expect(scannedCode(capture(fixture(42)), box), isNull);
    expect(scannedToken(capture('${box}fixture')), isNull);
    expect(scannedCode(capture(box + 'A' * 2000), box), isNull);
  });
  test('only one plain workspace QR is accepted, without opening links', () {
    final raw = fixture(42);
    Barcode qr(String s) => Barcode(format: BarcodeFormat.qrCode, rawValue: s);
    expect(scannedToken(BarcodeCapture(barcodes: [qr(raw)])), raw);
    for (final choices in <List<Barcode>>[
      [],
      [qr(raw), qr(raw)],
      [qr('https://example.invalid/$raw')],
      [qr(' $raw')],
      [qr(fixture(0))],
      [qr('invalid')],
      [Barcode(format: BarcodeFormat.code128, rawValue: raw)],
    ]) {
      expect(scannedToken(BarcodeCapture(barcodes: choices)), isNull);
    }
  });

  testWidgets(
    'QR requires explicit reveal and hides on timeout or lost focus',
    (t) async {
      final cloud = PlatformCloud()..add(await verify(42, [metadata(42, 'm')]));
      addTearDown(cloud.close);
      await t.pumpWidget(MaterialApp(home: TokenLogin(current: cloud)));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Options for Mimir'));
      await t.pumpAndSettle();
      await t.tap(find.text('Show QR code'));
      await t.pumpAndSettle();
      final reveal = find.text('Reveal QR code');
      final visible = find.text('Hide code');
      expect(visible, findsNothing);
      Future<void> show() async {
        await t.tap(reveal);
        await t.pumpAndSettle();
        expect(visible, findsOneWidget);
        expect(find.textContaining(fixture(42)), findsNothing);
      }

      await show();
      await t.pump(const Duration(seconds: 60));
      await t.pumpAndSettle();
      expect(visible, findsNothing);
      await show();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(visible, findsNothing);
      await show();
      await t.tap(visible);
      await t.pumpAndSettle();
      expect(reveal, findsOneWidget);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      expect(find.text('Mimir'), findsOneWidget);
    },
  );
}
