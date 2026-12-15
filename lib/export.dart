import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'model.dart';
import 'store.dart';
import 'ui.dart';

enum Format {
  pdf('PDF · A4', 595.2756, 841.8898),
  printPng('PNG · 2480 × 3508', 2480, 3508),
  social('PNG · 1080 × 1350', 1080, 1350),
  story('PNG · 1080 × 1920', 1080, 1920);

  const Format(this.label, this.width, this.height);
  final String label;
  final double width, height;
  bool get short => this == social || this == story;
  PdfPageFormat get paper => this == pdf || this == printPng
      ? PdfPageFormat.a4
      : PdfPageFormat(540, 540 * height / width);
  double get dpi => this == printPng ? 300 : 144;
}

class PassportOptions {
  final int style;
  final bool card;
  final bool en,
      money,
      notes,
      serial,
      owner,
      timeline,
      logo,
      parts,
      measurements,
      extra,
      details;
  final String? hero;
  final Set<String>? selected;
  final int? accent;
  const PassportOptions({
    this.style = 0,
    this.card = false,
    this.en = false,
    this.money = false,
    this.notes = false,
    this.serial = false,
    this.owner = false,
    this.timeline = false,
    this.logo = true,
    this.parts = true,
    this.measurements = true,
    this.extra = false,
    this.details = true,
    this.hero,
    this.selected,
    this.accent,
  });
}

class Ink {
  final PdfColor paper, text, sub, line, soft;
  Ink(int style, int? accent)
    : paper = PdfColor.fromInt(
        [0xfffafafa, 0xff1d1928, 0xfffaedf1, 0xfff6efdb][style],
      ),
      text = PdfColor.fromInt(
        [0xff222226, 0xfff2eaf7, 0xff4c3444, 0xff422e30][style],
      ),
      sub = PdfColor.fromInt(
        accent ?? [0xff464953, 0xffdfc494, 0xff854e71, 0xff793e4b][style],
      ),
      line = PdfColor.fromInt(
        [0xffb5b6be, 0xff8a748f, 0xffd5aebb, 0xffb09258][style],
      ),
      soft = PdfColor.fromInt(
        [0xffefeff1, 0xff32273d, 0xfffff8fb, 0xffece0c3][style],
      );
}

class PassportDocument {
  final Store db;
  final LibraryData data;
  final pw.Font sans, serif, bold, serifBold;
  PassportDocument._(
    this.db,
    this.data,
    this.sans,
    this.serif,
    this.bold,
    this.serifBold,
  );
  static Future<PassportDocument> open(Store db, LibraryData data) async =>
      PassportDocument._(
        db,
        data,
        pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Regular.ttf')),
        pw.Font.ttf(
          await rootBundle.load('assets/fonts/PlayfairDisplay_400Regular.ttf'),
        ),
        pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Bold.ttf')),
        pw.Font.ttf(
          await rootBundle.load('assets/fonts/PlayfairDisplay_700Bold.ttf'),
        ),
      );
  Future<Uint8List> build(
    List<R> dolls,
    PassportOptions o,
    Format target,
  ) async {
    final doc = pw.Document(
      title: bi(
        o.card || target.short
            ? 'Карточка куклы|Doll card'
            : 'Паспорт куклы|Doll passport',
        o.en,
      ),
      author: 'Dollarium',
    );
    for (final d in dolls) {
      await _add(doc, d, o, target);
    }
    return doc.save();
  }

  Future<Uint8List> profile(
    R record,
    R? photo,
    PassportOptions o,
    Format f,
  ) async {
    final doc = pw.Document(
      title: bi('Паспорт кукольника|Collector card', o.en),
      author: 'Dollarium',
    );
    final cards = data.dolls.where(current).toList();
    final counts = <String, int>{};
    for (final d in cards) {
      final t = data.term(s(d, 'type_id'), o.en);
      if (t.isNotEmpty) counts.update(t, (n) => n + 1, ifAbsent: () => 1);
    }
    final top = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final kinds = cards
        .map((d) => s(d, 'manufacturer_id'))
        .where((x) => x.isNotEmpty)
        .toSet()
        .length;
    final year = record['year'] as int?;
    final name = s(record, 'name');
    final summary = {
      bi('Роль|Role', o.en): bi(s(record, 'role'), o.en),
      '': [
        s(record, 'city'),
        s(record, 'country'),
      ].where((x) => x.isNotEmpty).join(', '),
      bi('Куклы|Dolls', o.en): '${cards.length}',
      bi('Производители|Makers', o.en): '$kinds',
      if (year != null && year <= DateTime.now().year)
        bi('Стаж (лет)|Years collecting', o.en):
            '${DateTime.now().year - year}',
      if (top.isNotEmpty)
        bi('Любимые типы|Favorite types', o.en): top
            .take(3)
            .map((e) => e.key)
            .join(', '),
      for (final k in ['interests', 'social', 'shop', 'portfolio'])
        if (s(record, k).isNotEmpty)
          switch (k) {
            'interests' => bi('Интересы|Interests', o.en),
            'social' => bi('Социальные сети|Social', o.en),
            'shop' => bi('Магазин|Shop', o.en),
            _ => bi('Портфолио|Portfolio', o.en),
          }: s(
            record,
            k,
          ),
    }..removeWhere((_, v) => v.isEmpty);
    await _cover(
      doc,
      o,
      f,
      name.isEmpty ? bi('Коллекционер|Collector', o.en) : name,
      bi('Паспорт кукольника|Collector card', o.en),
      'COLLECTION',
      summary,
      _limit(s(record, 'description'), 380),
      const [],
      await _img(photo),
      null,
    );
    return doc.save();
  }

