import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';

import 'provider_codec.dart' show count, text, header;

class _Sync extends Preview {
  final incoming = StreamController<dynamic>();
  final sent = <List<int>>[];
  @override
  Future<ProviderChannel> syncChannel(List<int> hello) async {
    expect(jsonDecode(utf8.decode(hello.skip(18).toList())), {'jobId': '123'});
    incoming.add('OK');
    incoming.add(<int>[
      ...header(18),
      ...text('page'),
      ...text('root'),
      ...text('box'),
      ...count(0),
      ...text(''),
      0,
      ...count(0),
      ...count(3),
      ...text('state.schemaVersion'),
      2,
      ...List.filled(7, 0),
      1,
      ...text('state.devices'),
      5,
      ...count(1),
      6,
      ...count(3),
      ...text('id'),
      4,
      ...text('d'),
      ...text('label'),
      4,
      ...text('Laptop'),
      ...text('online'),
      1,
      1,
      ...text('state.folders'),
      5,
      ...count(1),
      6,
      ...count(2),
      ...text('id'),
      4,
      ...text('f'),
      ...text('label'),
      4,
      ...text('Reports'),
    ]);
    return (
      events: incoming.stream,
      close: () {
        incoming.close();
      },
      send: (frame) async {
        sent.add(frame);
      },
    );
  }
}

void main() {
  for (final target in [
    TargetPlatform.macOS,
    TargetPlatform.windows,
    TargetPlatform.linux,
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    testWidgets('Live sync rejects changed server and stale rescan $target', (
      t,
    ) async {
      final api = _Sync();
      var job = '123';
      await t.pumpWidget(
        MaterialApp(
          home: SyncMonitor(
            api: api,
            jobId: '123',
            provider: 'Example',
            valid: () => true,
            verify: () async => {
              'id': job,
              'status': {'state': 'RUNNING'},
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Laptop'), findsOneWidget);
      expect(find.text('Online'), findsOneWidget);
      final button = find.byTooltip('Rescan folder');
      for (final choice in ['Cancel', 'Confirm', 'Confirm']) {
        await t.tap(button);
        await t.pumpAndSettle();
        if (api.sent.isNotEmpty) job = '124';
        await t.tap(find.text(choice));
        await t.pumpAndSettle();
        if (choice == 'Cancel') expect(api.sent, isEmpty);
      }
      expect(api.sent.single.first, 17);
      expect(
        utf8.decode(api.sent.single, allowMalformed: true),
        contains('syncthing.rescanFolder'),
      );
      await api.incoming.close();
      await t.pumpAndSettle();
      expect(find.textContaining('out of date'), findsOneWidget);
      expect(
        t
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.sync))
            .onPressed,
        isNull,
      );
    }, variant: TargetPlatformVariant.only(target));
  }
}
