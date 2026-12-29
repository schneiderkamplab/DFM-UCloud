import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';

class _Account extends Preview {
  final avatar = <String, dynamic>{
    'top': 'NoHair',
    'hatColor': 'Black',
    'topAccessory': 'Blank',
    'hairColor': 'Black',
    'facialHair': 'Blank',
    'facialHairColor': 'Black',
    'clothes': 'GraphicShirt',
    'colorFabric': 'Black',
    'clothesGraphic': 'Bat',
    'eyes': 'Default',
    'eyebrows': 'Default',
    'mouthTypes': 'Default',
    'skinColors': 'Light',
  };
  final writes = <Json>[];
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'avatar/find') return {...avatar};
    if (path == 'avatar/update') {
      writes.add(body!);
      avatar.addAll(body);
      return {};
    }
    throw StateError(path);
  }
}

void main() {
  for (final stale in [true, false]) {
    testWidgets(
      'Account avatar reviews changes and rechecks source (changed $stale)',
      (t) async {
        final api = _Account();
        await t.pumpWidget(
          MaterialApp(home: Scaffold(body: AccountAvatar(api))),
        );
        await t.pumpAndSettle();
        Future<void> tap(String label) async {
          final f = find.text(label).last;
          if (f.hitTestable().evaluate().isEmpty) await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        await tap('No Hair');
        await tap('Hat');
        await tap('Review avatar');
        await tap('Cancel');
        expect(api.writes, isEmpty);
        await tap('Review avatar');
        if (stale) api.avatar['top'] = 'Hijab';
        await tap('Confirm');
        if (stale) {
          expect(api.writes, isEmpty);
        } else {
          expect(api.writes.single['top'], 'Hat');
          expect(api.writes.single.length, 13);
        }
      },
    );
  }
}
