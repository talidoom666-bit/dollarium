import 'package:flutter/material.dart';
import 'edit.dart';
import 'export.dart';
import 'model.dart';
import 'passport.dart';
import 'ui.dart';

const filterLabels = {
  'manufacturer_id': 'Производитель|Maker',
  'type_id': 'Тип|Type',
  'material_id': 'Материал|Material',
  'scale': 'Масштаб|Scale',
  'gender': 'Пол|Gender',
  'race_id': 'Раса|Race',
  'status': 'Статус|Status',
  'tag': 'Тег|Tag',
  'collection': 'Коллекция|Group',
};
const sortLabels = {
  'recent': 'Дата добавления|Date added',
  'name': 'Имя|Name',
  'acquired': 'Дата приобретения|Acquisition date',
  'cost': 'Стоимость|Cost',
  'manufacturer_id': 'Производитель|Maker',
  'height': 'Высота|Height',
};

class Query {
  final Map<String, String> values;
  final String sort;
  final bool favorite;
  final int? min, max;
  const Query({
    this.values = const {},
    this.sort = 'recent',
    this.favorite = false,
    this.min,
    this.max,
  });
  bool get active =>
      values.isNotEmpty ||
      favorite ||
      min != null ||
      max != null ||
      sort != 'recent';
}

int? purchase(R d, LibraryData lib) {
  final rows = lib
      .costs(d)
      .where((r) => expenseGroup(r, lib.index) == 'purchase');
  final money = Money(rows, lib.currency);
  return money.unknown == 0 ? money.base : null;
}

bool acceptDoll(R d, LibraryData lib, Query filter, {bool onlyActive = true}) {
  final id = s(d, 'id');
  if (onlyActive &&
      !filter.values.containsKey('status') &&
      {'archive', 'sold'}.contains(s(d, 'status')))
    return false;
  if (filter.favorite && n(d, 'favorite') != 1) return false;
  for (final e in filter.values.entries) {
    if (e.key == 'tag') {
      if (!(lib.tagsByDoll[id]?.contains(e.value) ?? false)) return false;
    } else if (e.key == 'collection') {
      if (!(lib.groupsByDoll[id]?.contains(e.value) ?? false)) return false;
    } else if (e.key == 'part_maker') {
      if (!lib.parts.any(
        (r) => r['doll_id'] == id && r['manufacturer_id'] == e.value,
      ))
        return false;
    } else if (e.key == 'ids') {
      if (!e.value.split(',').contains(id)) return false;
    } else if (s(d, e.key) != e.value)
      return false;
  }
  if (filter.min != null || filter.max != null) {
    final cost = purchase(d, lib);
    if (cost == null ||
        (filter.min != null && cost < filter.min!) ||
        (filter.max != null && cost > filter.max!))
      return false;
  }
  return true;
}

bool matchesDoll(R d, LibraryData lib, String term, bool en) {
  final queries = term
      .toLowerCase()
      .trim()
      .split(RegExp(r'\s+'))
      .where((x) => x.isNotEmpty);
  final str = [
    for (final k in ['name', 'mold', 'description']) s(d, k),
    lib.term(s(d, 'manufacturer_id'), en),
    for (final id in lib.tagsByDoll[s(d, 'id')] ?? {}) lib.term(id, en),
  ].join(' ').toLowerCase();
  return queries.every(str.contains);
}

Map<String, String> filterChoices(String key, LibraryData data, bool en) {
  final dict =
      fk[key] ??
      (key == 'tag'
          ? 'tags'
          : key == 'collection'
          ? 'collections'
          : null);
  if (dict != null)
    return {
      for (final r in data.terms[dict] ?? [])
        s(r, 'id'): data.term(s(r, 'id'), en),
    };
  if (key == 'status') return states.map((k, v) => MapEntry(k, bi(v, en)));
  return {
    for (final id
        in data.dolls.map((r) => s(r, key)).where((v) => v.isNotEmpty).toSet())
      id: id,
  };
}

class Catalog extends StatefulWidget {
  final Query? initial;
  final bool embedded;
  const Catalog({super.key, this.initial, this.embedded = true});
  @override
  State<Catalog> createState() => _Catalog();
}

class _Catalog extends State<Catalog> {
  late Query query = widget.initial ?? const Query();
  String search = '';
  final controller = TextEditingController();
  final Set<String> selected = {};
  bool selecting = false;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final scope = DataScope.of(c),
        data = scope.data,
        db = scope.db,
        en = english(c);
    final listed = data.dolls
        .where(
          (d) =>
              acceptDoll(d, data, query, onlyActive: widget.embedded) &&
              matchesDoll(d, data, search, en),
        )
        .toList();
    int compare(Object? a, Object? b, bool ascending) {
      if (a == null || a == '') return b == null || b == '' ? 0 : 1;
      if (b == null || b == '') return -1;
      final result = a is num && b is num
          ? a.compareTo(b)
          : a.toString().toLowerCase().compareTo(b.toString().toLowerCase());
      return ascending ? result : -result;
    }

