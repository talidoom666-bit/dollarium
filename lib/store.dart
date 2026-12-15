import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as im;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'model.dart';

const schema = 3;
const certificateTable = 'doll_certificates';
const certificateSizeLimit = 25 * 1024 * 1024;
final certificateFilename = RegExp(
  r'^[0-9a-f]{32}-certificate\.(jpg|png|pdf)$',
);
final _photoFilename = RegExp(r'^[0-9a-f]{32}(-thumb|-original)?\.(jpg|img)$');

class CertificateInput {
  final String source, name;
  const CertificateInput(this.source, this.name);

  Future<String> format() async {
    final file = File(source);
    final type = p.extension(name).toLowerCase().replaceFirst('.', '');
    final length = await file.length();
    if (length < 8 || length > certificateSizeLimit) {
      throw const FormatException('Unsupported certificate size');
    }
    final stream = await file.open();
    try {
      final head = await stream.read(8);
      bool starts(List<int> magic) =>
          listEquals(head.take(magic.length).toList(), magic);
      if ((type == 'jpg' || type == 'jpeg') && starts([255, 216, 255]))
        return 'jpg';
      if (type == 'png' && starts([137, 80, 78, 71, 13, 10, 26, 10]))
        return 'png';
      if (type == 'pdf' && starts([37, 80, 68, 70, 45])) {
        final tailLength = length < 2048 ? length : 2048;
        await stream.setPosition(length - tailLength);
        final tail = latin1.decode(await stream.read(tailLength));
        if (tail.trimRight().endsWith('%%EOF')) return 'pdf';
      }
      throw const FormatException('Invalid certificate format');
    } finally {
      await stream.close();
    }
  }
}

String _certTableSql() => table(
  certificateTable,
  'doll_id TEXT NOT NULL REFERENCES dolls(id) ON DELETE CASCADE, path TEXT NOT NULL, name TEXT NOT NULL',
);
const _certIndexSql =
    'CREATE INDEX doll_certificates_doll ON doll_certificates(doll_id)';
const dollCols = [
  'name',
  'manufacturer_id',
  'mold',
  'sculptor',
  'series',
  'year',
  'serial',
  'edition',
  'type_id',
  'material_id',
  'gender',
  'age',
  'race_id',
  'scale',
  'height',
  'color',
  'eyes',
  'hair',
  'condition',
  'description',
  'notes',
  'status',
  'ordered',
  'acquired',
  'received',
  'vendor',
  'url',
  'order',
  'country',
  'cert',
  'box',
  'comment',
  'hybrid',
  'favorite',
  'valuation',
  'valuation_currency',
  'sale',
  'sale_currency',
  'sold',
  'archived',
];
const lists = {
  'doll_measurements': ['measurement_id', 'name', 'value', 'unit'],
  'doll_parts': [
    'name',
    'manufacturer_id',
    'mold',
    'material_id',
    'color',
    'amount',
    'currency',
    'expense_id',
    'comment',
  ],
  'doll_expenses': [
    'category_id',
    'bucket',
    'name',
    'amount',
    'currency',
    'rate',
    'rate_currency',
    'date',
    'comment',
    'vendor',
    'url',
  ],
  'doll_events': ['kind_id', 'name', 'date', 'description'],
  'reminders': ['name', 'kind', 'when', 'notification_id'],
};
const profileCols = [
  'name',
  'city',
  'country',
  'year',
  'role',
  'description',
  'interests',
  'social',
  'portfolio',
  'shop',
];
const wishCols = [
  'name',
  'manufacturer_id',
  'mold',
  'amount',
  'currency',
  'saved',
  'rate',
  'rate_currency',
  'description',
  'url',
  'priority',
];
const _photos = {
  'doll_photos': ['dolls', 'doll_id'],
  'event_photos': ['doll_events', 'event_id'],
  'expense_photos': ['doll_expenses', 'expense_id'],
  'wishlist_photos': ['wishlist_items', 'wish_id'],
  'profile_photos': ['collector_profile', 'profile_id'],
};
final tracked = {
  'dolls',
  'wishlist_items',
  'collector_profile',
  ...lists.keys,
  ..._photos.keys,
  certificateTable,
  ...dicts.keys,
};
const ints = {
  'year',
  'edition',
  'hybrid',
  'favorite',
  'valuation',
  'sale',
  'amount',
  'rate',
  'saved',
  'priority',
  'notification_id',
};
const reals = {'height', 'value'};
String col(String k) {
  if (fk.containsKey(k))
    return '"$k" TEXT REFERENCES ${fk[k]}(id) ON DELETE SET NULL';
  if (k == 'expense_id')
    return 'expense_id TEXT REFERENCES doll_expenses(id) ON DELETE SET NULL';
  return '"$k" ${ints.contains(k) ? 'INTEGER' : (reals.contains(k) ? 'REAL' : 'TEXT')}';
}

