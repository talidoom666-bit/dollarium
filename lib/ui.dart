import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'model.dart';
import 'store.dart';

String tr(BuildContext context, String v) =>
    bi(v, Localizations.localeOf(context).languageCode == 'en');
bool english(BuildContext c) => Localizations.localeOf(c).languageCode == 'en';

class LibraryData {
  final List<R> dolls,
      wishes,
      photos,
      wishPhotos,
      expenses,
      parts,
      tags,
      collectionLinks,
      wishTags,
      certificates;
  final Map<String, List<R>> terms;
  final Map<String, String> prefs;
  final Map<String, R> index;
  final Map<String, List<R>> expensesByDoll = {},
      photosByDoll = {},
      photosByWish = {},
      certificatesByDoll = {};
  final Map<String, Set<String>> tagsByDoll = {},
      tagsByWish = {},
      groupsByDoll = {};
  LibraryData(
    this.dolls,
    this.wishes,
    this.photos,
    this.wishPhotos,
    this.expenses,
    this.parts,
    this.tags,
    this.collectionLinks,
    this.wishTags,
    this.terms,
    this.prefs,
    this.certificates,
  ) : index = {
        for (final d in terms.values)
          for (final r in d) s(r, 'id'): r,
      } {
    for (final r in expenses) {
      expensesByDoll.putIfAbsent(s(r, 'doll_id'), () => []).add(r);
    }
    for (final r in certificates) {
      certificatesByDoll.putIfAbsent(s(r, 'doll_id'), () => []).add(r);
    }
    for (final r in photos) {
      photosByDoll.putIfAbsent(s(r, 'doll_id'), () => []).add(r);
    }
    for (final r in wishPhotos) {
      photosByWish.putIfAbsent(s(r, 'wish_id'), () => []).add(r);
    }
    for (final r in tags) {
      tagsByDoll.putIfAbsent(s(r, 'doll_id'), () => {}).add(s(r, 'tag_id'));
    }
    for (final r in wishTags) {
      tagsByWish.putIfAbsent(s(r, 'wish_id'), () => {}).add(s(r, 'tag_id'));
    }
    for (final r in collectionLinks) {
      groupsByDoll
          .putIfAbsent(s(r, 'doll_id'), () => {})
          .add(s(r, 'collection_id'));
    }
  }
  static Future<LibraryData> load(Store db) async {
    final tables = await Future.wait([
      db.rows('dolls', order: 'created DESC'),
      db.rows('wishlist_items', order: 'created DESC'),
      db.rows('doll_photos', order: 'cover DESC,sort,created'),
      db.rows('wishlist_photos', order: 'cover DESC,sort,created'),
      db.rows('doll_expenses'),
      db.rows('doll_parts'),
      db.rows('doll_tags'),
      db.rows('collection_dolls'),
      db.rows('wishlist_tags'),
      db.rows(certificateTable, order: 'created,id'),
    ]);
    return LibraryData(
      tables[0],
      tables[1],
      tables[2],
      tables[3],
      tables[4],
      tables[5],
      tables[6],
      tables[7],
      tables[8],
      await db.library(),
      await db.settings(),
      tables[9],
    );
  }

  String get currency => prefs['currency'] ?? 'RUB';
  String term(String k, bool en) {
    final r = index[k];
    return en && s(r, 'en').isNotEmpty ? s(r, 'en') : s(r, 'name');
  }

  List<R> costs(R doll) => expensesByDoll[s(doll, 'id')] ?? const [];
  String value(R row, String key, bool en) {
    if (fk.containsKey(key)) return term(s(row, key), en);
    if (key == 'status') return bi(states[s(row, key)] ?? states['owned']!, en);
    if (key == 'valuation' || key == 'sale')
      return row[key] == null
          ? ''
          : amount(row[key] as int, s(row, '${key}_currency'));
    if (key == 'cert' || key == 'box')
      return s(row, key) == 'yes'
          ? bi('Да|Yes', en)
          : s(row, key) == 'no'
          ? bi('Нет|No', en)
          : '';
    return s(row, key);
  }

  List<R> certificatesOf(String doll) => certificatesByDoll[doll] ?? const [];
  List<R> photosOf(String doll) => photosByDoll[doll] ?? const [];
}

class DataScope extends InheritedWidget {
  final Store db;
  final LibraryData data;
  const DataScope({
    super.key,
    required this.data,
    required this.db,
    required super.child,
  });
  static DataScope of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<DataScope>()!;
  @override
  bool updateShouldNotify(DataScope oldWidget) => oldWidget.data != data;
}

