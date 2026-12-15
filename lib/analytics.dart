import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'catalog.dart';
import 'model.dart';
import 'passport.dart';
import 'ui.dart';

const chartModes = {
  'manufacturer_id': 'По производителям|By maker',
  'type_id': 'По типам|By type',
  'material_id': 'По материалам|By material',
  'scale': 'По масштабу|By scale',
  'gender': 'По полу|By gender',
  'race_id': 'По расам|By race',
  'tag': 'По тегам|By tag',
  'status': 'По статусам|By status',
  'part': 'Производители частей|Makers of parts',
  'growth': 'Рост коллекции|Collection growth',
  'acquired': 'Приобретения и продажи|Purchases and sales',
  'spending': 'Расходы по месяцам|Monthly spend',
  'years': 'Расходы по годам|Annual spend',
  'expense': 'Категории расходов|Expense categories',
  'top': 'Самые дорогие куклы|Most expensive dolls',
  'brandSpend': 'Вложения по производителям|Spend by maker',
};

class Bucket {
  final String label;
  final int value;
  final Set<String> dolls;
  final int secondary;
  final bool financial;
  const Bucket(
    this.label,
    this.value,
    this.dolls, {
    this.secondary = 0,
    this.financial = false,
  });
}

class Reports {
  final LibraryData data;
  final Query query;
  final String start, end;
  final bool en;
  Reports(this.data, this.query, this.start, this.end, this.en);
  bool contains(String date) =>
      date.isNotEmpty &&
      (start.isEmpty || date.compareTo(start) >= 0) &&
      (end.isEmpty || date.compareTo(end) <= 0);
  bool get dated => start.isNotEmpty || end.isNotEmpty;
  List<R> get selected => data.dolls
      .where((r) => acceptDoll(r, data, query, onlyActive: false))
      .toList();
  List<R> get actual => selected
      .where((r) => current(r) && (!dated || contains(s(r, 'received'))))
      .toList();
  List<R> get acquisitions => selected
      .where((r) => s(r, 'acquired').isNotEmpty && contains(s(r, 'acquired')))
      .toList();
  List<R> get sales => selected
      .where(
        (r) => s(r, 'status') == 'sold' && (!dated || contains(s(r, 'sold'))),
      )
      .toList();
  List<R> get waiting => selected
      .where(
        (r) =>
            pending.contains(s(r, 'status')) &&
            (!dated || contains(s(r, 'ordered'))),
      )
      .toList();
  List<R> get costs => [
    for (final d in actual)
      for (final r in data.costs(d))
        if (!dated || contains(s(r, 'date'))) r,
  ];
  bool purchaseRow(R r) => expenseGroup(r, data.index) == 'purchase';
  int? perDoll(R d, {bool onlyPurchase = false}) {
    final m = Money(
      data
          .costs(d)
          .where(
            (r) =>
                (!dated || contains(s(r, 'date'))) &&
                (!onlyPurchase || purchaseRow(r)),
          ),
      data.currency,
    );
    return m.unknown == 0 ? m.base : null;
  }

