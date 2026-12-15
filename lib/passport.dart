import 'package:flutter/material.dart';
import 'certificates.dart';
import 'edit.dart';
import 'export.dart';
import 'model.dart';
import 'ui.dart';

class Passport extends StatelessWidget {
  final String rid;
  const Passport(this.rid, {super.key});
  @override
  Widget build(BuildContext c) {
    final scope = DataScope.of(c), data = scope.data, db = scope.db;
    final doll = data.dolls.where((r) => r['id'] == rid).firstOrNull;
    if (doll == null)
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyBox(
          Icons.badge_outlined,
          'Паспорт не найден|Passport not found',
          'Возможно, он был удалён.|It may have been deleted.',
        ),
      );
    final photos = data.photosOf(rid), cover = photos.firstOrNull;
    final certificates = data.certificatesOf(rid);
    final show = data.prefs['visible']?.split(',').toSet();
    bool visible(String k) => show == null || show.isEmpty || show.contains(k);
    final essentials = [
      'manufacturer_id',
      'mold',
      'type_id',
      'material_id',
      'scale',
      'height',
    ].where(visible);
    final rest = baseFields.where(
      (k) =>
          !essentials.contains(k) &&
          !{'description', 'notes'}.contains(k) &&
          visible(k),
    );
    final desc = s(doll, 'description'), notes = s(doll, 'notes');
    final theme = Theme.of(c);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(c, 'Паспорт куклы|Doll passport')),
        actions: [
          IconButton(
            onPressed: () => push(c, DollEditor(doll: doll)),
            icon: const Icon(Icons.edit_outlined),
            tooltip: tr(c, 'Редактировать|Edit'),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'copy') {
                final title = await askText(
                  c,
                  'Имя копии|Copy name',
                  initial: '${s(doll, 'name')} (${tr(c, 'копия|copy')})',
                );
                if (title != null) {
                  final copy = await db.duplicate(doll, title);
                  if (c.mounted) await push(c, Passport(copy));
                }
              }
              if (v == 'archive') {
                final arch = s(doll, 'status') == 'archive';
                await db.save('dolls', {
                  'id': rid,
                  'status': arch ? 'owned' : 'archive',
                  'archived': arch ? null : today(),
                });
              }
              if (v == 'delete' &&
                  c.mounted &&
                  await confirm(
                    c,
                    'Удалить паспорт?|Delete passport?',
                    'Будут удалены связанные записи, расходы и история.|Related entries, expenses and history will be removed.',
                    accept: 'Удалить|Delete',
                  )) {
                if (c.mounted) Navigator.pop(c);
                await db.remove('dolls', rid);
              }
            },
            itemBuilder: (c) => [
              PopupMenuItem(
                value: 'copy',
                child: Text(tr(c, 'Дублировать|Duplicate')),
              ),
              PopupMenuItem(
                value: 'archive',
                child: Text(
                  tr(
                    c,
                    s(doll, 'status') == 'archive'
                        ? 'Вернуть из архива|Restore from archive'
                        : 'В архив|Archive',
                  ),
                ),
              ),
              PopupMenuItem(
                value: 'delete',
                child: Text(tr(c, 'Удалить|Delete')),
              ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(17, 0, 17, 28),
        children: [
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(16),
                  ),
                  child: AspectRatio(
                    aspectRatio: 1.55,
                    child: InkWell(
                      onTap: photos.isEmpty
                          ? null
                          : () => push(c, Gallery(rows: photos, initial: 0)),
                      child: Hero(
                        tag: 'doll-$rid',
                        child: LocalPhoto(db, cover, large: true),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(15, 13, 9, 13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'DLR · ${rid.substring(0, 8).toUpperCase()}',
                        style: TextStyle(
                          color: theme.colorScheme.primary,
                          letterSpacing: 2.4,
                          fontSize: 11,
                        ),
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              s(doll, 'name'),
                              style: theme.textTheme.headlineLarge,
                            ),
                          ),
                          IconButton(
                            tooltip: tr(c, 'Избранное|Favorite'),
                            onPressed: () => db.save('dolls', {
                              'id': rid,
                              'favorite': n(doll, 'favorite') == 1 ? 0 : 1,
                            }),
                            icon: Icon(
                              n(doll, 'favorite') == 1
                                  ? Icons.bookmark
                                  : Icons.bookmark_border,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          Chip(
                            label: Text(data.value(doll, 'status', english(c))),
                          ),
                          if (n(doll, 'hybrid') == 1)
                            Chip(label: Text(tr(c, 'Гибрид|Hybrid'))),
                          for (final tid in data.tagsByDoll[rid] ?? <String>{})
                            if (data.term(tid, english(c)).isNotEmpty)
                              Chip(label: Text(data.term(tid, english(c)))),
                          for (final gid
                              in data.groupsByDoll[rid] ?? <String>{})
                            if (data.term(gid, english(c)).isNotEmpty)
                              Chip(
                                avatar: const Icon(
                                  Icons.folder_outlined,
                                  size: 16,
                                ),
                                label: Text(data.term(gid, english(c))),
                              ),
                        ],
                      ),
                      for (final k in essentials)
                        keyValue(
                          c,
                          fields[k]!,
                          data.value(doll, k, english(c)),
                        ),
                      if (desc.isNotEmpty && visible('description')) ...[
                        const Divider(),
                        Text(desc),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (rest.any((k) => data.value(doll, k, english(c)).isNotEmpty))
            Section('Характеристики|Details', [
              for (final k in rest)
                keyValue(c, fields[k]!, data.value(doll, k, english(c))),
            ], icon: Icons.badge_outlined),
          if (notes.isNotEmpty && visible('notes'))
            Section('Личные заметки|Private notes', [
              Align(alignment: Alignment.centerLeft, child: Text(notes)),
            ], icon: Icons.lock_outline),
          if ([
            ...buyFields,
            'sold',
            'archived',
          ].any((k) => s(doll, k).isNotEmpty))
            Section('Приобретение|Acquisition', [
              for (final k in [...buyFields, 'sold', 'archived'])
                if (visible(k))
                  keyValue(
                    c,
                    fields[k]!,
                    const [
                          'ordered',
                          'acquired',
                          'received',
                          'sold',
                          'archived',
                        ].contains(k)
                        ? dateLabel(c, s(doll, k))
                        : data.value(doll, k, english(c)),
                  ),
            ], icon: Icons.inventory_2_outlined),
          if (certificates.isNotEmpty)
            Section(certificatesTitle, [
              for (final cert in certificates)
                CertificateTile(s(cert, 'name'), db.path(s(cert, 'path'))),
            ], icon: Icons.verified_outlined),
          _jump(
            c,
            'Фотографии|Photographs',
            Icons.photo_library_outlined,
            '${photos.length}',
            () => push(
              c,
              Scaffold(
                appBar: AppBar(title: Text(tr(c, 'Фотографии|Photographs'))),
                body: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    Photos(
                      table: 'doll_photos',
                      owner: 'doll_id',
                      ownerId: rid,
                    ),
                  ],
                ),
              ),
            ),
          ),
          _jump(
            c,
            'Финансы|Finances',
            Icons.account_balance_wallet_outlined,
            Money(data.costs(doll), data.currency).label(data.currency),
            () => push(c, Entries('doll_expenses', rid, doll: doll)),
          ),
          _jump(
            c,
            'Измерения|Measurements',
            Icons.straighten_outlined,
            '',
            () => push(c, Entries('doll_measurements', rid)),
          ),
          if (n(doll, 'hybrid') == 1)
            _jump(
              c,
              'Гибридные части|Hybrid parts',
              Icons.extension_outlined,
              '',
              () => push(c, Entries('doll_parts', rid)),
            ),
          _jump(
            c,
            'История куклы|Timeline',
            Icons.history,
            '',
            () => push(c, Entries('doll_events', rid)),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(17, 5, 17, 9),
          child: FilledButton.icon(
            onPressed: () => push(c, ExportPassport(dolls: [doll])),
            icon: const Icon(Icons.ios_share),
            label: Text(
              tr(c, 'Выгрузить паспорт или карточку|Export passport or card'),
            ),
          ),
        ),
      ),
    );
  }

  Widget _jump(
    BuildContext c,
    String text,
    IconData icon,
    String hint,
    VoidCallback go,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Card(
      child: ListTile(
        leading: Icon(icon),
        title: Text(tr(c, text)),
        subtitle: hint.isEmpty ? null : Text(hint),
        trailing: const Icon(Icons.chevron_right),
        onTap: go,
      ),
    ),
  );
}