ThemeData style(Brightness b) {
  final deep = b == Brightness.dark;
  final surface = deep ? const Color(0xff211e27) : const Color(0xfff5f0e9);
  final tone = deep ? const Color(0xffede5ed) : const Color(0xff2e2832);
  final ink = deep ? const Color(0xffd5b9e6) : const Color(0xff6a547d);
  final colors =
      ColorScheme.fromSeed(
        seedColor: const Color(0xffa28bb8),
        brightness: b,
      ).copyWith(
        surface: surface,
        onSurface: tone,
        onSurfaceVariant: deep
            ? const Color(0xffd1c5d3)
            : const Color(0xff514557),
        primary: ink,
        secondary: deep ? const Color(0xff9cb7aa) : const Color(0xff4c6858),
        surfaceContainerLow: deep
            ? const Color(0xff2a2631)
            : const Color(0xfff0e7e1),
        surfaceContainer: deep
            ? const Color(0xff322c39)
            : const Color(0xffebe1d7),
        surfaceContainerHigh: deep
            ? const Color(0xff3d3443)
            : const Color(0xffe5dcd1),
      );
  final base = ThemeData(
    colorScheme: colors,
    brightness: b,
    fontFamily: deep ? 'Jost' : 'NotoSans',
    useMaterial3: true,
    scaffoldBackgroundColor: surface,
  );
  return base.copyWith(
    textTheme: base.textTheme.copyWith(
      headlineLarge: base.textTheme.headlineLarge?.copyWith(
        fontFamily: deep ? 'Playfair' : 'NotoSans',
        fontSize: 34,
      ),
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontFamily: deep ? 'Playfair' : 'NotoSans',
        fontSize: 28,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontFamily: deep ? 'Playfair' : 'NotoSans',
        fontSize: 21,
      ),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(
        fontSize: 15,
        height: 1.4,
      ),
      bodySmall: base.textTheme.bodySmall?.copyWith(fontSize: 13, height: 1.35),
      labelLarge: base.textTheme.labelLarge?.copyWith(fontSize: 15),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: surface,
      foregroundColor: tone,
      surfaceTintColor: Colors.transparent,
    ),
    dividerTheme: DividerThemeData(
      color: colors.outlineVariant.withValues(alpha: .65),
      space: 20,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      elevation: 0,
      focusElevation: 1,
      hoverElevation: 1,
      highlightElevation: 1,
      backgroundColor: colors.primaryContainer,
      foregroundColor: colors.onPrimaryContainer,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surfaceContainerLow,
      indicatorColor: colors.primaryContainer,
      height: 69,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainerLow,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(
          color: colors.outlineVariant.withValues(alpha: .6),
        ),
      ),
    ),
    cardTheme: CardThemeData(
      color: colors.surfaceContainerLow,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: .55)),
        borderRadius: BorderRadius.circular(17),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      side: BorderSide(color: colors.outlineVariant),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
  );
}

Future<T?> push<T>(BuildContext c, Widget w) =>
    Navigator.of(c).push<T>(MaterialPageRoute(builder: (_) => w));
void notice(BuildContext c, String text) {
  if (!c.mounted) return;
  ScaffoldMessenger.of(c).hideCurrentSnackBar();
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(tr(c, text))));
}

Future<bool> confirm(
  BuildContext c,
  String title,
  String content, {
  String accept = 'Подтвердить|Confirm',
}) async =>
    await showDialog<bool>(
      context: c,
      builder: (c) => AlertDialog(
        title: Text(tr(c, title)),
        content: Text(tr(c, content)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr(c, 'Отмена|Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr(c, accept)),
          ),
        ],
      ),
    ) ??
    false;
Future<String?> askText(
  BuildContext c,
  String label, {
  String initial = '',
  String action = 'Сохранить|Save',
}) => showDialog<String>(
  context: c,
  builder: (_) => _TextDialog(label: label, initial: initial, action: action),
);

class _TextDialog extends StatefulWidget {
  final String label, initial, action;
  const _TextDialog({
    required this.label,
    required this.initial,
    required this.action,
  });
  @override
  State<_TextDialog> createState() => _TD();
}

class _TD extends State<_TextDialog> {
  late final ctl = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr(context, widget.label)),
    content: TextField(
      controller: ctl,
      autofocus: true,
      textCapitalization: TextCapitalization.sentences,
      onSubmitted: (x) {
        if (x.trim().isNotEmpty) Navigator.pop(context, x.trim());
      },
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr(context, 'Отмена|Cancel')),
      ),
      FilledButton(
        onPressed: () {
          if (ctl.text.trim().isNotEmpty)
            Navigator.pop(context, ctl.text.trim());
        },
        child: Text(tr(context, widget.action)),
      ),
    ],
  );
}