  String average(List<int> amounts) => amount(
    amounts.isEmpty
        ? null
        : (amounts.reduce((a, b) => a + b) / amounts.length).round(),
    data.currency,
  );
  List<Bucket> series(String mode) {
    final grouped = <String, Set<String>>{},
        values = <String, int>{},
        secondary = <String, int>{};
    String t(String x) => bi(x, en);
    void add(String k, String d, int v, {bool second = false}) {
      if (k.isEmpty) return;
      grouped.putIfAbsent(k, () => {}).add(d);
      final out = second ? secondary : values;
      out.update(k, (x) => x + v, ifAbsent: () => v);
    }

    String month(String x) => x.length >= 7 ? x.substring(0, 7) : '';
    final historical = selected;
    final thisCollection = actual;
    final currentIds = thisCollection.map((d) => s(d, 'id')).toSet();
    final historyIds = historical.map((d) => s(d, 'id')).toSet();
    final lookup = {for (final d in historical) s(d, 'id'): d};
    if (mode == 'growth') {
      int balance = 0;
      final dates = <String, Set<String>>{};
      for (final d in historical) {
        final id = s(d, 'id'),
            received = s(d, 'received'),
            out = s(d, 'status') == 'sold'
                ? s(d, 'sold')
                : s(d, 'status') == 'archive'
                ? s(d, 'archived')
                : '';
        if (received.isEmpty) continue;
        if (start.isNotEmpty && received.compareTo(start) < 0) {
          balance++;
        } else if (contains(received)) {
          add(month(received), id, 1);
          dates.putIfAbsent(month(received), () => {});
        }
        if (out.isNotEmpty && out.compareTo(received) >= 0) {
          if (start.isNotEmpty && out.compareTo(start) < 0) {
            balance--;
          } else if (contains(out)) {
            add(month(out), id, -1);
            dates.putIfAbsent(month(out), () => {});
          }
        }
      }
      final months = dates.keys.toList()..sort();
      return [
        for (final key in months)
          Bucket(
            key,
            balance += values[key] ?? 0,
            historical
                .where((r) {
                  final a = month(s(r, 'received'));
                  final state = s(r, 'status');
                  final out = month(
                    s(
                      r,
                      state == 'sold'
                          ? 'sold'
                          : state == 'archive'
                          ? 'archived'
                          : '',
                    ),
                  );
                  return a.isNotEmpty &&
                      a.compareTo(key) <= 0 &&
                      (out.isEmpty ||
                          out.compareTo(a) < 0 ||
                          out.compareTo(key) > 0);
                })
                .map((r) => s(r, 'id'))
                .toSet(),
          ),
      ];
    }
    if (mode == 'acquired') {
      for (final d in acquisitions) {
        add(month(s(d, 'acquired')), s(d, 'id'), 1);
      }
      for (final d in sales.where((r) => contains(s(r, 'sold')))) {
        add(month(s(d, 'sold')), s(d, 'id'), 1, second: true);
      }
    } else if ({'spending', 'years', 'expense', 'brandSpend'}.contains(mode)) {
      for (final r in data.expenses) {
        final owner = s(r, 'doll_id'), date = s(r, 'date');
        if ((mode == 'spending' || mode == 'years')
            ? !historyIds.contains(owner)
            : !currentIds.contains(owner))
          continue;
        if (dated && !contains(date)) continue;
        final v = converted(r, data.currency);
        if (v == null) continue;
        final key = switch (mode) {
          'spending' => month(date),
          'years' => date.length >= 4 ? date.substring(0, 4) : '',
          'expense' => data.term(s(r, 'category_id'), en),
          'brandSpend' => data.term(s(lookup[owner], 'manufacturer_id'), en),
          _ => '',
        };
        add(
          key.isEmpty && (mode == 'expense' || mode == 'brandSpend')
              ? t('Не указано|Not specified')
              : key,
          owner,
          v,
        );
      }
    } else if (mode == 'part') {
      final partOwners = <String, Set<String>>{};
      for (final r in data.parts) {
        final maker = s(r, 'manufacturer_id'), owner = s(r, 'doll_id');
        if (currentIds.contains(owner) &&
            maker.isNotEmpty &&
            n(lookup[owner], 'hybrid') == 1)
          partOwners.putIfAbsent(maker, () => {}).add(owner);
      }
      for (final e in partOwners.entries)
        for (final owner in e.value) {
          add(data.term(e.key, en), owner, 1);
        }
    } else if (mode == 'top') {
      final expensive = <Bucket>[];
      for (final d in thisCollection) {
        final price = perDoll(d);
        if (price != null)
          expensive.add(
            Bucket(s(d, 'name'), price, {s(d, 'id')}, financial: true),
          );
      }
      expensive.sort((a, b) => b.value.compareTo(a.value));
      return expensive.take(20).toList();
    } else {
      for (final d
          in mode == 'status'
              ? historical.where(
                  (d) =>
                      !dated ||
                      contains(s(d, 'received')) ||
                      contains(s(d, 'ordered')) ||
                      contains(s(d, 'sold')) ||
                      contains(s(d, 'archived')),
                )
              : thisCollection) {
        final id = s(d, 'id');
        if (mode == 'tag') {
          for (final tag in data.tagsByDoll[id] ?? {})
            add(data.term(tag, en), id, 1);
        } else {
          final group = data.value(d, mode, en);
          add(group.isEmpty ? t('Не указано|Not specified') : group, id, 1);
        }
      }
    }
    final financial = {
      'spending',
      'years',
      'expense',
      'brandSpend',
    }.contains(mode);
    final out = [
      for (final entry in grouped.entries)
        Bucket(
          entry.key,
          values[entry.key] ?? 0,
          entry.value,
          secondary: secondary[entry.key] ?? 0,
          financial: financial,
        ),
    ];
    if ({'spending', 'years', 'acquired'}.contains(mode)) {
      out.sort((a, b) => a.label.compareTo(b.label));
      return out;
    }
    out.sort((a, b) => b.value.compareTo(a.value));
    return out;
  }
}

class Analytics extends StatefulWidget {
  const Analytics({super.key});
  @override
  State<Analytics> createState() => _Analytics();
}