  static String _limit(String t, int count) => t.runes.length <= count
      ? t
      : '${String.fromCharCodes(t.runes.take(count - 1))}…';
  Future<pw.ImageProvider?> _img(R? r, {bool thumb = false}) async {
    final name = s(r, thumb ? 'thumb' : 'path');
    if (name.isEmpty) return null;
    try {
      final f = File(db.path(name));
      if (!await f.exists()) return null;
      // Kept originals may be in a format the PDF engine does not read. Use the normalized JPEG.
      final actual = name.endsWith('.img') ? File(db.path(s(r, 'thumb'))) : f;
      return pw.MemoryImage(await actual.readAsBytes());
    } catch (_) {
      return null;
    }
  }

  Future<void> _add(
    pw.Document doc,
    R d,
    PassportOptions o,
    Format target,
  ) async {
    String t(String pair) => bi(pair, o.en);
    final rid = s(d, 'id'),
        code = 'DLR · ${s(d, 'id').substring(0, 8).toUpperCase()}';
    final selected = data
        .photosOf(rid)
        .where(
          (p) =>
              o.selected?.contains(p['id']) ??
              !{'certificate', 'mark'}.contains(s(p, 'category')),
        )
        .toList();
    final cover =
        data.photosOf(rid).where((p) => p['id'] == o.hero).firstOrNull ??
        data
            .photosOf(rid)
            .where((p) => !{'certificate', 'mark'}.contains(s(p, 'category')))
            .firstOrNull;
    if (o.card || target.short) {
      await _card(doc, d, o, target, await _img(cover));
      return;
    }
    final second = selected
        .where(
          (p) =>
              p['id'] != cover?['id'] &&
              p['category'] != 'certificate' &&
              p['category'] != 'mark',
        )
        .firstOrNull;
    final head = [
      if (o.details) ...publicFields,
      if (o.serial && s(d, 'serial').trim().isNotEmpty) 'serial',
      if (o.money) ...['valuation', 'sale'],
    ];
    final profile = o.owner ? await db.row('collector_profile', 'owner') : null;
    final costs = Money(data.costs(d), data.currency);
    final info = <String, String>{
      if (s(d, 'serial').trim().isEmpty) t(fields['serial']!): '—',
      for (final k in head)
        if (data.value(d, k, o.en).isNotEmpty)
          t(fields[k]!): data.value(d, k, o.en),
      if (o.owner && s(profile, 'name').isNotEmpty)
        t('Владелец|Owner'): s(profile, 'name'),
      if (o.money && costs.groups.isNotEmpty)
        t('Всего вложено|Total invested'): costs.label(data.currency),
    };
    final showInfo = Map.fromEntries(
      info.entries
          .take(target.short ? 7 : 10)
          .map((e) => MapEntry(e.key, _limit(e.value, 58))),
    );
    final tags = (data.tagsByDoll[rid] ?? {})
        .map((tag) => data.term(tag, o.en))
        .where((v) => v.isNotEmpty)
        .take(7)
        .map((t) => _limit(t, 21))
        .toList();
    final description = o.details ? s(d, 'description') : '';
    await _cover(
      doc,
      o,
      target,
      s(d, 'name'),
      t('Паспорт куклы|Doll passport'),
      code,
      showInfo,
      _limit(description, target.short ? 160 : 290),
      tags,
      await _img(cover),
      await _img(second, thumb: true),
    );
    if (target.short) return;
    final ink = Ink(o.style, o.accent);
    final sections = <pw.Widget>[];
    void section(String title) {
      sections.add(
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 16, bottom: 9),
          child: pw.Text(
            t(title),
            style: pw.TextStyle(font: serifBold, color: ink.text, fontSize: 18),
          ),
        ),
      );
    }

    void rows(Map<String, String> values) {
      sections.addAll(
        values.entries.map(
          (e) => pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 3),
            child: pw.Text(
              '${e.key}  ·  ${_limit(e.value, 450)}',
              style: pw.TextStyle(font: sans, color: ink.text, fontSize: 11),
            ),
          ),
        ),
      );
    }

    void chunks(String source) {
      for (final paragraph in source.split('\n')) {
        final words = paragraph
            .split(RegExp(r'\s+'))
            .expand(
              (w) => w.runes.length > 68
                  ? [
                      for (var i = 0; i < w.runes.length; i += 65)
                        String.fromCharCodes(w.runes.skip(i).take(65)),
                    ]
                  : [w],
            );
        var line = '';
        for (final word in words) {
          if ('$line $word'.length > 390 && line.isNotEmpty) {
            sections.add(
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 4),
                child: pw.Text(
                  line.trim(),
                  style: pw.TextStyle(
                    font: sans,
                    color: ink.text,
                    fontSize: 11,
                  ),
                ),
              ),
            );
            line = '';
          }
          line += '$word ';
        }
        if (line.trim().isNotEmpty)
          sections.add(
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 5),
              child: pw.Text(
                line.trim(),
                style: pw.TextStyle(font: sans, color: ink.text, fontSize: 11),
              ),
            ),
          );
      }
    }

    if (o.details) {
      final rest = {
        ...Map.fromEntries(info.entries.skip(showInfo.length)),
        for (final k in [
          'series',
          'year',
          'edition',
          'gender',
          'age',
          'race_id',
          'color',
          'eyes',
          'hair',
          'condition',
          'ordered',
          'received',
          'country',
          'cert',
          'box',
        ])
          if (data.value(d, k, o.en).isNotEmpty &&
              !info.containsKey(t(fields[k]!)))
            t(fields[k]!): data.value(d, k, o.en),
      };
      if (rest.isNotEmpty) {
        section('Характеристики|Details');
        rows(rest);
      }
      if (description.runes.length > 290) {
        section('Описание|Description');
        chunks(description);
      }
    }
    if (o.notes && s(d, 'notes').isNotEmpty) {
      section('Личные заметки|Private notes');
      chunks(s(d, 'notes'));
    }
    if (o.parts && n(d, 'hybrid') == 1) {
      final entries = await db.rows('doll_parts', key: 'doll_id', value: rid);
      if (entries.isNotEmpty) {
        section('Состав гибрида|Hybrid parts');
        for (final r in entries) {
          rows({
            s(r, 'name'): [
              data.term(s(r, 'manufacturer_id'), o.en),
              s(r, 'mold'),
              data.term(s(r, 'material_id'), o.en),
              s(r, 'color'),
              s(r, 'comment'),
            ].where((v) => v.isNotEmpty).join(' · '),
          });
        }
      }
    }
    if (o.measurements) {
      final entries = await db.rows(
        'doll_measurements',
        key: 'doll_id',
        value: rid,
      );
      if (entries.isNotEmpty) {
        section('Измерения|Measurements');
        for (final r in entries) {
          rows({s(r, 'name'): '${s(r, 'value')} ${s(r, 'unit')}'});
        }
      }
    }
    if (o.timeline) {
      final entries = await db.rows(
        'doll_events',
        key: 'doll_id',
        value: rid,
        order: 'date DESC',
      );
      if (entries.isNotEmpty) {
        section('История|Timeline');
        for (final r in entries) {
          rows({
            s(r, 'date'): s(r, 'name').isEmpty
                ? data.term(s(r, 'kind_id'), o.en)
                : s(r, 'name'),
          });
          chunks(s(r, 'description'));
          if (o.extra)
            for (final ph in await db.rows(
              'event_photos',
              key: 'event_id',
              value: s(r, 'id'),
              order: 'sort',
            )) {
              final img = await _img(ph);
              if (img != null) sections.add(_photo(img, ink, 120));
            }
        }
      }
    }
    if (o.money && data.costs(d).isNotEmpty) {
      section('Расходы|Expenses');
      for (final r in data.costs(d)) {
        rows({
          s(r, 'name').isEmpty
                  ? data.term(s(r, 'category_id'), o.en)
                  : s(r, 'name'):
              '${amount(r['amount'] as int?, s(r, 'currency'))}  ${s(r, 'date')}',
        });
      }
    }
    if (o.extra) {
      final extra = selected.where(
        (r) => r['id'] != cover?['id'] && r['id'] != second?['id'],
      );
      if (extra.isNotEmpty)
        section('Дополнительные фотографии|Additional photographs');
      for (final r in extra) {
        final img = await _img(r);
        if (img == null) continue;
        sections.add(
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 7, bottom: 12),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _photo(img, ink, 210),
                pw.SizedBox(height: 5),
                pw.Text(
                  [
                        t(photoKinds[s(r, 'category')] ?? photoKinds['extra']!),
                        s(r, 'caption'),
                      ]
                      .where((v) => v.isNotEmpty)
                      .map((x) => _limit(x, 130))
                      .join('  ·  '),
                  style: pw.TextStyle(font: sans, color: ink.sub, fontSize: 10),
                ),
              ],
            ),
          ),
        );
      }
    }
    if (sections.isNotEmpty)
      doc.addPage(
        pw.MultiPage(
          pageTheme: _page(target, ink, o.style),
          maxPages: 1000,
          header: (c) => _folio(_limit(s(d, 'name'), 70), code, ink),
          footer: (c) =>
              _folio(o.logo ? 'DOLLARIUM' : '', '${c.pageNumber}', ink),
          build: (c) => sections,
        ),
      );
  }

  Future<void> _card(
    pw.Document doc,
    R doll,
    PassportOptions o,
    Format format,
    pw.ImageProvider? photo,
  ) async {
    String t(String pair) => bi(pair, o.en);
    final ink = Ink(o.style, o.accent);
    final serial = s(doll, 'serial').trim();
    final ordinary = <String, String>{
      for (final k in [
        'manufacturer_id',
        'sculptor',
        'race_id',
        'type_id',
        'mold',
        'scale',
        'height',
      ])
        if (data.value(doll, k, o.en).trim().isNotEmpty)
          t(fields[k]!): _limit(data.value(doll, k, o.en), 54),
      if (serial.isEmpty || o.serial)
        t(fields['serial']!): serial.isEmpty ? '—' : _limit(serial, 54),
    };
    final measured = await db.rows(
      'doll_measurements',
      key: 'doll_id',
      value: s(doll, 'id'),
    );
    final dimensions = <String, String>{
      for (final r
          in measured
              .where(
                (r) =>
                    s(r, 'name').trim().isNotEmpty &&
                    s(r, 'value').trim().isNotEmpty,
              )
              .take(6))
        _limit(bi(s(r, 'name'), o.en), 35): _limit(
          '${s(r, 'value')} ${bi(s(r, 'unit'), o.en)}'.trim(),
          35,
        ),
    };
    final entries = ordinary.entries.toList();
    final split = (entries.length + 1) ~/ 2;
    pw.Widget columns(Map<String, String> left, Map<String, String> right) =>
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(child: _data(left, ink, grid: o.style == 0)),
            if (right.isNotEmpty) ...[
              pw.SizedBox(width: 19),
              pw.Expanded(child: _data(right, ink, grid: o.style == 0)),
            ],
          ],
        );
    final dims = dimensions.entries.toList();
    final half = (dims.length + 1) ~/ 2;
    doc.addPage(
      pw.Page(
        pageTheme: _page(format, ink, o.style),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            _folio(t('КАРТОЧКА КУКЛЫ|DOLL CARD'), '', ink),
            pw.Divider(color: ink.line),
            pw.Text(
              _limit(s(doll, 'name'), 86),
              maxLines: 2,
              style: pw.TextStyle(
                font: o.style == 1 || o.style == 3 ? serifBold : bold,
                color: ink.text,
                fontSize: 31,
              ),
            ),
            pw.SizedBox(height: 12),
            if (photo != null)
              pw.Expanded(
                child: pw.Container(
                  alignment: pw.Alignment.center,
                  padding: const pw.EdgeInsets.all(5),
                  decoration: pw.BoxDecoration(
                    color: ink.soft,
                    border: pw.Border.all(color: ink.line, width: .65),
                    borderRadius: pw.BorderRadius.circular(
                      o.style == 2 ? 10 : 0,
                    ),
                  ),
                  child: pw.Image(photo, fit: pw.BoxFit.contain),
                ),
              ),
            if (photo != null) pw.SizedBox(height: 12),
            if (entries.isNotEmpty)
              columns(
                Map.fromEntries(entries.take(split)),
                Map.fromEntries(entries.skip(split)),
              ),
            if (dims.isNotEmpty) ...[
              pw.SizedBox(height: 10),
              _folio(t('РАЗМЕРЫ|MEASUREMENTS'), '', ink),
              columns(
                Map.fromEntries(dims.take(half)),
                Map.fromEntries(dims.skip(half)),
              ),
            ],
            if (photo == null) pw.Spacer(),
            if (o.logo) _folio('DOLLARIUM', '', ink),
          ],
        ),
      ),
    );
  }

  pw.PageTheme _page(Format f, Ink c, int style) => pw.PageTheme(
    pageFormat: f.paper,
    margin: const pw.EdgeInsets.fromLTRB(36, 33, 36, 32),
    buildBackground: (_) => pw.FullPage(
      ignoreMargins: true,
      child: pw.Container(
        color: c.paper,
        child: style == 0
            ? null
            : pw.Padding(
                padding: const pw.EdgeInsets.all(14),
                child: pw.Container(
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(
                      color: c.line,
                      width: style == 3 ? 1.4 : .75,
                    ),
                    borderRadius: pw.BorderRadius.circular(style == 2 ? 22 : 0),
                  ),
                  child: pw.CustomPaint(
                    painter: (canvas, size) {
                      canvas.setStrokeColor(c.line);
                      canvas.setLineWidth(.65);
                      for (final x in [9.0, size.x - 9])
                        for (final y in [9.0, size.y - 9]) {
                          canvas.moveTo(x - 3, y);
                          canvas.lineTo(x + 3, y);
                          canvas.moveTo(x, y - 3);
                          canvas.lineTo(x, y + 3);
                          if (style == 1) {
                            canvas.moveTo(x - 2, y - 2);
                            canvas.lineTo(x + 2, y + 2);
                            canvas.moveTo(x + 2, y - 2);
                            canvas.lineTo(x - 2, y + 2);
                          }
                        }
                      canvas.strokePath();
                    },
                  ),
                ),
              ),
      ),
    ),
  );
  pw.Widget _folio(String title, String code, Ink c) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 6),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Flexible(
          child: pw.Text(
            title,
            style: pw.TextStyle(
              font: bold,
              fontSize: 9,
              color: c.sub,
              letterSpacing: 1.6,
            ),
          ),
        ),
        pw.Text(
          code,
          style: pw.TextStyle(
            font: sans,
            fontSize: 9,
            color: c.sub,
            letterSpacing: 1.1,
          ),
        ),
      ],
    ),
  );
  pw.Widget _photo(
    pw.ImageProvider image,
    Ink c,
    double height, {
    bool oval = false,
    double radius = 0,
  }) => pw.Container(
    height: height,
    width: double.infinity,
    decoration: pw.BoxDecoration(
      color: c.soft,
      borderRadius: pw.BorderRadius.circular(radius),
      border: pw.Border.all(color: c.line, width: .65),
    ),
    child: oval
        ? pw.ClipOval(child: pw.Image(image, fit: pw.BoxFit.contain))
        : pw.ClipRRect(
            horizontalRadius: radius,
            verticalRadius: radius,
            child: pw.Image(image, fit: pw.BoxFit.contain),
          ),
  );
  pw.Widget _data(
    Map<String, String> values,
    Ink c, {
    bool grid = false,
  }) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      for (final entry in values.entries)
        pw.Container(
          decoration: grid
              ? pw.BoxDecoration(
                  border: pw.Border(
                    bottom: pw.BorderSide(color: c.line, width: .45),
                  ),
                )
              : null,
          padding: const pw.EdgeInsets.symmetric(vertical: 3),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                flex: 5,
                child: pw.Text(
                  entry.key,
                  style: pw.TextStyle(font: sans, color: c.sub, fontSize: 9),
                ),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                flex: 8,
                child: pw.Text(
                  entry.value,
                  style: pw.TextStyle(font: bold, color: c.text, fontSize: 10),
                  maxLines: 2,
                ),
              ),
            ],
          ),
        ),
    ],
  );
  Future<void> _cover(
    pw.Document doc,
    PassportOptions o,
    Format f,
    String name,
    String title,
    String code,
    Map<String, String> data,
    String about,
    List<String> tags,
    pw.ImageProvider? hero,
    pw.ImageProvider? alt,
  ) async {
    final c = Ink(o.style, o.accent);
    final short = f.short;
    final maxH = f.paper.height - 72;
    final mast = _folio(title.toUpperCase(), code, c);
    pw.Widget header({bool centered = false}) => pw.Text(
      _limit(name, 86),
      textAlign: centered ? pw.TextAlign.center : pw.TextAlign.left,
      maxLines: 2,
      style: pw.TextStyle(
        font: o.style == 0 || o.style == 2 ? bold : serifBold,
        fontSize: short ? 34 : 39,
        color: c.text,
        lineSpacing: 3,
      ),
    );
    final facts = _data(data, c, grid: o.style == 0);
    final desc = pw.Text(
      about,
      style: pw.TextStyle(
        font: o.style == 3 ? serif : sans,
        fontSize: 11,
        color: c.text,
      ),
      maxLines: 5,
    );
    final tagged = pw.Wrap(
      spacing: 5,
      runSpacing: 5,
      children: [
        for (final tag in tags)
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: c.line, width: .5),
              borderRadius: pw.BorderRadius.circular(o.style == 0 ? 0 : 8),
            ),
            child: pw.Text(
              tag,
              style: pw.TextStyle(font: sans, color: c.sub, fontSize: 8),
            ),
          ),
      ],
    );
    final logo = _folio(o.logo ? 'DOLLARIUM' : '', o.style == 0 ? '01' : '', c);
    pw.Widget photo(double h, {bool oval = false, double radius = 0}) =>
        hero == null
        ? pw.SizedBox()
        : _photo(hero, c, h, oval: oval, radius: radius);
    pw.Widget info({bool grid = true}) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        if (grid) facts,
        if (about.isNotEmpty) ...[pw.SizedBox(height: 8), desc],
        if (tags.isNotEmpty) ...[pw.SizedBox(height: 10), tagged],
      ],
    );
    final label = pw.Text(
      bi('КОЛЛЕКЦИОННЫЙ ЭКЗЕМПЛЯР|COLLECTION SPECIMEN', o.en),
      style: pw.TextStyle(
        font: bold,
        color: c.sub,
        fontSize: 9,
        letterSpacing: 2,
      ),
    );
    final hasPhoto = hero != null;
    List<pw.Widget> content;
    switch (o.style) {
      case 1:
        content = [
          mast,
          pw.Divider(color: c.line),
          pw.SizedBox(height: 10),
          label,
          pw.SizedBox(height: 6),
          header(),
          pw.SizedBox(height: 13),
          if (hasPhoto) photo(maxH * .39),
          if (hasPhoto) pw.SizedBox(height: 12),
          if (alt == null)
            info()
          else
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(flex: 3, child: info()),
                pw.SizedBox(width: 15),
                pw.Expanded(child: _photo(alt, c, 100)),
              ],
            ),
        ];
      case 2:
        content = [
          mast,
          pw.SizedBox(height: 9),
          pw.Center(child: header(centered: true)),
          pw.SizedBox(height: 12),
          if (hasPhoto)
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Expanded(flex: 5, child: photo(maxH * .37, radius: 19)),
                if (alt != null) ...[
                  pw.SizedBox(width: 10),
                  pw.Expanded(
                    flex: 3,
                    child: _photo(alt, c, maxH * .27, radius: 30),
                  ),
                ],
              ],
            ),
          pw.SizedBox(height: 13),
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              color: c.soft,
              borderRadius: pw.BorderRadius.circular(14),
            ),
            child: info(),
          ),
        ];
      case 3:
        content = [
          mast,
          pw.Divider(color: c.line),
          pw.SizedBox(height: 11),
          pw.Center(child: header(centered: true)),
          pw.SizedBox(height: 17),
          if (!hasPhoto)
            info()
          else
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  flex: 5,
                  child: pw.Column(
                    children: [
                      photo(maxH * .40, oval: true, radius: 90),
                      if (alt != null) ...[
                        pw.SizedBox(height: 10),
                        _photo(alt, c, maxH * .15),
                      ],
                    ],
                  ),
                ),
                pw.SizedBox(width: 21),
                pw.Expanded(
                  flex: 5,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                    children: [
                      label,
                      pw.Divider(color: c.line),
                      info(),
                    ],
                  ),
                ),
              ],
            ),
        ];
      default:
        content = [
          mast,
          pw.Divider(color: c.text, thickness: 1.55),
          pw.SizedBox(height: 12),
          label,
          pw.SizedBox(height: 6),
          header(),
          pw.SizedBox(height: 13),
          if (!hasPhoto)
            info()
          else ...[
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(flex: 6, child: photo(maxH * .45)),
                pw.SizedBox(width: 15),
                pw.Expanded(
                  flex: 5,
                  child: pw.Column(
                    children: [
                      facts,
                      if (alt != null) ...[
                        pw.SizedBox(height: 9),
                        _photo(alt, c, 88),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 12),
            info(grid: false),
          ],
        ];
    }
    doc.addPage(
      pw.Page(
        pageTheme: _page(f, c, o.style),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            ...content,
            pw.Spacer(),
            pw.Divider(color: c.line),
            logo,
          ],
        ),
      ),
    );
  }
}

