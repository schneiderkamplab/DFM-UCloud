import 'token_fixtures.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/connect_device.dart';
import 'package:ucloud_app/token_qr.dart';

import 'platform_tokens_test.dart' show verify, metadata, fixture;

class _Sender extends Cloud {
  _Sender() : super('') {
    user = 'alex';
  }
  int projects = 2;
  final writes = <String?>[];
  int? mismatch;
  final expirations = <int>[];
  @override
  Future<List<Json>> workspaceProjects() async => [
    for (var i = 1; i <= projects; i++)
      {
        'id': 'p$i',
        'specification': {'title': 'Project $i'},
      },
  ];
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    expect(path, 'tokens');
    expect(body!['provider'], isNull);
    expect(body['requestedPermissions'], isEmpty);
    expect(
      body['expiresAt'],
      greaterThan(DateTime.now().millisecondsSinceEpoch),
    );
    expirations.add(body['expiresAt'] as int);
    writes.add(project);
    final id = writes.length;
    return {
      'id': '$id',
      'specification': body,
      'owner': {
        'createdBy': user,
        'project': mismatch == id ? 'wrong' : project,
      },
      'status': {'token': fixture(id)},
    };
  }
}

class _Receiver extends PlatformCloud {
  String owner = 'alex';
  bool duplicate = false;
  @override
  Future<WorkspaceToken> check(String input) {
    final id = WorkspaceToken.resourceId(input)!;
    expect(input, fixture(id));
    return verify(id, [
      metadata(
        id,
        id == 1 || duplicate ? null : 'p$id',
        user: id == 1 ? 'alex' : owner,
      ),
    ]);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'Only a confirmed lifetime preset survives, with fresh workspace selection',
    (t) async {
      final api = _Sender();
      addTearDown(api.close);
      Future<void> open() async {
        await t.pumpWidget(
          MaterialApp(
            home: ConnectDevice(key: UniqueKey(), api: api, initial: null),
          ),
        );
        await t.pumpAndSettle();
      }

      await open();
      for (final label in [
        '30 days',
        '7 days',
        'Select all workspaces',
        'Review transfer',
        'Create 3 tokens',
      ]) {
        await t.tap(find.text(label).hitTestable().last);
        await t.pumpAndSettle();
      }
      await open();
      expect(find.text('7 days'), findsOneWidget);
      expect(find.text('1 of 3 selected'), findsOneWidget);
      api.user = 'other';
      await open();
      expect(find.text('30 days'), findsOneWidget);
    },
  );

  test('token dates follow local calendar days and clamp month ends', () {
    final start = DateTime(2027, 8, 31, 16);
    expect(TokenLifetime.week.expiration(start), DateTime(2027, 9, 7));
    expect(TokenLifetime.ninetyDays.expiration(start), DateTime(2027, 11, 29));
    expect(TokenLifetime.sixMonths.expiration(start), DateTime(2028, 2, 29));
    expect(
      TokenLifetime.year.expiration(DateTime(2028, 2, 29)),
      DateTime(2029, 2, 28),
    );
  });

  testWidgets(
    'specific expiration can be cancelled or reviewed before creation',
    (t) async {
      final api = _Sender();
      addTearDown(api.close);
      await t.pumpWidget(
        MaterialApp(home: ConnectDevice(api: api, initial: null)),
      );
      await t.pumpAndSettle();
      Future<void> tap(String text) async {
        await t.tap(find.text(text).hitTestable().last);
        await t.pumpAndSettle();
      }

      await tap('30 days');
      await tap('Specific date');
      await tap('Cancel');
      await tap('30 days');
      await tap('Specific date');
      await tap('OK');
      await tap('Review transfer');
      await tap('Create 1 token');
      expect(api.expirations, [
        DateUtils.addDaysToDate(DateTime.now(), 1).millisecondsSinceEpoch,
      ]);
    },
  );