String table(String t, String columns) =>
    'CREATE TABLE $t (id TEXT PRIMARY KEY NOT NULL, created TEXT NOT NULL, updated TEXT NOT NULL,$columns)';

class Store extends ChangeNotifier {
  final Directory root;
  final DatabaseFactory factory;
  late Directory active;
  late Database db;
  Store(this.root, {DatabaseFactory? driver})
    : factory = driver ?? databaseFactory;
  Directory get media => Directory(p.join(active.path, 'media'));
  String path(String relative) => p.join(media.path, relative);
  String get stamp => DateTime.now().toUtc().toIso8601String();
  File get _marker => File(p.join(root.path, 'active.txt'));
  Future<void> start() async {
    await root.create(recursive: true);
    String name = await _marker.exists()
        ? (await _marker.readAsString()).trim()
        : 'collection';
    if (!RegExp(r'^(collection|[0-9a-f]{32})$').hasMatch(name))
      throw StateError('Invalid data pointer');
    active = Directory(p.join(root.path, name));
    await media.create(recursive: true);
    db = await _open(active);
  }

  Future<Database> _open(Directory dir) => factory.openDatabase(
    p.join(dir.path, 'collection.sqlite'),
    options: OpenDatabaseOptions(
      version: schema,
      singleInstance: false,
      onConfigure: (d) async {
        await d.execute('PRAGMA foreign_keys=ON');
        await d.rawQuery('PRAGMA journal_mode=DELETE');
      },
      onCreate: (d, _) async {
        final b = d.batch();
        for (final k in dicts.keys) {
          b.execute(
            table(
              k,
              'name TEXT NOT NULL, en TEXT, color INTEGER, folded TEXT NOT NULL UNIQUE, seed INTEGER',
            ),
          );
          final items = seeds[k] ?? [];
          for (var i = 0; i < items.length; i++) {
            final t = items[i];
            final a = bi(t, false);
            b.insert(k, {
              'id': '${k}_$i',
              'name': a,
              'en': bi(t, true),
              'folded': a.toLowerCase(),
              'seed': i,
              'created': stamp,
              'updated': stamp,
            });
          }
        }
        b.execute(table('dolls', dollCols.map(col).join(',')));
        b.execute(_certTableSql());
        b.execute(_certIndexSql);
        b.execute(table('wishlist_items', wishCols.map(col).join(',')));
        b.execute(table('collector_profile', profileCols.map(col).join(',')));
        for (final entry in lists.entries) {
          b.execute(
            table(
              entry.key,
              'doll_id TEXT REFERENCES dolls(id) ON DELETE CASCADE,${entry.value.map(col).join(',')}',
            ),
          );
          b.execute('CREATE INDEX ${entry.key}_doll ON ${entry.key}(doll_id)');
        }
        for (final e in _photos.entries) {
          final key = e.value.last;
          b.execute(
            table(
              e.key,
              '$key TEXT NOT NULL REFERENCES ${e.value.first}(id) ON DELETE CASCADE,path TEXT NOT NULL, thumb TEXT NOT NULL,caption TEXT,category TEXT NOT NULL,sort INTEGER NOT NULL,cover INTEGER NOT NULL',
            ),
          );
          b.execute('CREATE INDEX ${e.key}_parent ON ${e.key}($key,sort)');
        }
        for (final pair in [
          ['doll_tags', 'dolls', 'doll_id', 'tags', 'tag_id'],
          ['wishlist_tags', 'wishlist_items', 'wish_id', 'tags', 'tag_id'],
          [
            'collection_dolls',
            'dolls',
            'doll_id',
            'collections',
            'collection_id',
          ],
        ]) {
          b.execute(
            'CREATE TABLE ${pair[0]} (${pair[2]} TEXT NOT NULL REFERENCES ${pair[1]}(id) ON DELETE CASCADE, ${pair[4]} TEXT NOT NULL REFERENCES ${pair[3]}(id) ON DELETE CASCADE, PRIMARY KEY(${pair[2]},${pair[4]}))',
          );
        }
        b.execute(
          'CREATE TABLE app_settings (key TEXT PRIMARY KEY NOT NULL,value TEXT NOT NULL)',
        );
        b.execute('CREATE INDEX dolls_status ON dolls(status)');
        await b.commit(noResult: true);
      },
      onUpgrade: (d, old, next) async {
        if (old < 2 && next >= 2) {
          await d.execute('ALTER TABLE doll_expenses ADD COLUMN bucket TEXT');
          await d.execute("""UPDATE doll_expenses SET bucket=CASE
            (SELECT seed FROM expense_categories WHERE id=doll_expenses.category_id)
            WHEN 0 THEN 'purchase' WHEN 1 THEN 'purchase' WHEN 2 THEN 'purchase'
            WHEN 3 THEN 'clothes' WHEN 4 THEN 'clothes'
            WHEN 5 THEN 'accessories' WHEN 6 THEN 'accessories' WHEN 7 THEN 'accessories'
            WHEN 8 THEN 'custom' WHEN 9 THEN 'custom' WHEN 10 THEN 'custom' WHEN 11 THEN 'custom'
            ELSE 'other' END""");
        }
        if (old < 3 && next >= 3) {
          await d.execute(_certTableSql());
          await d.execute(_certIndexSql);
        }
        if (next != schema)
          throw UnsupportedError('Missing migration $old → $next');
      },
      onDowngrade: (d, old, next) async =>
          throw UnsupportedError('Newer collection format'),
    ),
  );
  void changed() => notifyListeners();
  Future<List<R>> rows(
    String table, {
    String? key,
    String? value,
    String? order,
  }) => db.query(
    table,
    where: key == null ? null : '"$key"=?',
    whereArgs: key == null ? null : [value],
    orderBy: order,
  );
  Future<R?> row(String table, String rid) async =>
      (await rows(table, key: 'id', value: rid)).firstOrNull;
  Future<String> _put(DatabaseExecutor d, String tbl, R row) async {
    final rid = s(row, 'id').isEmpty ? id() : s(row, 'id');
    final f = {...row, 'id': rid, 'updated': stamp}..remove('created');
    final count = await d.update(tbl, f, where: 'id=?', whereArgs: [rid]);
    if (count == 0) await d.insert(tbl, {...f, 'created': stamp});
    return rid;
  }