class Glyph extends StatelessWidget {
  final Color? color;
  final double? size;
  const Glyph({super.key, this.color, this.size});
  @override
  Widget build(BuildContext c) => Center(
    child: CustomPaint(
      size: Size.square(size ?? 60),
      painter: _GlyphPainter(color ?? Theme.of(c).colorScheme.primary),
    ),
  );
}

class _GlyphPainter extends CustomPainter {
  final Color color;
  _GlyphPainter(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(16, 7, 68, 85),
        const Radius.circular(8),
      ),
      p,
    );
    canvas.drawLine(const Offset(24, 7), const Offset(24, 92), p);
    canvas.drawOval(const Rect.fromLTWH(32, 16, 43, 59), p);
    final face = Path()
      ..moveTo(41, 39)
      ..cubicTo(39, 26, 58, 25, 63, 35)
      ..cubicTo(67, 49, 60, 55, 53, 56)
      ..cubicTo(44, 55, 40, 47, 41, 39)
      ..moveTo(50, 56)
      ..lineTo(49, 62)
      ..lineTo(39, 68)
      ..moveTo(57, 56)
      ..lineTo(58, 62)
      ..lineTo(68, 68)
      ..moveTo(44, 37)
      ..quadraticBezierTo(54, 39, 62, 33)
      ..moveTo(47, 44)
      ..lineTo(50, 44)
      ..moveTo(56, 44)
      ..lineTo(59, 44);
    canvas.drawPath(face, p);
    canvas.drawLine(const Offset(36, 81), const Offset(71, 81), p);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlyphPainter oldDelegate) => color != oldDelegate.color;
}

class LocalPhoto extends StatelessWidget {
  final Store db;
  final R? photo;
  final bool large;
  final BoxFit fit;
  const LocalPhoto(
    this.db,
    this.photo, {
    super.key,
    this.large = false,
    this.fit = BoxFit.cover,
  });
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget empty() => ColoredBox(
      color: colors.surfaceContainerHigh,
      child: Glyph(color: colors.primary.withValues(alpha: .58)),
    );
    final file = s(photo, large ? 'path' : 'thumb');
    if (file.isEmpty) return empty();
    return Image.file(
      File(db.path(file)),
      fit: fit,
      width: double.infinity,
      height: double.infinity,
      cacheWidth: large ? null : 520,
      errorBuilder: (_, _, _) => empty(),
    );
  }
}

class EmptyBox extends StatelessWidget {
  final IconData icon;
  final String title, body;
  final Widget? action;
  const EmptyBox(this.icon, this.title, this.body, {super.key, this.action});
  @override
  Widget build(BuildContext c) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 35),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 43, color: Theme.of(c).colorScheme.primary),
          const SizedBox(height: 14),
          Text(
            tr(c, title),
            textAlign: TextAlign.center,
            style: Theme.of(c).textTheme.titleLarge,
          ),
          const SizedBox(height: 7),
          Text(tr(c, body), textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 15), action!],
        ],
      ),
    ),
  );
}

class Section extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final IconData? icon;
  final bool open;
  const Section(
    this.title,
    this.children, {
    super.key,
    this.icon,
    this.open = false,
  });
  @override
  Widget build(BuildContext c) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Card(
      child: ExpansionTile(
        initiallyExpanded: open,
        maintainState: true,
        shape: const Border(),
        collapsedShape: const Border(),
        leading: icon == null ? null : Icon(icon),
        title: Text(
          tr(c, title),
          style: Theme.of(c).textTheme.titleLarge?.copyWith(fontSize: 17),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(13, 0, 13, 13),
        children: children,
      ),
    ),
  );
}

Widget keyValue(BuildContext c, String label, String value) => value.isEmpty
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                tr(c, label),
                style: TextStyle(
                  color: Theme.of(c).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(flex: 2, child: Text(value)),
          ],
        ),
      );
String dateLabel(BuildContext c, String raw) {
  if (raw.isEmpty) return '';
  final d = DateTime.tryParse(raw);
  if (d == null) return raw;
  final pref = DataScope.of(c).data.prefs['dateFormat'];
  if (pref == 'iso') return iso(d);
  if (pref == 'dots') return DateFormat('dd.MM.yyyy').format(d);
  return DateFormat.yMMMd(english(c) ? 'en' : 'ru').format(d);
}

List<Widget> spaced(List<Widget> widgets) => [
  for (var i = 0; i < widgets.length; i++) ...[
    if (i > 0) const SizedBox(height: 10),
    widgets[i],
  ],
];
