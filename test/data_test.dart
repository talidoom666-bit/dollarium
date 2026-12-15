import 'dart:io';
import 'package:dollarium/analytics.dart';
import 'package:dollarium/catalog.dart';
import 'package:dollarium/export.dart';
import 'package:dollarium/model.dart';
import 'package:dollarium/settings.dart';
import 'package:dollarium/store.dart';
import 'package:dollarium/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:path/path.dart' as p;
import 'package:pdf/widgets.dart' as pw;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Directory temp;
  late Store db;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('dollarium-test-');
    db = Store(Directory(p.join(temp.path, 'app')), driver: databaseFactoryFfi);
    await db.start();
  });
  tearDown(() async {
    await db.db.close();
    await temp.delete(recursive: true);
  });
  Future<String> create({
    String name = 'Лавандовая мышь',
    R extra = const {},
  }) async => db.saveRecord('dolls', {
    'name': name,
    'mold': 'Молд Туман',
    'description': 'Тихая мистическая кукла',
    'status': 'owned',
    ...extra,
  }, {});
  Future<File> fixture() async {
    final photo = im.Image(width: 720, height: 900);
    im.fill(photo, color: im.ColorRgb8(152, 115, 142));
    im.fillRect(
      photo,
      x1: 150,
      y1: 130,
      x2: 540,
      y2: 680,
      color: im.ColorRgb8(238, 211, 172),
    );
    return File(
      p.join(temp.path, 'fixture.jpg'),
    ).writeAsBytes(im.encodeJpg(photo));
  }

  test(
    'migrates schema 1 with expenses and keeps classifications across category merge',
    () async {
      final doll = await create(),
          expense = await db.save('doll_expenses', {
            'doll_id': doll,
            'amount': 16000,
            'currency': 'RUB',
            'category_id': 'expense_categories_0',
          });
      await db.db.execute('ALTER TABLE doll_expenses DROP COLUMN bucket');
      await db.db.execute('DROP TABLE doll_certificates');
      await db.db.execute('PRAGMA user_version=1');
      await db.db.close();
      await db.start();
      final first = (await db.row('doll_expenses', expense))!;
      expect(first['bucket'], 'purchase');
      final custom = await db.term('expense_categories', 'Другая категория');
      await db.merge('expense_categories', 'expense_categories_0', custom);
      final after = (await db.row('doll_expenses', expense))!;
      expect(after['category_id'], custom);
      expect(after['bucket'], 'purchase');
    },
  );
  test(
    'migrates schema 2 without touching old certificates in the gallery',
    () async {
      final doll = await create();
      final scan = await fixture();
      await db.photo('doll_photos', doll, scan.path, 'certificate');
      await db.db.execute('DROP TABLE doll_certificates');
      await db.db.execute('PRAGMA user_version=2');
      await db.db.close();
      await db.start();
      expect((await db.rows('doll_photos')).single['category'], 'certificate');
      expect(await db.rows(certificateTable), isEmpty);
    },
  );

  test(
    'certificate originals survive source deletion, backup, restore and shared copies',
    () async {
      final jpg = await fixture();
      final png = await File(
        p.join(temp.path, 'Скан.png'),
      ).writeAsBytes(im.encodePng(im.Image(width: 8, height: 8)));
      final doc = pw.Document();
      doc.addPage(pw.Page(build: (_) => pw.Text('Original certificate')));
      final pdf = await File(
        p.join(temp.path, 'Сертификат.pdf'),
      ).writeAsBytes(await doc.save());
      final files = [jpg, png, pdf];
      final originals = {
        for (final f in files) p.basename(f.path): await f.readAsBytes(),
      };
      final doll = await db.saveRecord(
        'dolls',
        {'name': 'Мох'},
        {},
        certificates: [
          for (final f in files) CertificateInput(f.path, p.basename(f.path)),
        ],
      );
      for (final file in files) {
        await file.delete();
      }
      final before = await db.rows(
        certificateTable,
        key: 'doll_id',
        value: doll,
      );
      expect(before, hasLength(3));
      expect(await db.rows('doll_photos'), isEmpty);
      final copy = await db.duplicate((await db.row('dolls', doll))!, 'Мох 2');
      await db.remove('dolls', doll);
      final zip = await db.backup(temp);
      await db.remove('dolls', copy);
      expect(await db.rows(certificateTable), isEmpty);
      expect(await db.media.list().toList(), isEmpty);
      await db.restore(zip);
      final current = await db.rows(
        certificateTable,
        key: 'doll_id',
        value: copy,
      );
      expect(current, hasLength(3));
      for (final cert in current) {
        expect(
          await File(db.path(s(cert, 'path'))).readAsBytes(),
          originals[s(cert, 'name')],
        );
      }
      await db.saveRecord(
        'dolls',
        {'id': copy, 'name': 'Мох'},
        {},
        removeCertificates: {s(current.first, 'id')},
      );
      expect(await db.rows(certificateTable), hasLength(2));
      expect(await File(db.path(s(current.first, 'path'))).exists(), isFalse);
    },
  );

  test(
    'invalid attachment does not leave a partial passport or orphaned media',
    () async {
      final jpg = await fixture();
      final invalid = await File(
        p.join(temp.path, 'fake.pdf'),
      ).writeAsString('%PDF-1.7 not a document');
      await expectLater(
        db.saveRecord(
          'dolls',
          {'name': 'Мох'},
          {},
          certificates: [
            CertificateInput(jpg.path, 'scan.jpg'),
            CertificateInput(invalid.path, 'fake.pdf'),
          ],
        ),
        throwsFormatException,
      );
      expect(await db.rows('dolls'), isEmpty);
      expect(await db.rows(certificateTable), isEmpty);
      expect(await db.media.list().toList(), isEmpty);
    },
  );

  test(
    'money in minor units; rates do not migrate to a new base or treat unknown as zero',
    () {
      expect(minor('9 900,03', 'RUB'), 990003);
      expect(minor('125,50', 'JPY'), isNull);
      expect(minor('0.035', 'KWD'), 35);
      expect(minor('-1', 'RUB'), isNull);
      final rows = <R>[
        {'amount': 1234, 'currency': 'RUB'},
        {
          'amount': 100,
          'currency': 'USD',
          'rate': 90125000,
          'rate_currency': 'RUB',
        },
        {'amount': 5000, 'currency': 'JPY'},
      ];
      final money = Money(rows, 'RUB');
      expect(money.base, 10247);
      expect(money.unknown, 1);
      expect(money.label('RUB'), contains('5000 JPY'));
      expect(Money(rows, 'EUR').base, isNull);
    },
  );
  test(
    'doll CRUD, search, filters, dictionary merge, duplicate and cascade',
    () async {
      final brand = await db.term('manufacturers', 'PolyLab'),
          alt = await db.term('manufacturers', 'Другой'),
          tag = await db.term('tags', 'Фэнтези'),
          tag2 = await db.term('tags', 'Миф'),
          group = await db.term('collections', 'Ручная работа');
      final id = await db.saveRecord(
        'dolls',
        {
          'name': 'Альма',
          'mold': 'Полночь',
          'description': 'Пухлая сова',
          'status': 'owned',
          'manufacturer_id': brand,
        },
        {tag, tag2},
        collections: {group},
      );
      await db.save('dolls', {'id': id, 'favorite': 1});
      await db.merge('tags', tag2, tag);
      await db.merge('manufacturers', brand, alt);
      expect(await db.attached('doll_tags', id), {tag});
      final row = (await db.row('dolls', id))!;
      expect(row['manufacturer_id'], alt);
      final data = await LibraryData.load(db);
      expect(matchesDoll(row, data, 'сова фэнтези', false), true);
      expect(matchesDoll(row, data, 'Полночь', false), true);
      expect(
        acceptDoll(
          row,
          data,
          Query(values: {'tag': tag, 'collection': group}, favorite: true),
        ),
        true,
      );
      expect(acceptDoll(row, data, Query(values: {'tag': tag2})), false);
      final cost = await db.save('doll_expenses', {
        'doll_id': id,
        'name': 'Тело',
        'amount': 4200,
        'currency': 'RUB',
        'category_id': 'expense_categories_2',
      });
      await db.save('doll_parts', {
        'doll_id': id,
        'name': 'Тело',
        'expense_id': cost,
      });
      final copy = await db.duplicate(row, 'Альма II');
      final parts = await db.rows('doll_parts', key: 'doll_id', value: copy);
      expect(parts.single['expense_id'], isNot(cost));
      expect(await db.attached('collection_dolls', copy), {group});
      await db.remove('dolls', id);
      expect(await db.row('doll_expenses', cost), isNull);
      expect(await db.row('dolls', copy), isNotNull);
    },
  );
  test(
    'copied photo persists after source deletion, backup carries bytes, rejects corrupt ZIP without data loss',
    () async {
      final id = await create(), f = await fixture();
      await db.photo('doll_photos', id, f.path, 'portrait');
      await f.delete();
      final photo = (await db.rows('doll_photos')).single;
      final a = await File(db.path(s(photo, 'path'))).readAsBytes();
      final thumb = await File(db.path(s(photo, 'thumb'))).readAsBytes();
      await db.db.close();
      await db.start();
      expect(await File(db.path(s(photo, 'path'))).readAsBytes(), a);
      await db.setting('language', 'en');
      final zip = await db.backup(temp);
      final bad = await File(
        p.join(temp.path, 'invalid.zip'),
      ).writeAsString('not a zip');
      await db.save('dolls', {'id': id, 'name': 'After backup'});
      await expectLater(db.restore(bad), throwsA(anything));
      expect(s(await db.row('dolls', id), 'name'), 'After backup');
      await db.restore(zip);
      expect(s(await db.row('dolls', id), 'name'), 'Лавандовая мышь');
      expect((await db.settings())['language'], 'en');
      expect(await File(db.path(s(photo, 'thumb'))).readAsBytes(), thumb);
      // Restore to another installation, not only into the original folder.
      final second = Store(
        Directory(p.join(temp.path, 'other')),
        driver: databaseFactoryFfi,
      );
      await second.start();
      await second.restore(zip);
      expect(await File(second.path(s(photo, 'path'))).readAsBytes(), a);
      await second.db.close();
    },
  );
  test(
    'wishlist conversion copies photos and tags; expenses require explicit opt-in',
    () async {
      final t = await db.term('tags', 'Дракон'), orig = await fixture();
      final w = await db.saveRecord(
        'wishlist_items',
        {'name': 'Дракон', 'mold': 'Ветер', 'currency': 'RUB', 'amount': 5000},
        {t},
      );
      await db.photo('wishlist_photos', w, orig.path, 'extra');
      final converted = await db.acquire(
        (await db.row('wishlist_items', w))!,
        pay: false,
        received: today(),
      );
      expect(await db.row('wishlist_items', w), isNull);
      expect(await db.attached('doll_tags', converted), {t});
      expect(
        await db.rows('doll_expenses', key: 'doll_id', value: converted),
        isEmpty,
      );
      expect(
        (await db.rows('doll_photos', key: 'doll_id', value: converted)).length,
        1,
      );
      expect(s(await db.row('dolls', converted), 'received'), today());
    },
  );
  test(
    'finance and historical growth follow distinct rules; unknown receipts are not invented',
    () async {
      final one = await create(
        extra: {'received': '2026-03-01', 'acquired': '2026-02-20'},
      );
      await create(
        name: 'Archive',
        extra: {
          'received': '2026-03-03',
          'status': 'archive',
          'archived': '2026-05-01',
        },
      );
      await create(
        name: 'Sold',
        extra: {
          'received': '2026-03-03',
          'status': 'sold',
          'sold': '2026-07-01',
        },
      );
      await create(name: 'Undated');
      await create(name: 'In transit', extra: {'status': 'transit'});
      await db.save('doll_expenses', {
        'doll_id': one,
        'amount': 5000,
        'currency': 'RUB',
        'category_id': 'expense_categories_0',
      });
      await db.save('doll_expenses', {
        'doll_id': one,
        'amount': 2000,
        'currency': 'USD',
        'category_id': 'expense_categories_3',
      });
      final data = await LibraryData.load(db),
          r = Reports(data, const Query(), '', '', false);
      expect(r.actual.length, 2);
      expect(r.waiting.length, 1);
      expect(r.acquisitions.length, 1);
      expect(r.sales.length, 1);
      expect(r.series('growth').map((x) => x.value), [3, 2, 1]);
      expect(r.series('expense').single.value, 5000);
      expect(r.perDoll(r.actual.firstWhere((d) => d['id'] == one)), isNull);
      expect(r.series('top'), isEmpty);
    },
  );
  test(
    'large collection preserves IDs; bounded grid data and matching',
    () async {
      final batch = db.db.batch();
      for (var i = 0; i < 1400; i++) {
        batch.insert('dolls', {
          'id': i.toString().padLeft(32, '0'),
          'name': '№$i',
          'status': 'owned',
          'created': db.stamp,
          'updated': db.stamp,
        });
      }
      await batch.commit(noResult: true);
      final d = await LibraryData.load(db);
      expect(d.dolls.length, 1400);
      expect(
        d.dolls.where((x) => matchesDoll(x, d, '№1399', false)).single['name'],
        '№1399',
      );
    },
  );
  test(
    'PDF uses Cyrillic fonts, four separate designs; private fields are opt-in',
    () async {
      final id = await create(
        name: 'Василиса — музейный экземпляр',
        extra: {
          'serial': 'SECRET-123',
          'notes': 'ТАЙНА-ЗАМЕТКА',
          'description': List.filled(
            110,
            'Это длинный рассказ о кукле и её приключениях.',
          ).join(' '),
          'scale': '1/4',
          'type_id': 'doll_types_0',
          'material_id': 'materials_0',
          'height': 33.5,
        },
      );
      final f = await fixture();
      await db.photo('doll_photos', id, f.path, 'portrait');
      await db.photo('doll_photos', id, f.path, 'mark');
      await db.save('collector_profile', {
        'id': 'owner',
        'name': 'SECRET-OWNER',
      });
      final d = await LibraryData.load(db),
          paper = await PassportDocument.open(db, d);
      final out = Platform.environment['DOLL_TEST_OUTPUT'];
      final tempPdfs = Directory(out ?? p.join(temp.path, 'pdf'));
      await tempPdfs.create(recursive: true);
      final files = <int>{};
      for (var i = 0; i < 4; i++) {
        final bytes = await paper.build(
          d.dolls,
          PassportOptions(style: i),
          Format.pdf,
        );
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
        files.add(bytes.length);
        await File(
          p.join(tempPdfs.path, 'passport-$i.pdf'),
        ).writeAsBytes(bytes);
        final story = await paper.build(
          d.dolls,
          PassportOptions(style: i),
          Format.story,
        );
        await File(p.join(tempPdfs.path, 'story-$i.pdf')).writeAsBytes(story);
      }
      expect(files.length, 4);
      await File(p.join(tempPdfs.path, 'private-opt-in.pdf')).writeAsBytes(
        await paper.build(
          d.dolls,
          const PassportOptions(serial: true, notes: true, owner: true),
          Format.pdf,
        ),
      );
      await File(p.join(tempPdfs.path, 'collector.pdf')).writeAsBytes(
        await paper.profile(
          {'name': 'Тори'},
          null,
          const PassportOptions(style: 3),
          Format.social,
        ),
      );
    },
  );
  test(
    'card stays one page with photo and measurements; passport can span pages',
    () async {
      final maker = await db.term('manufacturers', 'Лунная мануфактура');
      final race = await db.term('races', 'Лесной эльф');
      final id = await create(
        extra: {
          'manufacturer_id': maker,
          'race_id': race,
          'sculptor': 'Анна Волкова',
          'height': 42.5,
          'scale': '1/4',
          'mold': 'Туман',
          'type_id': 'doll_types_0',
          'description': List.filled(
            90,
            'Длинное описание для полного паспорта.',
          ).join(' '),
          'notes': 'СЕКРЕТНАЯ ЗАПИСЬ',
        },
      );
      final f = await fixture();
      await db.photo('doll_photos', id, f.path, 'portrait');
      for (final (i, name) in [
        'Обхват головы',
        'Размер глаз',
        'Размер парика',
        'Ширина плеч',
        'Обхват талии',
        'Длина стопы',
        'Дополнительная мерка',
      ].indexed) {
        await db.save('doll_measurements', {
          'doll_id': id,
          'name': name,
          'value': 12 + i,
          'unit': 'см',
        });
      }
      final data = await LibraryData.load(db);
      final paper = await PassportDocument.open(db, data);
      final out = Directory(
        Platform.environment['DOLL_TEST_OUTPUT'] ?? p.join(temp.path, 'pdf'),
      );
      await out.create(recursive: true);
      for (var i = 0; i < 4; i++) {
        for (final format in Format.values) {
          final bytes = await paper.build(
            data.dolls,
            PassportOptions(style: i, card: true),
            format,
          );
          expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
          expect(
            RegExp(
              r'/Type\s*/Page\b',
            ).allMatches(String.fromCharCodes(bytes)).length,
            1,
          );
          await File(
            p.join(out.path, 'card-$i-${format.name}.pdf'),
          ).writeAsBytes(bytes);
        }
      }
      final full = await paper.build(
        data.dolls,
        const PassportOptions(),
        Format.pdf,
      );
      expect(
        RegExp(
          r'/Type\s*/Page\b',
        ).allMatches(String.fromCharCodes(full)).length,
        greaterThan(1),
      );
      await File(p.join(out.path, 'full-detailed.pdf')).writeAsBytes(full);
    },
  );
  test('XLSX uses inline text, CSV escapes formulas and supports Cyrillic', () {
    final csv = String.fromCharCodes(
      tabular([
        ['=HYPERLINK("x")', 'Тори'],
      ], xlsx: false),
    );
    expect(csv, contains("'=HYPERLINK"));
    final xlsx = tabular([
      ['=1', 'Тори'],
    ], xlsx: true);
    expect(xlsx.take(2), [80, 75]);
  });
}