class _Analytics extends State<Analytics> {
  Query filters = const Query();
  String start = '', end = '', chart = 'manufacturer_id';
  @override
  Widget build(BuildContext c) {
    final data = DataScope.of(c).data, cur = data.currency;
    final report = Reports(data, filters, start, end, english(c)),
        actual = report.actual;
    final count = actual.length,
        mfr = actual
            .map((r) => s(r, 'manufacturer_id'))
            .where((x) => x.isNotEmpty)
            .toSet()
            .length,
        types = actual
            .map((r) => s(r, 'type_id'))
            .where((x) => x.isNotEmpty)
            .toSet()
            .length;
    final known = actual.map(report.perDoll).whereType<int>().toList(),
        knownPurchase = actual
            .map((r) => report.perDoll(r, onlyPurchase: true))
            .whereType<int>()
            .toList();
    final valuations = actual
        .where((r) => r['valuation'] != null)
        .map(
          (r) => <String, Object?>{
            'amount': r['valuation'],
            'currency': r['valuation_currency'],
          },
        );
    final total = Money(report.costs, cur),
        purchase = Money(report.costs.where(report.purchaseRow), cur),
        value = Money(valuations, cur);
    final earliest = actual.where((r) => n(r, 'year') > 0).toList()
      ..sort((a, b) => n(a, 'year').compareTo(n(b, 'year')));
    final oldest = actual.where((r) => s(r, 'received').isNotEmpty).toList()
      ..sort((a, b) => s(a, 'received').compareTo(s(b, 'received')));
    final expensive = report.series('top').firstOrNull;
    final graph = report.series(chart);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(c, 'Аналитика|Analytics')),
        actions: [
          IconButton.filledTonal(
            tooltip: tr(c, 'Фильтры|Filters'),
            icon: Badge(
              isLabelVisible: filters.active,
              child: const Icon(Icons.tune),
            ),
            onPressed: () async {
              final result = await showModalBottomSheet<Query>(
                context: c,
                isScrollControlled: true,
                builder: (_) => CatalogFilters(filters),
              );
              if (result != null && mounted) setState(() => filters = result);
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(17, 5, 17, 26),
        children: [
          Text(
            tr(c, 'Коллекция в цифрах|Collection in numbers'),
            style: Theme.of(c).textTheme.headlineMedium,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 5,
            children: [
              ActionChip(
                avatar: const Icon(Icons.event_outlined, size: 17),
                label: Text(
                  start.isEmpty
                      ? tr(c, 'С любой даты|From any date')
                      : dateLabel(c, start),
                ),
                onPressed: () => _date(true),
              ),
              ActionChip(
                avatar: const Icon(Icons.event_outlined, size: 17),
                label: Text(
                  end.isEmpty
                      ? tr(c, 'По любую дату|To any date')
                      : dateLabel(c, end),
                ),
                onPressed: () => _date(false),
              ),
              if (start.isNotEmpty || end.isNotEmpty)
                ActionChip(
                  label: Text(tr(c, 'Сбросить период|Clear period')),
                  onPressed: () => setState(() {
                    start = '';
                    end = '';
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (c, cons) => Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in {
                  'В коллекции|In collection': count,
                  'Приобретено|Acquired': report.acquisitions.length,
                  'Продано|Sold': report.sales.length,
                  'Ожидается|Expected': report.waiting.length,
                  'Производителей|Makers': mfr,
                  'Типов|Types': types,
                }.entries)
                  SizedBox(
                    width: (cons.maxWidth - 8) / 2,
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(11),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${e.value}',
                              style: Theme.of(c).textTheme.titleLarge,
                            ),
                            Text(tr(c, e.key)),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Section('Финансы коллекции|Collection finances', [
            keyValue(c, 'Стоимость покупки|Purchase cost', purchase.label(cur)),
            keyValue(c, 'Общие вложения|Total invested', total.label(cur)),
            keyValue(
              c,
              'Оценочная стоимость|Appraised value',
              value.label(cur),
            ),
            keyValue(
              c,
              'Средняя стоимость покупки|Average purchase price',
              report.average(knownPurchase),
            ),
            keyValue(
              c,
              'Средние вложения|Average invested',
              report.average(known),
            ),
            keyValue(
              c,
              'Известные цены покупки|Known purchase prices',
              '${knownPurchase.length} / $count',
            ),
            keyValue(
              c,
              'Известные вложения|Known investments',
              '${known.length} / $count',
            ),
            if (total.unknown > 0 || value.unknown > 0)
              Text(
                tr(
                  c,
                  'Суммы без курса не смешиваются. Средние и рейтинги используют только сопоставимые цены.|Amounts without rates are not combined. Averages and rankings use comparable prices only.',
                ),
              ),
          ], icon: Icons.account_balance_wallet_outlined),
          Section('Примечательные экземпляры|Notable specimens', [
            if (expensive != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  tr(c, 'Самая дорогая по вложениям|Largest investment'),
                ),
                subtitle: Text(
                  '${expensive.label} · ${amount(expensive.value, cur)}',
                ),
                onTap: () => push(c, Passport(expensive.dolls.first)),
              ),
            if (earliest.isNotEmpty)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr(c, 'Самая ранняя по выпуску|Earliest release')),
                subtitle: Text(
                  '${s(earliest.first, 'name')} · ${n(earliest.first, 'year')}',
                ),
                onTap: () => push(c, Passport(s(earliest.first, 'id'))),
              ),
            if (oldest.isNotEmpty)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  tr(c, 'Дольше всех в коллекции|Longest in collection'),
                ),
                subtitle: Text(
                  '${s(oldest.first, 'name')} · ${dateLabel(c, s(oldest.first, 'received'))}',
                ),
                onTap: () => push(c, Passport(s(oldest.first, 'id'))),
              ),
            if (expensive == null && earliest.isEmpty && oldest.isEmpty)
              Text(
                tr(
                  c,
                  'Недостаточно данных для сравнения.|Not enough data to compare.',
                ),
              ),
          ], icon: Icons.insights_outlined),
          const SizedBox(height: 5),
          DropdownButtonFormField<String>(
            initialValue: chart,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: tr(c, 'Показать график|Show chart'),
            ),
            items: [
              for (final e in chartModes.entries)
                DropdownMenuItem(
                  value: e.key,
                  child: Text(tr(c, e.value), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => chart = v);
            },
          ),
          if (chart == 'tag')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                tr(
                  c,
                  'У куклы может быть несколько тегов. Столбцы показывают количество, не долю.|Dolls can have multiple tags. Bars show counts, not shares.',
                ),
              ),
            ),
          if (chart == 'acquired')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                tr(
                  c,
                  'Фиолетовый: приобретения. Зелёный: продажи.|Purple: acquisitions. Green: sales.',
                ),
              ),
            ),
          if ({'spending', 'years', 'expense', 'brandSpend'}.contains(chart))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                tr(
                  c,
                  'График показывает только суммы в основной валюте или с указанным курсом.|Chart shows base-currency amounts and expenses with a conversion rate.',
                ),
              ),
            ),
          if (graph.isEmpty)
            const EmptyBox(
              Icons.bar_chart_outlined,
              'Нет данных для графика|No chart data',
              'Заполните паспорта или измените фильтры.|Fill in passports or change the filters.',
            ),
          if (graph.isNotEmpty) ..._bars(c, graph, cur),
        ],
      ),
    );
  }

  Future<void> _date(bool from) async {
    final raw = from ? start : end;
    final result = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(raw) ?? DateTime.now(),
      firstDate: DateTime(1800),
      lastDate: DateTime(2200),
    );
    if (!mounted || result == null) return;
    final v = iso(result);
    if ((from && end.isNotEmpty && v.compareTo(end) > 0) ||
        (!from && start.isNotEmpty && v.compareTo(start) < 0)) {
      notice(
        context,
        'Начало периода должно быть раньше конца.|The start must precede the end.',
      );
      return;
    }
    setState(() {
      if (from) {
        start = v;
      } else {
        end = v;
      }
    });
  }

  List<Widget> _bars(BuildContext c, List<Bucket> b, String cur) {
    final max = b.fold<int>(
      1,
      (x, e) => math.max(x, math.max(e.value, e.secondary)),
    );
    final theme = Theme.of(c);
    return [
      for (final x in b)
        Semantics(
          button: true,
          child: InkWell(
            onTap: x.dolls.isEmpty
                ? null
                : () => push(
                    c,
                    Catalog(
                      embedded: false,
                      initial: Query(values: {'ids': x.dolls.join(',')}),
                    ),
                  ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(x.label)),
                      Text(
                        x.financial
                            ? amount(x.value, cur)
                            : chart == 'acquired'
                            ? '${x.value} / ${x.secondary}'
                            : '${x.value}',
                      ),
                      const Icon(Icons.chevron_right, size: 17),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: LinearProgressIndicator(
                      value: x.value / max,
                      minHeight: 8,
                      backgroundColor: theme.colorScheme.surfaceContainerHigh,
                    ),
                  ),
                  if (chart == 'acquired') ...[
                    const SizedBox(height: 3),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: LinearProgressIndicator(
                        value: x.secondary / max,
                        minHeight: 6,
                        color: theme.colorScheme.secondary,
                        backgroundColor: theme.colorScheme.surfaceContainerHigh,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
    ];
  }
}