  testWidgets('review, cancel, select all, confirm and display a single code', (
    t,
  ) async {
    final api = _Sender();
    addTearDown(api.close);
    await t.pumpWidget(
      MaterialApp(
        home: ConnectDevice(api: api, initial: 'p1'),
      ),
    );
    await t.pumpAndSettle();
    Future<void> tap(String caption) async {
      await t.ensureVisible(find.text(caption));
      await t.tap(find.text(caption));
      await t.pumpAndSettle();
    }

    expect(find.text('1 of 3 selected'), findsOneWidget);
    await tap('Select all workspaces');
    await tap('Review transfer');
    await tap('Cancel');
    expect(api.writes, isEmpty);
    await tap('Review transfer');
    await tap('Create 3 tokens');
    expect(
      api.expirations,
      List.filled(
        3,
        DateUtils.addDaysToDate(DateTime.now(), 30).millisecondsSinceEpoch,
      ),
    );
    expect(api.writes, [null, 'p1', 'p2']);
    expect(find.text('3 of 3 tokens confirmed'), findsOneWidget);
    await tap('Show transfer QR');
    await tap('Reveal QR code');
    expect(find.text('Hide code'), findsOneWidget);
    expect(find.textContaining(fixture(1)), findsNothing);
    await tap('Close');
  });
  testWidgets(
    'mismatch stops remaining requests and retains only confirmed results',
    (t) async {
      final api = _Sender()..mismatch = 2;
      addTearDown(api.close);
      await t.pumpWidget(
        MaterialApp(home: ConnectDevice(api: api, initial: null)),
      );
      await t.pumpAndSettle();
      for (final label in [
        'Select all workspaces',
        'Review transfer',
        'Create 3 tokens',
      ]) {
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }
      expect(api.writes, [null, 'p1']);
      expect(find.textContaining('Stopped at Project 1'), findsOneWidget);
      expect(find.text('1 of 3 tokens confirmed'), findsOneWidget);
      expect(find.text('Unconfirmed · Check UCloud'), findsOneWidget);
      expect(find.text('Not attempted'), findsOneWidget);
    },
  );
  testWidgets('capacity is checked before any writes', (t) async {
    final api = _Sender()..projects = 55;
    addTearDown(api.close);
    await t.pumpWidget(
      MaterialApp(home: ConnectDevice(api: api, initial: null)),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Select all workspaces'));
    await t.pumpAndSettle();
    expect(find.textContaining('up to 55'), findsOneWidget);
    await t.tap(find.text('Review transfer'));
    await t.pumpAndSettle();
    expect(find.text('Create device tokens?'), findsNothing);
    expect(api.writes, isEmpty);
  });
  test(
    'scanner accepts bundles, rejects malformed or duplicate credentials',
    () {
      final value = bundle([1, 2]);
      expect(
        scannedToken(
          BarcodeCapture(
            barcodes: [Barcode(format: BarcodeFormat.qrCode, rawValue: value)],
          ),
        ),
        value,
      );
      expect(WorkspaceTransfer.decode(value), [fixture(1), fixture(2)]);
      for (final bad in [
        bundle([1, 1]),
        bundle([0, 2]),
        bundle([1]),
        value.substring(0, value.length - 1),
        'DFMU1:!!',
        bundle(List.generate(56, (i) => i + 1)),
      ]) {
        expect(WorkspaceTransfer.decode(bad), isNull);
      }
    },
  );
  test('import is atomic across conflicting accounts and projects', () async {
    final api = _Receiver()..owner = 'other';
    addTearDown(api.close);
    api.add(await verify(99, [metadata(99, 'old')]));
    final value = bundle([1, 2]);
    await expectLater(api.importTransfer(value), throwsA(isA<Problem>()));
    expect(api.connected.single.project, 'old');
    api
      ..owner = 'alex'
      ..duplicate = true;
    await expectLater(api.importTransfer(value), throwsA(isA<Problem>()));
    expect(api.connected.single.project, 'old');
    api.duplicate = false;
    await api.importTransfer(value);
    expect(api.connected.map((t) => t.project), ['old', null, 'p2']);
    await expectLater(api.importTransfer(value), throwsA(isA<Problem>()));
    expect(api.connected.length, 3);
    expect(api.canProvision, isFalse);
  });
  test('maximum bundle renders and excess is rejected', () async {
    final tokens = [
      for (var i = 1; i <= 56; i++) await verify(i, [metadata(i, 'p$i')]),
    ];
    expect(WorkspaceTransfer(tokens.take(55)).transferQr().moduleCount, 177);
    expect(() => WorkspaceTransfer(tokens), throwsA(isA<Problem>()));
  });
}
