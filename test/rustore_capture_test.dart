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
  final assets = Platform.environment['DOLL_STORE_FIXTURES'];
  final output = Platform.environment['DOLL_STORE_CAPTURE'];
  if (assets == null || output == null) {
    test('RuStore captures are opt-in', () {});
    return;
  }
  sqfliteFfiInit();
  testWidgets('capture real Dollarium screens with fictional sample records', (
    tester,
  ) async {
    final folder = Directory.systemTemp.createTempSync('dollarium-store-');
    final db = Store(folder, driver: databaseFactoryFfi);
    await tester.runAsync(() async {
      await db.start();
      await db.setting('welcomed', 'true');
      await db.setting('theme', 'light');
      await db.setting('language', 'ru');
      await db.setting('showTags', 'true');
      await db.setting('showPrice', 'true');
      final makers = [
        await db.term('manufacturers', 'Лунная мануфактура'),
        await db.term('manufacturers', 'Мастерская Вереск'),
        await db.term('manufacturers', 'Atelier Aster'),
      ];
      final elf = await db.term('races', 'Эльф');
      final tag = await db.term('tags', 'Авторская');
      for (final (i, title) in ['Селена', 'Ирис', 'Марен', 'Астра'].indexed) {
        final doll = await db.saveRecord(
          'dolls',
          {
            'name': title,
            'status': i == 3 ? 'transit' : 'owned',
            'manufacturer_id': makers[i % 3],
            'mold': ['Ночь', 'Лилия', 'Вереск', 'Вега'][i],
            'type_id': 'doll_types_0',
            'material_id': 'materials_0',
            'scale': '1/4',
            'height': (39 + i).toDouble(),
            'ordered': '2026-03-02',
            'acquired': i == 3 ? null : '2026-0${4 + i}-10',
            'received': i == 3 ? null : '2026-0${4 + i}-12',
            if (i == 0) ...{
              'race_id': elf,
              'sculptor': 'Мастерская «Луна»',
              'description':
                  'Шарнирная лесная эльфийка. Образ вдохновлён сумерками и старинными ботаническими альбомами.',
            },
          },
          {tag},
        );
        await db.photo('doll_photos', doll, '$assets/$i.jpg', 'portrait');
        if (i < 3)
          await db.save('doll_expenses', {
            'doll_id': doll,
            'name': 'Покупка куклы',
            'category_id': 'expense_categories_0',
            'amount': (11800 + i * 2300) * 100,
            'currency': 'RUB',
            'date': '2026-0${4 + i}-12',
          });
        if (i == 0) {
          await db.save('doll_measurements', {
            'doll_id': doll,
            'name': 'Обхват головы',
            'value': 17,
            'unit': 'см',
          });
          await db.save('doll_measurements', {
            'doll_id': doll,
            'name': 'Обхват талии',
            'value': 12.5,
            'unit': 'см',
          });
        }
      }
      final wish = await db.saveRecord('wishlist_items', {
        'name': 'Лаванда',
        'manufacturer_id': makers[2],
        'mold': 'Вега',
        'currency': 'RUB',
        'amount': 2350000,
      }, {});
      await db.photo('wishlist_photos', wish, '$assets/3.jpg', 'portrait');
      await db.saveRecord('wishlist_items', {
        'name': 'Фарфоровая миниатюра',
        'manufacturer_id': makers[1],
        'currency': 'RUB',
        'amount': 740000,
      }, {});
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      await (FontLoader('NotoSans')
            ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
            ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf')))
          .load();
      await Directory(output).create(recursive: true);
    });
    tester.view.physicalSize = const Size(450, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const key = ValueKey('store');
    Future<void> idle() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 35)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      await tester.pumpAndSettle();
    }

    Future<void> shot(String name) async {
      await idle();
      expect(tester.takeException(), isNull);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(key),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2.4);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '$output/$name.png',
        ).writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    }

    await tester.pumpWidget(RepaintBoundary(key: key, child: Dollarium(db)));
    await shot('01-коллекция');
    final doll = find.text('Селена').first;
    await tester.ensureVisible(doll);
    await idle();
    expect(doll.hitTestable(), findsOneWidget);
    await tester.tap(doll);
    await idle();
    expect(find.text('Паспорт куклы'), findsOneWidget);
    await shot('02-паспорт');
    await tester.binding.handlePopRoute();
    await idle();
    await tester.tap(find.text('Желания'));
    await shot('03-желания');
    await tester.tap(find.text('Аналитика'));
    await shot('04-аналитика');
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await db.db.close();
      await folder.delete(recursive: true);
    });
  });
}