    listed.sort((a, b) {
      Object? v(R d) => switch (query.sort) {
        'cost' => purchase(d, data),
        'manufacturer_id' => data.term(s(d, 'manufacturer_id'), en),
        'recent' => s(d, 'created'),
        _ => d[query.sort],
      };
      final value = compare(
        v(a),
        v(b),
        {'name', 'manufacturer_id', 'height'}.contains(query.sort),
      );
      return value == 0 ? compare(a['id'], b['id'], true) : value;
    });
    final cur = data.dolls.where(current).toList();
    final names = cur
        .map((d) => s(d, 'manufacturer_id'))
        .where((x) => x.isNotEmpty)
        .toSet();
    final columnWidth = switch (data.prefs['size']) {
      'small' => 152.0,
      'large' => 224.0,
      _ => 187.0,
    };
    final grid = data.prefs['view'] != 'list';
    final theme = Theme.of(c);
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        title: selecting
            ? Text('${tr(c, 'Выбрано|Selected')} · ${selected.length}')
            : widget.embedded
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Dollarium',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontSize: 29,
                      height: 1,
                    ),
                  ),
                  Text(
                    tr(c, 'ЧАСТНАЯ КОЛЛЕКЦИЯ|PRIVATE COLLECTION'),
                    style: TextStyle(
                      fontSize: 9,
                      letterSpacing: 2.4,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ],
              )
            : Text(tr(c, 'Подборка|Selected dolls')),
        actions: [
          if (selecting) ...[
            IconButton(
              tooltip: tr(c, 'Создать PDF|Create PDF'),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              onPressed: selected.isEmpty
                  ? null
                  : () => push(
                      c,
                      ExportPassport(
                        dolls: listed
                            .where((r) => selected.contains(r['id']))
                            .toList(),
                      ),
                    ),
            ),
            IconButton(
              tooltip: tr(c, 'Закрыть выбор|Close selection'),
              onPressed: () => setState(() {
                selecting = false;
                selected.clear();
              }),
              icon: const Icon(Icons.close),
            ),
          ] else ...[
            IconButton(
              tooltip: tr(c, 'Пакетный экспорт|Batch export'),
              onPressed: listed.isEmpty
                  ? null
                  : () {
                      setState(() => selecting = true);
                      notice(
                        c,
                        'Выбери паспорта, чтобы выгрузить их в один PDF|Select passports to export as one PDF',
                      );
                    },
              icon: const Icon(Icons.library_books_outlined),
            ),
            if (widget.embedded)
              IconButton(
                tooltip: tr(c, 'Настройки|Settings'),
                onPressed: () => Navigator.pushNamed(c, '/settings'),
                icon: const Icon(Icons.settings_outlined),
              ),
          ],
        ],
      ),
      body: CustomScrollView(
        key: PageStorageKey(widget.embedded ? 'catalog' : 'filtered'),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(17, 7, 17, 13),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.embedded)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            _metric(c, 'Куклы|Dolls', cur.length),
                            _metric(c, 'Мастера|Makers', names.length),
                            _metric(
                              c,
                              'Ожидаются|Expected',
                              data.dolls
                                  .where(
                                    (d) => pending.contains(s(d, 'status')),
                                  )
                                  .length,
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (widget.embedded) ...[
                    const SizedBox(height: 10),
                    const FutureAdSlot(),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: controller,
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search),
                            hintText: tr(
                              c,
                              'Имя, молд, тег…|Name, sculpt, tag…',
                            ),
                            suffixIcon: search.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: tr(c, 'Очистить|Clear'),
                                    icon: const Icon(Icons.close),
                                    onPressed: () {
                                      controller.clear();
                                      setState(() => search = '');
                                    },
                                  ),
                          ),
                          onChanged: (v) => setState(() => search = v),
                        ),
                      ),
                      IconButton.filledTonal(
                        tooltip: tr(c, 'Фильтры и сортировка|Filters and sort'),
                        onPressed: () async {
                          final q = await showModalBottomSheet<Query>(
                            context: c,
                            isScrollControlled: true,
                            builder: (_) => CatalogFilters(query),
                          );
                          if (q != null && mounted)
                            setState(() {
                              query = q;
                              selected.clear();
                            });
                        },
                        icon: Badge(
                          isLabelVisible: query.active,
                          child: const Icon(Icons.tune),
                        ),
                      ),
                      IconButton(
                        tooltip: tr(
                          c,
                          grid ? 'Список|List view' : 'Плитка|Grid view',
                        ),
                        onPressed: () =>
                            db.setting('view', grid ? 'list' : 'grid'),
                        icon: Icon(
                          grid
                              ? Icons.view_list_outlined
                              : Icons.grid_view_outlined,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 13),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr(c, 'Каталог|Catalogue'),
                          style: theme.textTheme.headlineMedium,
                        ),
                      ),
                      Text(
                        '${listed.length}',
                        style: theme.textTheme.labelLarge,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (listed.isEmpty)
            SliverToBoxAdapter(
              child: EmptyBox(
                Icons.auto_stories_outlined,
                query.active || search.isNotEmpty
                    ? 'Ничего не найдено|No matches'
                    : 'Первый экспонат|Your first specimen',
                query.active || search.isNotEmpty
                    ? 'Попробуйте изменить поиск или фильтры.|Try another search or change the filters.'
                    : 'Добавьте имя и фото. Остальной паспорт можно заполнить позже.|Add a name and a photo. Fill in the rest later.',
              ),
            ),
          if (listed.isNotEmpty && grid)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(17, 0, 17, 95),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: columnWidth + 10,
                  mainAxisExtent:
                      (columnWidth + 84) *
                      MediaQuery.textScalerOf(c).scale(1).clamp(1, 1.35),
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 12,
                ),
                itemCount: listed.length,
                itemBuilder: (c, i) => _card(c, scope, listed[i], false),
              ),
            ),
          if (listed.isNotEmpty && !grid)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(17, 0, 17, 95),
              sliver: SliverList.builder(
                itemCount: listed.length,
                itemBuilder: (c, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: _card(c, scope, listed[i], true),
                ),
              ),
            ),
        ],
      ),
      floatingActionButton: selecting || !widget.embedded
          ? null
          : FloatingActionButton.extended(
              heroTag: null,
              onPressed: () async {
                final rid = await push<String>(c, const DollEditor());
                if (rid != null && c.mounted) await push(c, Passport(rid));
              },
              icon: const Icon(Icons.add),
              label: Text(tr(c, 'Паспорт|Passport')),
            ),
    );
  }

  Widget _metric(BuildContext c, String text, int count) => Expanded(
    child: Column(
      children: [
        Text(
          '$count',
          style: Theme.of(c).textTheme.titleLarge?.copyWith(fontSize: 23),
        ),
        Text(
          tr(c, text),
          textAlign: TextAlign.center,
          maxLines: 2,
          style: Theme.of(c).textTheme.labelSmall,
        ),
      ],
    ),
  );
  Widget _card(BuildContext c, DataScope scope, R record, bool list) {
    final data = scope.data,
        id = s(record, 'id'),
        cur = data.currency,
        colors = Theme.of(c).colorScheme;
    final cover = data.photosOf(id).firstOrNull;
    final en = english(c),
        maker = data.term(s(record, 'manufacturer_id'), en),
        type = data.term(s(record, 'type_id'), en);
    final cost = Money(
      data
          .costs(record)
          .where((r) => expenseGroup(r, data.index) == 'purchase'),
      cur,
    );
    final info = [
      if (maker.isNotEmpty) maker,
      if (type.isNotEmpty) type,
      if (s(record, 'scale').isNotEmpty)
        s(record, 'scale')
      else if (record['height'] != null)
        '${s(record, 'height')} ${tr(c, 'см|cm')}',
      if (s(record, 'status').isNotEmpty && s(record, 'status') != 'owned')
        data.value(record, 'status', en),
      if (data.prefs['showPrice'] == 'true' && cost.groups.isNotEmpty)
        cost.label(cur),
      if (data.prefs['showTags'] != 'false')
        for (final t in (data.tagsByDoll[id] ?? {}).take(2)) data.term(t, en),
    ];
    final label = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s(record, 'name'),
            style: Theme.of(
              c,
            ).textTheme.titleLarge?.copyWith(fontSize: 17, height: 1.13),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (info.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              info.join('  ·  '),
              style: Theme.of(
                c,
              ).textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
    final art = ClipRRect(
      borderRadius: list
          ? const BorderRadius.horizontal(left: Radius.circular(16))
          : const BorderRadius.vertical(top: Radius.circular(16)),
      child: Hero(tag: 'doll-$id', child: LocalPhoto(scope.db, cover)),
    );
    final icon = IconButton.filledTonal(
      iconSize: 16,
      visualDensity: VisualDensity.compact,
      onPressed: selecting
          ? () => _pick(id)
          : () => scope.db.save('dolls', {
              'id': id,
              'favorite': n(record, 'favorite') == 1 ? 0 : 1,
            }),
      tooltip: tr(c, selecting ? 'Выбрать|Select' : 'Избранное|Favorite'),
      icon: Icon(
        selecting
            ? (selected.contains(id)
                  ? Icons.check_box
                  : Icons.check_box_outline_blank)
            : (n(record, 'favorite') == 1
                  ? Icons.bookmark
                  : Icons.bookmark_border),
      ),
    );
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(17),
        onLongPress: () => setState(() {
          selecting = true;
          selected.add(id);
        }),
        onTap: selecting ? () => _pick(id) : () => push(c, Passport(id)),
        child: list
            ? Row(
                children: [
                  SizedBox(width: 90, height: 90, child: art),
                  Expanded(child: label),
                  icon,
                  const SizedBox(width: 6),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        art,
                        Positioned(top: 4, right: 4, child: icon),
                      ],
                    ),
                  ),
                  label,
                ],
              ),
      ),
    );
  }

  void _pick(String id) => setState(
    () => selected.contains(id) ? selected.remove(id) : selected.add(id),
  );
}