const entryTitles = {
  'doll_expenses': 'Финансы|Finances',
  'doll_events': 'История|Timeline',
  'doll_measurements': 'Измерения|Measurements',
  'doll_parts': 'Гибридные части|Hybrid parts',
};

class Entries extends StatelessWidget {
  final String table, rid;
  final R? doll;
  const Entries(this.table, this.rid, {super.key, this.doll});
  @override
  Widget build(BuildContext c) {
    final scope = DataScope.of(c);
    return Scaffold(
      appBar: AppBar(title: Text(tr(c, entryTitles[table]!))),
      body: FutureBuilder<List<R>>(
        future: scope.db.rows(
          table,
          key: 'doll_id',
          value: rid,
          order: table == 'doll_events' || table == 'doll_expenses'
              ? 'date DESC,created DESC'
              : 'created',
        ),
        builder: (c, snap) {
          if (snap.hasError)
            return const EmptyBox(
              Icons.error_outline,
              'Не удалось открыть|Could not open',
              'Попробуйте ещё раз.|Try again.',
            );
          if (!snap.hasData)
            return const Center(child: CircularProgressIndicator());
          final items = snap.data!;
          return ListView(
            padding: const EdgeInsets.fromLTRB(17, 4, 17, 90),
            children: [
              if (table == 'doll_expenses') _money(c, scope.data, items),
              if (items.isEmpty)
                const EmptyBox(
                  Icons.note_add_outlined,
                  'Пока нет записей|No entries yet',
                  'Добавляйте только то, что хотите сохранить.|Record only what you want to keep.',
                ),
              for (final r in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 5, 7, 10),
                      child: Column(
                        children: [
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(_name(c, scope.data, r)),
                            subtitle: _sub(c, scope.data, r).isEmpty
                                ? null
                                : Text(_sub(c, scope.data, r)),
                            onTap: () => entryEditor(c, table, rid, r),
                            trailing: PopupMenuButton<String>(
                              onSelected: (v) async {
                                if (v == 'edit')
                                  await entryEditor(c, table, rid, r);
                                if (v == 'delete' &&
                                    c.mounted &&
                                    await confirm(
                                      c,
                                      'Удалить запись?|Delete entry?',
                                      'Отменить это действие нельзя.|This cannot be undone.',
                                      accept: 'Удалить|Delete',
                                    ))
                                  await scope.db.remove(table, s(r, 'id'));
                              },
                              itemBuilder: (c) => [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text(tr(c, 'Редактировать|Edit')),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text(tr(c, 'Удалить|Delete')),
                                ),
                              ],
                            ),
                          ),
                          if (s(r, 'description').isNotEmpty ||
                              s(r, 'comment').isNotEmpty)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                s(r, 'description').isEmpty
                                    ? s(r, 'comment')
                                    : s(r, 'description'),
                              ),
                            ),
                          if (table == 'doll_events' ||
                              table == 'doll_expenses')
                            Photos(
                              table: table == 'doll_events'
                                  ? 'event_photos'
                                  : 'expense_photos',
                              owner: table == 'doll_events'
                                  ? 'event_id'
                                  : 'expense_id',
                              ownerId: s(r, 'id'),
                              categories: {
                                'extra': table == 'doll_events'
                                    ? 'Фотографии события|Event photos'
                                    : 'Фото / чеки|Photos / receipts',
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => entryEditor(c, table, rid, null),
        icon: const Icon(Icons.add),
        label: Text(tr(c, 'Добавить|Add')),
      ),
    );
  }

  String _name(BuildContext c, LibraryData data, R r) {
    if (s(r, 'name').isNotEmpty) return s(r, 'name');
    final k = table == 'doll_events'
        ? 'kind_id'
        : table == 'doll_expenses'
        ? 'category_id'
        : 'measurement_id';
    final value = data.term(s(r, k), english(c));
    return value.isEmpty ? tr(c, 'Запись|Entry') : value;
  }

  String _sub(BuildContext c, LibraryData data, R r) {
    if (table == 'doll_measurements')
      return '${s(r, 'value')} ${tr(c, units[s(r, 'unit')] ?? s(r, 'unit'))}';
    final ccy = s(r, 'currency');
    return [
      if (s(r, 'date').isNotEmpty) dateLabel(c, s(r, 'date')),
      if (r['amount'] != null) amount(r['amount'] as int, ccy),
      if (table == 'doll_expenses' && s(r, 'name').isNotEmpty)
        data.term(s(r, 'category_id'), english(c)),
      if (table == 'doll_events' && s(r, 'name').isNotEmpty)
        data.term(s(r, 'kind_id'), english(c)),
      if (table == 'doll_parts') ...[
        data.term(s(r, 'manufacturer_id'), english(c)),
        s(r, 'mold'),
        data.term(s(r, 'material_id'), english(c)),
        s(r, 'color'),
        if (s(r, 'expense_id').isNotEmpty)
          tr(c, 'Связан с расходом|Linked to an expense'),
      ],
      if (table == 'doll_expenses') ...[s(r, 'vendor'), s(r, 'url')],
    ].where((v) => v.isNotEmpty).join(' · ');
  }

  Widget _money(BuildContext c, LibraryData d, List<R> values) {
    final doll = this.doll;
    final money = Money(values, d.currency);
    final lookup = expenseGroups.entries.where((e) => e.key != 'other');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(c, 'Все вложения|Total invested'),
                style: Theme.of(c).textTheme.titleLarge,
              ),
              Text(
                money.label(d.currency),
                style: Theme.of(c).textTheme.headlineMedium,
              ),
              if (money.unknown > 0)
                Text(
                  tr(
                    c,
                    'Иностранные суммы без курса показаны отдельно.|Foreign amounts without a rate are shown separately.',
                  ),
                ),
              if (values.isNotEmpty) const Divider(),
              for (final e in lookup)
                keyValue(
                  c,
                  e.value,
                  Money(
                    values.where((r) => expenseGroup(r, d.index) == e.key),
                    d.currency,
                  ).label(d.currency),
                ),
              if (doll != null) ...[
                for (final key in ['valuation', 'sale'])
                  keyValue(c, fields[key]!, d.value(doll, key, english(c))),
                keyValue(c, fields['sold']!, dateLabel(c, s(doll, 'sold'))),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

const units = {'cm': 'см|cm', 'mm': 'мм|mm', 'in': 'дюйм|in'};
Future<String?> entryEditor(
  BuildContext c,
  String table,
  String dollId,
  R? item,
) async {
  final scope = DataScope.of(c), data = scope.data, db = scope.db;
  final base = data.currency;
  final isExpense = table == 'doll_expenses';
  final opts = await (table == 'doll_parts'
      ? db.rows('doll_expenses', key: 'doll_id', value: dollId)
      : Future.value(<R>[]));
  if (!c.mounted) return null;
  final initial =
      item ??
      {'date': today(), 'unit': data.prefs['units'] ?? 'cm', 'currency': base};
  final working = Map<String, Object?>.from(initial);
  if (isExpense &&
      s(working, 'rate_currency').isNotEmpty &&
      s(working, 'rate_currency') != data.currency)
    working['rate'] = null;
  if (table == 'doll_parts' && s(working, 'expense_id').isNotEmpty) {
    final exp = opts.where((r) => r['id'] == working['expense_id']).firstOrNull;
    if (exp != null) {
      working['amount'] = exp['amount'];
      working['currency'] = exp['currency'];
    }
  }
  final keys = table == 'doll_expenses'
      ? [
          'category_id',
          'bucket',
          'name',
          'amount',
          'currency',
          'rate',
          'date',
          'vendor',
          'url',
          'comment',
        ]
      : table == 'doll_events'
      ? ['kind_id', 'name', 'date', 'description']
      : table == 'doll_parts'
      ? [
          'name',
          'manufacturer_id',
          'mold',
          'material_id',
          'color',
          'expense_id',
          'amount',
          'currency',
          'comment',
        ]
      : ['measurement_id', 'name', 'value', 'unit'];
  return push(
    c,
    FieldsEditor(
      title: entryTitles[table]!,
      row: working,
      keys: keys,
      labels: {
        'name': table == 'doll_parts'
            ? 'Часть (например, голова)|Part (e.g. head)'
            : 'Название|Name',
        'category_id': 'Категория|Category',
        'bucket': 'Группа для итогов (необязательно)|Summary group (optional)',
        'kind_id': 'Тип события|Event type',
        'measurement_id': 'Вид измерения|Measurement type',
        'value': 'Значение|Value',
        'unit': 'Единица|Unit',
        'date': 'Дата|Date',
        'amount': 'Сумма|Amount',
        'currency': 'Валюта|Currency',
        'rate':
            'Курс: 1 единица → ${data.currency}|Rate: 1 unit → ${data.currency}',
        'expense_id': 'Связать с расходом|Link to expense',
      },
      linkedTerms: keys.where(fk.containsKey).toSet(),
      dates: keys.contains('date') ? {'date'} : {},
      numbers: keys.contains('value') ? {'value'} : {},
      requiredKeys: table == 'doll_measurements'
          ? {'measurement_id', 'value', 'unit'}
          : table == 'doll_parts'
          ? {'name'}
          : table == 'doll_events'
          ? {'kind_id', 'date'}
          : {'category_id', 'amount', 'currency', 'date'},
      multiline: {'description', 'comment'},
      moneyFields: keys.contains('amount') ? {'amount'} : {},
      moneyCurrency: data.currency,
      choices: {
        if (isExpense) 'bucket': expenseGroups,
        if (keys.contains('currency'))
          'currency': {for (final cur in currencies) cur: cur},
        if (keys.contains('unit')) 'unit': units,
        if (table == 'doll_parts')
          'expense_id': {
            for (final r in opts)
              s(
                r,
                'id',
              ): '${s(r, 'name').isEmpty ? data.term(s(r, 'category_id'), english(c)) : s(r, 'name')} · ${amount(r['amount'] as int?, s(r, 'currency'))}',
          },
      },
      groups: (c, field, values, update) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...spaced(
            keys
                .where(
                  (k) =>
                      !(table == 'doll_parts' &&
                          s(values, 'expense_id').isNotEmpty &&
                          {'amount', 'currency'}.contains(k)) &&
                      !(k == 'rate' && s(values, 'currency') == data.currency),
                )
                .map(field)
                .toList(),
          ),
          if (table == 'doll_parts')
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                tr(
                  c,
                  'Стоимость части не добавляется в расходы повторно.|Part prices are not added to expenses twice.',
                ),
              ),
            ),
          if (isExpense && s(values, 'currency') != data.currency)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                tr(
                  c,
                  'Если курс неизвестен, сумма останется в исходной валюте.|If the rate is unknown, the amount stays in its original currency.',
                ),
              ),
            ),
        ],
      ),
      onSave: (r) {
        final ownFields = table == 'doll_expenses'
            ? [
                'category_id',
                'name',
                'amount',
                'currency',
                'rate',
                'date',
                'comment',
                'vendor',
                'url',
              ]
            : table == 'doll_events'
            ? ['kind_id', 'name', 'date', 'description']
            : table == 'doll_parts'
            ? [
                'name',
                'manufacturer_id',
                'mold',
                'material_id',
                'color',
                'amount',
                'currency',
                'expense_id',
                'comment',
              ]
            : ['measurement_id', 'name', 'value', 'unit'];
        return db.save(table, {
          'id': item?['id'],
          'doll_id': dollId,
          for (final k in ownFields) k: r[k],
          if (table == 'doll_measurements' && s(r, 'name').isEmpty)
            'name': data.term(s(r, 'measurement_id'), english(c)),
          if (isExpense)
            'bucket': s(r, 'bucket').isNotEmpty
                ? s(r, 'bucket')
                : expenseGroup(r, data.index),
          if (isExpense) 'rate_currency': data.currency,
          if (isExpense && s(r, 'currency') == data.currency) 'rate': null,
          if (table == 'doll_parts' && s(r, 'expense_id').isNotEmpty) ...{
            'amount': null,
            'currency': null,
          },
        });
      },
    ),
  );
}