Future<String?> saveBytes(String name, Uint8List bytes) =>
    FilePicker.platform.saveFile(fileName: name, bytes: bytes);
Future<void> shareBytes(
  BuildContext c,
  String name,
  Uint8List b,
  String mime,
) async {
  final box = c.findRenderObject();
  final rect = box is RenderBox
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(b, name: name, mimeType: mime)],
      fileNameOverrides: [name],
      sharePositionOrigin: rect,
    ),
  );
}

Future<Uint8List> rasterPassport(Uint8List pdf, Format format) async =>
    (await Printing.raster(pdf, pages: [0], dpi: format.dpi).first).toPng();

class ExportPassport extends StatefulWidget {
  final List<R> dolls;
  final R? profile, profilePhoto;
  const ExportPassport({
    super.key,
    required this.dolls,
    this.profile,
    this.profilePhoto,
  });
  @override
  State<ExportPassport> createState() => _ExportState();
}

class _ExportState extends State<ExportPassport> {
  int? theme;
  int? accent;
  Format format = Format.pdf;
  bool card = false;
  bool owner = false,
      money = false,
      serial = false,
      notes = false,
      timeline = false,
      logo = true,
      parts = true,
      measurements = true,
      extra = false,
      details = true;
  String? hero;
  Set<String>? photos;
  Future<Uint8List>? document;
  String? revision;
  bool busy = false;
  @override
  Widget build(BuildContext context) {
    final scope = DataScope.of(context);
    final lang = english(context);
    theme ??=
        int.tryParse(scope.data.prefs['template'] ?? '0')?.clamp(0, 3) ?? 0;
    final profile = widget.profile;
    if (profile != null && format == Format.pdf) format = Format.social;
    final multiple = widget.dolls.length > 1;
    final images = widget.dolls.length == 1
        ? scope.data.photosOf(s(widget.dolls.first, 'id'))
        : const <R>[];
    final key = [
      theme,
      accent,
      format,
      card,
      owner,
      money,
      serial,
      notes,
      timeline,
      logo,
      parts,
      measurements,
      extra,
      details,
      hero,
      photos?.join(','),
      lang,
    ].join('|');
    if (key != revision || document == null) {
      revision = key;
      final opts = PassportOptions(
        style: theme!,
        card: card,
        en: lang,
        money: money,
        notes: notes,
        serial: serial,
        owner: owner,
        timeline: timeline,
        logo: logo,
        parts: parts,
        measurements: measurements,
        extra: extra,
        details: details,
        hero: hero,
        selected: photos,
        accent: accent,
      );
      final chosen = format;
      document = PassportDocument.open(scope.db, scope.data).then(
        (d) => profile != null
            ? d.profile(profile, widget.profilePhoto, opts, chosen)
            : d.build(widget.dolls, opts, chosen),
      );
    }
    final printing = format == Format.pdf;
    Widget toggle(String title, bool selected, ValueChanged<bool> fn) =>
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr(context, title)),
          value: selected,
          onChanged: busy ? null : (v) => setState(() => fn(v)),
        );
    return Scaffold(
      appBar: AppBar(
        title: Text(
          tr(
            context,
            profile != null
                ? 'Карточка коллекционера|Collector card'
                : 'Ателье паспортов|Passport studio',
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
        children: [
          if (profile == null && !multiple) ...[
            Wrap(
              spacing: 8,
              children: [
                for (final isCard in [false, true])
                  ChoiceChip(
                    label: Text(
                      tr(
                        context,
                        isCard
                            ? 'Карточка · 1 страница|Card · 1 page'
                            : 'Паспорт · PDF|Passport · PDF',
                      ),
                    ),
                    selected: card == isCard,
                    onSelected: busy
                        ? null
                        : (_) => setState(() {
                            if (card == isCard) return;
                            card = isCard;
                            format = card ? Format.social : Format.pdf;
                          }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          Text(
            tr(context, 'Оформление|Design'),
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 4,
            children: [
              for (var i = 0; i < templates.length; i++)
                ChoiceChip(
                  label: Text(tr(context, templates[i])),
                  selected: theme == i,
                  onSelected: busy
                      ? null
                      : (_) => setState(() {
                          theme = i;
                          accent = null;
                        }),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (card || profile != null)
            DropdownButtonFormField<Format>(
              key: ValueKey(card),
              initialValue: format,
              decoration: InputDecoration(
                labelText: tr(context, 'Формат|Format'),
              ),
              items: [
                for (final f in Format.values)
                  if (profile == null || f != Format.pdf)
                    DropdownMenuItem(value: f, child: Text(f.label)),
              ],
              onChanged: busy
                  ? null
                  : (f) {
                      if (f != null) setState(() => format = f);
                    },
            ),
          const SizedBox(height: 10),
          Section('Содержимое и приватность|Content & privacy', [
            Row(
              children: [
                Text(tr(context, 'Акцент|Accent')),
                const SizedBox(width: 12),
                Expanded(
                  child: Wrap(
                    spacing: 7,
                    children: [
                      for (final v in <int?>[
                        null,
                        0xff835a91,
                        0xff8d4e66,
                        0xff82642f,
                        0xff467068,
                        0xff5d7191,
                      ])
                        ChoiceChip(
                          selected: accent == v,
                          visualDensity: VisualDensity.compact,
                          label: v == null
                              ? Text(tr(context, 'Авто|Auto'))
                              : CircleAvatar(
                                  radius: 8,
                                  backgroundColor: Color(v),
                                ),
                          onSelected: busy
                              ? null
                              : (_) => setState(() => accent = v),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (profile == null) ...[
              if (images.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  initialValue: hero ?? '',
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: tr(context, 'Основное фото|Main photograph'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(
                        tr(context, 'Обложка паспорта|Passport cover'),
                      ),
                    ),
                    for (final (i, r) in images.indexed)
                      DropdownMenuItem(
                        value: s(r, 'id'),
                        child: Text(
                          '${i + 1} · ${s(r, 'caption').isEmpty ? tr(context, photoKinds[s(r, 'category')] ?? photoKinds['extra']!) : s(r, 'caption')}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: busy
                      ? null
                      : (v) => setState(() => hero = v == '' ? null : v),
                ),
                if (!card && images.length > 1)
                  Wrap(
                    spacing: 6,
                    children: [
                      FilterChip(
                        label: Text(
                          tr(context, 'Дополнительные фото|Additional photos'),
                        ),
                        selected: extra,
                        onSelected: busy
                            ? null
                            : (v) => setState(() => extra = v),
                      ),
                      for (final (i, r) in images.indexed)
                        FilterChip(
                          label: Text('#${i + 1}'),
                          selected:
                              photos?.contains(r['id']) ??
                              (s(r, 'category') != 'certificate' &&
                                  s(r, 'category') != 'mark'),
                          onSelected: busy
                              ? null
                              : (on) => setState(() {
                                  photos ??= {
                                    for (final p in images)
                                      if (s(p, 'category') != 'certificate' &&
                                          s(p, 'category') != 'mark')
                                        s(p, 'id'),
                                  };
                                  on
                                      ? photos!.add(s(r, 'id'))
                                      : photos!.remove(r['id']);
                                }),
                        ),
                    ],
                  ),
              ],
              if (!card) ...[
                toggle(
                  'Характеристики и описание|Details and description',
                  details,
                  (v) => details = v,
                ),
                toggle('Гибридные части|Hybrid parts', parts, (v) => parts = v),
                toggle(
                  'Измерения|Measurements',
                  measurements,
                  (v) => measurements = v,
                ),
                toggle('Имя владельца|Owner name', owner, (v) => owner = v),
                toggle('Стоимость|Amounts', money, (v) => money = v),
                toggle('Личные заметки|Private notes', notes, (v) => notes = v),
                toggle('История куклы|Timeline', timeline, (v) => timeline = v),
              ],
              if (widget.dolls.any((d) => s(d, 'serial').trim().isNotEmpty))
                toggle(
                  'Показывать серийный номер|Show serial number',
                  serial,
                  (v) => serial = v,
                ),
            ],
            toggle('Логотип Dollarium|Dollarium logo', logo, (v) => logo = v),
          ], icon: Icons.tune),
          Text(
            tr(context, 'Предпросмотр|Preview'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 490,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: PdfPreview(
                key: ValueKey(revision),
                build: (_) => document!,
                initialPageFormat: format.paper,
                canChangeOrientation: false,
                canChangePageFormat: false,
                canDebug: false,
                allowPrinting: false,
                allowSharing: false,
                loadingWidget: const Center(child: CircularProgressIndicator()),
                onError: (c, e) => Center(
                  child: Text(
                    tr(
                      c,
                      'Не удалось построить предпросмотр.|Preview could not be generated.',
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 5,
            children: [
              FilledButton.icon(
                onPressed: busy ? null : () => _output('save'),
                icon: const Icon(Icons.download),
                label: Text(tr(context, 'Сохранить|Save')),
              ),
              OutlinedButton.icon(
                onPressed: busy ? null : () => _output('share'),
                icon: const Icon(Icons.share_outlined),
                label: Text(tr(context, 'Поделиться|Share')),
              ),
              if (printing)
                IconButton.outlined(
                  onPressed: busy ? null : () => _output('print'),
                  icon: const Icon(Icons.print_outlined),
                  tooltip: tr(context, 'Печать|Print'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _output(String action) async {
    setState(() => busy = true);
    try {
      final bytes = await document!;
      if (!mounted) return;
      final isPdf = format == Format.pdf;
      final name =
          'Dollarium-${widget.profile != null || card ? 'card' : 'passport'}-${today()}-${widget.dolls.length == 1 ? s(widget.dolls.first, 'id').substring(0, 6) : 'collection'}.${isPdf ? 'pdf' : 'png'}';
      if (action == 'print') {
        await Printing.layoutPdf(name: name, onLayout: (_) => bytes);
        return;
      }
      final output = isPdf ? bytes : await rasterPassport(bytes, format);
      if (!mounted) return;
      if (action == 'share') {
        await shareBytes(
          context,
          name,
          output,
          isPdf ? 'application/pdf' : 'image/png',
        );
      } else if (await saveBytes(name, output) != null && mounted) {
        notice(context, 'Файл сохранён.|File saved.');
      }
    } catch (_) {
      if (mounted)
        notice(
          context,
          'Не удалось экспортировать файл.|Could not export the file.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