/// A future SDK may supply an actual advertisement here. No placeholder or request.
class FutureAdSlot extends StatelessWidget {
  const FutureAdSlot({super.key});
  @override
  Widget build(BuildContext c) => const SizedBox.shrink();
}

class CatalogFilters extends StatefulWidget {
  final Query initial;
  const CatalogFilters(this.initial, {super.key});
  @override
  State<CatalogFilters> createState() => _Filters();
}

class _Filters extends State<CatalogFilters> {
  late final Map<String, String> values = {...widget.initial.values};
  late bool fav = widget.initial.favorite;
  late String sort = widget.initial.sort;
  final form = GlobalKey<FormState>();
  TextEditingController? low, high;
  @override
  void dispose() {
    low?.dispose();
    high?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final data = DataScope.of(c).data, cur = data.currency;
    low ??= TextEditingController(
      text: widget.initial.min == null
          ? ''
          : amount(widget.initial.min, cur, unit: false),
    );
    high ??= TextEditingController(
      text: widget.initial.max == null
          ? ''
          : amount(widget.initial.max, cur, unit: false),
    );
    Widget dropdown(String k, String label, Map<String, String> choices) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: DropdownButtonFormField<String>(
            key: ValueKey('$k ${values[k] ?? sort}'),
            initialValue: k == 'order'
                ? sort
                : choices.containsKey(values[k])
                ? values[k]
                : '',
            decoration: InputDecoration(labelText: tr(c, label)),
            isExpanded: true,
            items: [
              if (k != 'order')
                DropdownMenuItem(
                  value: '',
                  child: Text(tr(c, 'Любой вариант|Any value')),
                ),
              for (final ch in choices.entries)
                DropdownMenuItem(
                  value: ch.key,
                  child: Text(ch.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() {
              if (k == 'order') {
                sort = v ?? 'recent';
              } else if (v == null || v.isEmpty) {
                values.remove(k);
              } else {
                values[k] = v;
              }
            }),
          ),
        );
    Widget money(TextEditingController ctl, String label) => Expanded(
      child: TextFormField(
        controller: ctl,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: tr(c, label), suffixText: cur),
        validator: (v) => (v ?? '').isEmpty || minor(v!, cur) != null
            ? null
            : tr(c, 'Проверьте сумму|Check amount'),
      ),
    );
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: .89,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            17,
            14,
            17,
            9 + MediaQuery.viewInsetsOf(c).bottom,
          ),
          child: Column(
            children: [
              Text(
                tr(c, 'Фильтры каталога|Catalogue filters'),
                style: Theme.of(c).textTheme.titleLarge,
              ),
              const SizedBox(height: 11),
              Expanded(
                child: Form(
                  key: form,
                  child: ListView(
                    children: [
                      dropdown(
                        'order',
                        'Сортировка|Sort by',
                        sortLabels.map((k, v) => MapEntry(k, tr(c, v))),
                      ),
                      for (final e in filterLabels.entries)
                        dropdown(
                          e.key,
                          e.value,
                          filterChoices(e.key, data, english(c)),
                        ),
                      SwitchListTile(
                        value: fav,
                        onChanged: (v) => setState(() => fav = v),
                        title: Text(tr(c, 'Только избранное|Favorites only')),
                      ),
                      Row(
                        children: [
                          money(low!, 'От|From'),
                          const SizedBox(width: 8),
                          money(high!, 'До|To'),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, const Query()),
                    child: Text(tr(c, 'Сбросить|Reset')),
                  ),
                  FilledButton(
                    onPressed: () {
                      if (!(form.currentState?.validate() ?? false)) return;
                      final min = minor(low!.text, cur),
                          max = minor(high!.text, cur);
                      if (min != null && max != null && min > max) {
                        notice(
                          c,
                          'Минимум больше максимума.|Minimum exceeds maximum.',
                        );
                        return;
                      }
                      Navigator.pop(
                        c,
                        Query(
                          values: {...values},
                          sort: sort,
                          favorite: fav,
                          min: min,
                          max: max,
                        ),
                      );
                    },
                    child: Text(tr(c, 'Применить|Apply')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
