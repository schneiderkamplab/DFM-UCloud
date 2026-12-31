import 'package:ucloud_app/cloud.dart';

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ucloud_app/main.dart';

void main() {
  setUpAll(() async {
    final sdk =
        Platform.environment['FLUTTER_ROOT'] ??
        File(Platform.resolvedExecutable)
            .parent
            .parent
            .parent
            .parent
            .parent
            .parent
            .path;
    for (final name in [
      'MaterialIcons',
      'Roboto',
      'Ahem',
      '.AppleSystemUIFont',
      'CupertinoSystemText',
      'CupertinoSystemDisplay',
      '.SF Pro Display',
    ]) {
      final data = File(
        '$sdk/bin/cache/artifacts/material_fonts/${name == "MaterialIcons" ? name : "Roboto"}-Regular.${name == "MaterialIcons" ? "otf" : "ttf"}',
      ).readAsBytesSync();
      await (FontLoader(
        name,
      )..addFont(Future.value(ByteData.sublistView(data)))).load();
    }
  });
  for (final dark in [false, true]) {
    for (final w in [375, 1180, 320]) {
      testWidgets(
        'audit $w $dark',
        (t) async {
          t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            loginChannel,
            (_) async => null,
          );
          SharedPreferences.setMockInitialValues({});
          FlutterSecureStorage.setMockInitialValues({});
          await t.binding.setSurfaceSize(
            Size(w.toDouble(), w == 320 ? 640 : 800),
          );
          if (w == 320) t.platformDispatcher.textScaleFactorTestValue = 1.6;
          t.platformDispatcher.platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
          addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          addTearDown(() => t.binding.setSurfaceSize(null));
          final k = GlobalKey();
          final api = Preview();
          await t.pumpWidget(
            RepaintBoundary(
              key: k,
              child: UCloud(
                home: Home(
                  api,
                  () {},
                  firstDetail: w == 1180
                      ? InterfaceDetail.expert
                      : InterfaceDetail.beginner,
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          final dynamic h = t.state(find.byType(Home));
          Future<void> capture(String page) async {
            await t.pumpAndSettle();
            expect(t.takeException(), isNull);
            final r =
                k.currentContext!.findRenderObject() as RenderRepaintBoundary;
            await t.runAsync(() async {
              Directory('build/review340').createSync(recursive: true);
              final im = await r.toImage();
              File('build/review340/${w}_${dark ? "dark" : "light"}_$page.png')
                  .writeAsBytesSync(
                    (await im.toByteData(format: ui.ImageByteFormat.png))!
                        .buffer
                        .asUint8List(),
                  );
              im.dispose();
            });
            if (w != 1180) {
              await expectLater(t, meetsGuideline(androidTapTargetGuideline));
            }
          }

          await capture('dashboard');
          for (final page in {
            0: 'overview',
            2: 'project',
            4: 'resources',
          }.entries) {
            h.goSpace('vision', 'Imaging', page.key);
            await capture(page.value);
          }
          h.goSpace('vision', 'Imaging', 1);
          await capture('jobs');
          if (w == 375) {
            expect(
              t.getTopLeft(find.text('Segmentation').first).dy,
              lessThan(310),
            );
          }
          h.navigate(5);
          await capture('drives');
          await t.pumpWidget(const SizedBox.shrink());
        },
        variant: TargetPlatformVariant.only(
          w == 1180 ? TargetPlatform.macOS : TargetPlatform.android,
        ),
      );
    }
  }
}