  Future<String> save(String tbl, R row) async {
    final rid = await db.transaction((d) => _put(d, tbl, row));
    changed();
    return rid;
  }

  Future<void> remove(String tbl, String rid) async {
    await db.transaction((d) async {
      if (tbl == 'expense_categories') await _freezeExpenseGroup(d, rid);
      await d.delete(tbl, where: 'id=?', whereArgs: [rid]);
    });
    if (tbl == certificateTable ||
        _photos.containsKey(tbl) ||
        {
          'dolls',
          'wishlist_items',
          'doll_expenses',
          'doll_events',
        }.contains(tbl)) {
      try {
        await cleanMedia();
      } catch (_) {
        /* Record deleted; remaining cache can be cleaned later. */
      }
    }
    changed();
  }

  Future<Map<String, String>> settings() async => {
    for (final r in await rows('app_settings')) s(r, 'key'): s(r, 'value'),
  };
  Future<void> setting(String key, String value) async {
    await db.insert('app_settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    changed();
  }

  Future<Map<String, List<R>>> library() async => {
    for (final k in dicts.keys) k: await rows(k, order: 'name COLLATE NOCASE'),
  };
  Future<String> term(
    String table,
    String title, {
    String? termId,
    int? color,
  }) async {
    final name = title.trim(), folded = title.trim().toLowerCase();
    if (name.isEmpty) throw ArgumentError.value(title);
    final prior = (await rows(table, key: 'folded', value: folded)).firstOrNull;
    if (prior != null && s(prior, 'id') != termId) {
      if (termId != null) throw StateError('Duplicate');
      return s(prior, 'id');
    }
    return save(table, {
      'id': termId,
      'name': name,
      'folded': folded,
      'en': null,
      'color': color,
    });
  }

  Future<void> _freezeExpenseGroup(DatabaseExecutor d, String category) async {
    final prior = (await d.query(
      'expense_categories',
      where: 'id=?',
      whereArgs: [category],
    )).firstOrNull;
    final bucket = expenseGroupForSeed(prior?['seed'] as int?);
    await d.update(
      'doll_expenses',
      {'bucket': bucket},
      where: 'category_id=? AND bucket IS NULL',
      whereArgs: [category],
    );
  }

  Future<void> merge(String dict, String source, String target) async {
    if (source == target) return;
    await db.transaction((d) async {
      if ((await d.query(dict, where: 'id=?', whereArgs: [target])).isEmpty)
        throw StateError('Unknown destination');
      if (dict == 'tags' || dict == 'collections') {
        final col = dict == 'tags' ? 'tag_id' : 'collection_id';
        final tables = dict == 'tags'
            ? {'doll_tags': 'doll_id', 'wishlist_tags': 'wish_id'}
            : {'collection_dolls': 'doll_id'};
        for (final entry in tables.entries) {
          await d.rawInsert(
            'INSERT OR IGNORE INTO ${entry.key} (${entry.value},$col) SELECT ${entry.value},? FROM ${entry.key} WHERE $col=?',
            [target, source],
          );
        }
      }
      if (dict == 'expense_categories') await _freezeExpenseGroup(d, source);
      final fkName = fk.keys.where((k) => fk[k] == dict).firstOrNull;
      if (fkName != null) {
        final tables = <String, List<String>>{
          'dolls': dollCols,
          'wishlist_items': wishCols,
          ...lists,
        };
        for (final e in tables.entries.where((e) => e.value.contains(fkName))) {
          await d.update(
            e.key,
            {fkName: target, 'updated': stamp},
            where: '$fkName=?',
            whereArgs: [source],
          );
        }
      }
      await d.delete(dict, where: 'id=?', whereArgs: [source]);
    });
    changed();
  }

  Future<Set<String>> attached(String link, String rid) async {
    final (owner, reference) = _pair(link);
    return (await rows(
      link,
      key: owner,
      value: rid,
    )).map((r) => s(r, reference)).toSet();
  }

  static (String, String) _pair(String link) => switch (link) {
    'doll_tags' => ('doll_id', 'tag_id'),
    'wishlist_tags' => ('wish_id', 'tag_id'),
    'collection_dolls' => ('doll_id', 'collection_id'),
    _ => throw ArgumentError(link),
  };
  Future<void> _attach(
    DatabaseExecutor d,
    String link,
    String rid,
    Set<String> ids,
  ) async {
    final (owner, reference) = _pair(link);
    await d.delete(link, where: '$owner=?', whereArgs: [rid]);
    final b = d.batch();
    for (final i in ids) {
      b.insert(link, {owner: rid, reference: i});
    }
    await b.commit(noResult: true);
  }

  Future<String> saveRecord(
    String tbl,
    R fields,
    Set<String> tags, {
    Set<String>? collections,
    List<CertificateInput> certificates = const [],
    Set<String> removeCertificates = const {},
  }) async {
    if (tbl != 'dolls' &&
        (certificates.isNotEmpty || removeCertificates.isNotEmpty)) {
      throw ArgumentError('Certificates must belong to a doll');
    }
    final added = <File>[];
    _writingPhotos++;
    late final String rid;
    try {
      final prepared = <R>[];
      for (final input in certificates) {
        final format = await input.format();
        final filename = '${id()}-certificate.$format';
        final file = File(path(filename));
        added.add(file);
        await File(input.source).copy(file.path);
        await CertificateInput(file.path, filename).format();
        prepared.add({'name': p.basename(input.name), 'path': filename});
      }
      rid = await db.transaction((d) async {
        final rid = await _put(d, tbl, fields);
        await _attach(
          d,
          tbl == 'dolls' ? 'doll_tags' : 'wishlist_tags',
          rid,
          tags,
        );
        if (tbl == 'dolls' && collections != null) {
          await _attach(d, 'collection_dolls', rid, collections);
        }
        for (final cid in removeCertificates) {
          await d.delete(
            certificateTable,
            where: 'id=? AND doll_id=?',
            whereArgs: [cid, rid],
          );
        }
        for (final cert in prepared) {
          await _put(d, certificateTable, {...cert, 'doll_id': rid});
        }
        return rid;
      });
    } catch (_) {
      for (final file in added) {
        try {
          if (await file.exists()) await file.delete();
        } on FileSystemException {
          // Unreferenced data can be removed with the cache cleanup.
        }
      }
      rethrow;
    } finally {
      _writingPhotos--;
    }
    if (removeCertificates.isNotEmpty) {
      try {
        await cleanMedia();
      } on FileSystemException {
        // The metadata change was committed; orphan cleanup can be retried.
      }
    }
    changed();
    return rid;
  }

  Future<String> duplicate(R source, String name) async {
    final original = s(source, 'id');
    final rid = await db.transaction((d) async {
      final copy = await _put(d, 'dolls', {
        for (final k in dollCols) k: source[k],
        'name': name,
      });
      Future<void> clonePhotos(
        String tbl,
        String key,
        String from,
        String to,
      ) async {
        final photos = await d.query(tbl, where: '$key=?', whereArgs: [from]);
        for (final r in photos) {
          await _put(d, tbl, {...r, 'id': null, key: to});
        }
      }

      final expenses = <String, String>{};
      for (final tbl in [
        'doll_expenses',
        'doll_parts',
        'doll_measurements',
        'doll_events',
      ]) {
        final children = await d.query(
          tbl,
          where: 'doll_id=?',
          whereArgs: [original],
        );
        for (final r in children) {
          final fresh = await _put(d, tbl, {
            ...r,
            'id': null,
            'doll_id': copy,
            if (tbl == 'doll_parts') 'expense_id': expenses[s(r, 'expense_id')],
          });
          if (tbl == 'doll_expenses') {
            expenses[s(r, 'id')] = fresh;
            await clonePhotos(
              'expense_photos',
              'expense_id',
              s(r, 'id'),
              fresh,
            );
          }
          if (tbl == 'doll_events')
            await clonePhotos('event_photos', 'event_id', s(r, 'id'), fresh);
        }
      }
      await clonePhotos('doll_photos', 'doll_id', original, copy);
      await clonePhotos(certificateTable, 'doll_id', original, copy);
      for (final tbl in ['doll_tags', 'collection_dolls']) {
        final link = await d.query(
          tbl,
          where: 'doll_id=?',
          whereArgs: [original],
        );
        for (final r in link) {
          await d.insert(tbl, {...r, 'doll_id': copy});
        }
      }
      return copy;
    });
    changed();
    return rid;
  }

  Future<String> acquire(R wish, {required bool pay, String? received}) async {
    final wid = s(wish, 'id');
    final rid = await db.transaction((d) async {
      final rid = await _put(d, 'dolls', {
        for (final k in [
          'name',
          'manufacturer_id',
          'mold',
          'description',
          'url',
        ])
          k: wish[k],
        'status': received == null ? 'waiting' : 'owned',
        'acquired': today(),
        'received': received,
      });
      final tags = await d.query(
        'wishlist_tags',
        where: 'wish_id=?',
        whereArgs: [wid],
      );
      for (final r in tags) {
        await d.insert('doll_tags', {'doll_id': rid, 'tag_id': r['tag_id']});
      }
      final photos = await d.query(
        'wishlist_photos',
        where: 'wish_id=?',
        whereArgs: [wid],
      );
      for (final r in photos) {
        await _put(d, 'doll_photos', {
          for (final k in [
            'path',
            'thumb',
            'caption',
            'category',
            'sort',
            'cover',
          ])
            k: r[k],
          'doll_id': rid,
        });
      }
      if (pay && wish['amount'] != null)
        await _put(d, 'doll_expenses', {
          for (final k in ['amount', 'currency', 'rate', 'rate_currency'])
            k: wish[k],
          'doll_id': rid,
          'date': today(),
          'name': wish['name'],
          'bucket': 'purchase',
          'category_id': (await d.query(
            'expense_categories',
            columns: ['id'],
            where: 'seed=?',
            whereArgs: [0],
          )).firstOrNull?['id'],
        });
      await d.delete('wishlist_items', where: 'id=?', whereArgs: [wid]);
      return rid;
    });
    changed();
    return rid;
  }

  int _writingPhotos = 0;

  Future<R> _encodePhoto(
    String source,
    int quality, {
    int rotate = 0,
    double crop = 0,
    double xOffset = 0,
    double yOffset = 0,
  }) async {
    final token = id();
    final location = media.path;
    return Isolate.run(() {
      if (File(source).lengthSync() > 60 * 1024 * 1024)
        throw StateError('Image exceeds 60 MB');
      final bytes = File(source).readAsBytesSync();
      final decoder = im.findDecoderForData(bytes);
      final info = decoder?.startDecode(bytes);
      if (info == null || info.height * info.width > 33000000)
        throw const FormatException('Unsupported or very large image');
      var photo = decoder!.decodeFrame(0);
      if (photo == null) throw const FormatException('Unsupported image');
      photo = im.bakeOrientation(photo);
      if (rotate != 0) photo = im.copyRotate(photo, angle: rotate);
      if (crop > 0) {
        final width = (photo.width * (1 - crop)).round().clamp(1, photo.width);
        final height = (photo.height * (1 - crop)).round().clamp(
          1,
          photo.height,
        );
        final x = ((photo.width - width) * (xOffset + 1) / 2).round().clamp(
          0,
          photo.width - width,
        );
        final y = ((photo.height - height) * (yOffset + 1) / 2).round().clamp(
          0,
          photo.height - height,
        );
        photo = im.copyCrop(photo, x: x, y: y, width: width, height: height);
      }
      final size = quality == 100 ? 0 : (quality >= 85 ? 3000 : 1800);
      im.Image resize(im.Image image, int max) {
        if (image.width <= max && image.height <= max) return image;
        return im.copyResize(
          image,
          width: image.width >= image.height ? max : null,
          height: image.height > image.width ? max : null,
          interpolation: im.Interpolation.average,
        );
      }

      final thumb = '$token-thumb.jpg',
          original = quality == 100 && rotate == 0 && crop == 0
              ? '$token-original.img'
              : '$token.jpg';
      if (original.endsWith('.img')) {
        File(source).copySync(p.join(location, original));
      } else {
        File(p.join(location, original)).writeAsBytesSync(
          im.encodeJpg(
            size == 0 ? photo : resize(photo, size),
            quality: quality,
          ),
        );
      }
      File(
        p.join(location, thumb),
      ).writeAsBytesSync(im.encodeJpg(resize(photo, 520), quality: 80));
      return {'path': original, 'thumb': thumb};
    });
  }

  Future<void> photo(
    String tbl,
    String owner,
    String source,
    String category, {
    int quality = 88,
  }) async {
    _writingPhotos++;
    try {
      final meta = await _encodePhoto(source, quality);
      final key = _photos[tbl]!.last;
      await db.transaction((d) async {
        final old = await d.query(
          tbl,
          where: '$key=?',
          whereArgs: [owner],
          orderBy: 'sort DESC',
          limit: 1,
        );
        await _put(d, tbl, {
          ...meta,
          key: owner,
          'category': category,
          'sort': old.isEmpty ? 0 : n(old.first, 'sort') + 1,
          'cover': old.isEmpty ? 1 : 0,
        });
      });
      changed();
    } finally {
      _writingPhotos--;
    }
  }

  Future<void> revisePhoto(
    String tbl,
    R r, {
    required int angle,
    required double crop,
    double xOffset = 0,
    double yOffset = 0,
  }) async {
    _writingPhotos++;
    try {
      final meta = await _encodePhoto(
        path(s(r, 'path')),
        92,
        rotate: angle,
        crop: crop,
        xOffset: xOffset,
        yOffset: yOffset,
      );
      await save(tbl, {'id': r['id'], ...meta});
    } finally {
      _writingPhotos--;
    }
    try {
      await cleanMedia();
    } catch (_) {}
  }

  Future<void> cover(String tbl, R r) async {
    final owner = _photos[tbl]!.last;
    await db.transaction((d) async {
      await d.update(
        tbl,
        {'cover': 0},
        where: '$owner=?',
        whereArgs: [r[owner]],
      );
      await d.update(
        tbl,
        {'cover': 1, 'updated': stamp},
        where: 'id=?',
        whereArgs: [r['id']],
      );
    });
    changed();
  }

  Future<void> orderPhotos(String tbl, List<R> order) async {
    await db.transaction((d) async {
      final b = d.batch();
      for (var i = 0; i < order.length; i++) {
        b.update(
          tbl,
          {'sort': i, 'updated': stamp},
          where: 'id=?',
          whereArgs: [order[i]['id']],
        );
      }
      await b.commit(noResult: true);
    });
    changed();
  }

  Future<Set<String>> referenced([DatabaseExecutor? d]) async => {
    for (final k in _photos.keys)
      for (final r in await (d ?? db).query(k, columns: ['path', 'thumb'])) ...{
        s(r, 'path'),
        s(r, 'thumb'),
      },
    for (final r in await (d ?? db).query(certificateTable, columns: ['path']))
      s(r, 'path'),
  };
  Future<void> cleanMedia() async {
    if (_writingPhotos > 0) return;
    final used = await referenced();
    await for (final f in media.list(followLinks: false)) {
      if (_writingPhotos > 0) return;
      if (f is File && !used.contains(p.basename(f.path))) await f.delete();
    }
  }

  Future<int> mediaBytes() async {
    var sum = 0;
    await for (final f in media.list(followLinks: false)) {
      if (f is File) sum += await f.length();
    }
    return sum;
  }

  Future<File> backup(Directory out) async {
    late Set<String> refs;
    final from = active.path;
    final output = p.join(
      out.path,
      'Dollarium-${today()}-${id().substring(0, 6)}.zip',
    );
    final snap = await out.createTemp('doll-snapshot-');
    try {
      final f = File(p.join(from, 'collection.sqlite'));
      await db.transaction((d) async {
        refs = await referenced(d);
        await f.copy(p.join(snap.path, 'collection.sqlite'));
      });
      final databasePath = p.join(snap.path, 'collection.sqlite');
      await Isolate.run(() {
        final enc = ZipFileEncoder()..create(output);
        final hashes = <String, String>{};
        void add(String file, String entry) {
          final f = File(file);
          hashes[entry] = sha256.convert(f.readAsBytesSync()).toString();
          enc.addFileSync(f, entry);
        }

        try {
          add(databasePath, 'collection.sqlite');
          for (final filename in refs) {
            add(p.join(from, 'media', filename), 'media/$filename');
          }
          enc.addArchiveFile(
            ArchiveFile.string(
              'manifest.json',
              jsonEncode({
                'format': 'dollarium',
                'version': 1,
                'schema': schema,
                'files': hashes,
              }),
            ),
          );
        } finally {
          enc.closeSync();
        }
      });
      return File(output);
    } finally {
      await snap.delete(recursive: true);
    }
  }

  Future<void> restore(File archive) async {
    final name = id();
    final staging = Directory(p.join(root.path, name));
    await staging.create();
    final target = staging.path;
    final input = archive.path;
    Database? candidate;
    var committed = false;
    try {
      await Isolate.run(() {
        final stream = InputFileStream(input);
        try {
          final zipped = ZipDecoder().decodeStream(stream, verify: true);
          final manifest = zipped.findFile('manifest.json');
          if (manifest == null || manifest.size > 24 * 1024 * 1024)
            throw const FormatException('Missing manifest');
          final data = jsonDecode(utf8.decode(manifest.content)) as Map;
          if (data['format'] != 'dollarium' ||
              data['version'] != 1 ||
              data['schema'] is! int ||
              (data['schema'] as int) < 1 ||
              (data['schema'] as int) > schema)
            throw const FormatException('Unsupported backup version');
          final hashes = Map<String, String>.from(data['files'] as Map);
          if (!hashes.containsKey('collection.sqlite') ||
              zipped.length != hashes.length + 1)
            throw const FormatException('Incomplete backup');
          Directory(p.join(target, 'media')).createSync();
          for (final entry in hashes.entries) {
            if (entry.key != 'collection.sqlite' &&
                (!entry.key.startsWith('media/') ||
                    !(_photoFilename.hasMatch(entry.key.substring(6)) ||
                        certificateFilename.hasMatch(entry.key.substring(6)))))
              throw const FormatException('Invalid path');
            final file = zipped.findFile(entry.key);
            if (file == null ||
                !file.isFile ||
                file.isSymbolicLink ||
                file.size > 128 * 1024 * 1024)
              throw const FormatException('Invalid entry');
            final bytes = file.content;
            if (sha256.convert(bytes).toString() != entry.value)
              throw const FormatException('Corrupt backup');
            File(p.join(target, entry.key)).writeAsBytesSync(bytes);
            file.closeSync();
          }
        } finally {
          stream.closeSync();
        }
      });
      candidate = await _open(staging);
      if ((await candidate.rawQuery(
                'PRAGMA integrity_check',
              )).first.values.first !=
              'ok' ||
          (await candidate.rawQuery('PRAGMA foreign_key_check')).isNotEmpty)
        throw const FormatException('Invalid database');
      for (final table in [
        ...tracked,
        'doll_tags',
        'wishlist_tags',
        'collection_dolls',
        'app_settings',
      ]) {
        await candidate.query(table, limit: 0);
      }
      for (final filename in await referenced(candidate)) {
        if (!(_photoFilename.hasMatch(filename) ||
                certificateFilename.hasMatch(filename)) ||
            !await File(p.join(target, 'media', filename)).exists())
          throw const FormatException('Missing media');
      }
      // Device authentication cannot transfer to another phone. Preserve this
      // phone's security preference while restoring the portable settings.
      final lock = (await settings())['lock'];
      await candidate.insert('app_settings', {
        'key': 'lock',
        'value': lock == 'true' ? 'true' : 'false',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      final tmp = File(p.join(root.path, 'active.new'));
      await tmp.writeAsString(name, flush: true);
      await tmp.rename(_marker.path);
      final previous = db, old = active;
      db = candidate;
      active = staging;
      committed = true;
      try {
        await previous.close();
        await old.delete(recursive: true);
      } catch (_) {
        /* Collection already switched. */
      }
      changed();
    } finally {
      if (!committed) {
        await candidate?.close();
        await staging.delete(recursive: true);
      }
    }
  }

  Future<void> wipe() async {
    final name = id();
    final staging = Directory(p.join(root.path, name));
    await Directory(p.join(staging.path, 'media')).create(recursive: true);
    final fresh = await _open(staging);
    try {
      final tmp = File(p.join(root.path, 'active.new'));
      await tmp.writeAsString(name, flush: true);
      await tmp.rename(_marker.path);
    } catch (_) {
      await fresh.close();
      await staging.delete(recursive: true);
      rethrow;
    }
    final previous = db, old = active;
    db = fresh;
    active = staging;
    try {
      await previous.close();
      await old.delete(recursive: true);
    } catch (_) {
      /* Collection already switched. */
    }
    changed();
  }
}
