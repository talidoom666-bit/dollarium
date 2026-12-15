import 'dart:io';
import 'dart:ui' as ui;
import 'package:dollarium/main.dart';
import 'package:dollarium/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final output = Platform.environment['DOLL_AUTHOR_CAPTURE'];
  if (output == null) {
    test('author capture is opt-in', () {});
    return;
  }
  testWidgets('capture author credit on the phone settings screen', (
    tester,
  ) async {
    sqfliteFfiInit();
    final folder = Directory.systemTemp.createTempSync('dollarium-author-');
    final db = Store(folder, driver: databaseFactoryFfi);
    await tester.runAsync(() async {
      await db.start();
      await db.setting('welcomed', 'true');
      await db.setting('theme', 'light');
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      await (FontLoader('NotoSans')
            ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
            ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf')))
          .load();
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const key = ValueKey('authorScreenshot');
    await tester.pumpWidget(RepaintBoundary(key: key, child: Dollarium(db)));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 35));
    }
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Настройки'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Благодарности и предложения'));
    await tester.pumpAndSettle();
    expect(find.text('Автор: talidoom'), findsOneWidget);
    expect(tester.takeException(), isNull);
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(key),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await File(output).writeAsBytes(png.buffer.asUint8List());
      image.dispose();
    });
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await db.db.close();
      await folder.delete(recursive: true);
    });
  });
}
