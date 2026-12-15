import 'package:flutter/material.dart';
import 'edit.dart';
import 'model.dart';
import 'passport.dart';
import 'ui.dart';

class Wishes extends StatelessWidget {
  const Wishes({super.key});
  @override
  Widget build(BuildContext c) {
    final scope = DataScope.of(c), d = scope.data;
    final money = Money(d.wishes, d.currency);
    return Scaffold(
      appBar: AppBar(title: Text(tr(c, 'Список желаний|Wishlist'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(17, 5, 17, 90),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    tr(c, 'Планы на коллекцию|Collection plans'),
                    style: Theme.of(c).textTheme.titleLarge,
                  ),
                  keyValue(
                    c,
                    'Стоимость желаний|Wishlist cost',
                    money.label(d.currency),
                  ),
                  keyValue(
                    c,
                    'Накоплено|Saved',
                    Money(
                      d.wishes.map((r) => {...r, 'amount': r['saved']}),
                      d.currency,
                    ).label(d.currency),
                  ),
                  if (money.unknown > 0)
                    Text(
                      tr(
                        c,
                        'Без курса валюты не складываются.|Currencies without a rate are shown separately.',
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (d.wishes.isEmpty)
            const EmptyBox(
              Icons.favorite_border,
              'Пока без желаний|No wishes yet',
              'Сохраните куклу, на которую положили глаз.|Save the next doll you have your eye on.',
            ),
          for (final r in d.wishes)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Card(
                child: ListTile(
                  leading: SizedBox.square(
                    dimension: 52,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: LocalPhoto(
                        scope.db,
                        d.photosByWish[s(r, 'id')]?.firstOrNull,
                      ),
                    ),
                  ),
                  title: Text(
                    s(r, 'name'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      d.term(s(r, 'manufacturer_id'), english(c)),
                      tr(c, priorities[n(r, 'priority').clamp(0, 3)]),
                      if (r['amount'] != null)
                        amount(r['amount'] as int, s(r, 'currency')),
                    ].where((x) => x.isNotEmpty).join(' · '),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => push(c, Wish(s(r, 'id'))),
                ),
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () async {
          final id = await wishEditor(c, null);
          if (id != null && c.mounted) await push(c, Wish(id));
        },
        icon: const Icon(Icons.add),
        label: Text(tr(c, 'Желание|Wish')),
      ),
    );
  }
}

class Wish extends StatelessWidget {
  final String id;
  const Wish(this.id, {super.key});
  @override
  Widget build(BuildContext c) {
    final scope = DataScope.of(c), d = scope.data, db = scope.db;
    final wish = d.wishes.where((r) => r['id'] == id).firstOrNull;
    if (wish == null) return const Scaffold();
    final costs = wish['amount'] as int?,
        saved = wish['saved'] as int?,
        cur = s(wish, 'currency');
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(c, 'Желание|Wish')),
        actions: [
          IconButton(
            onPressed: () => wishEditor(c, wish),
            icon: const Icon(Icons.edit_outlined),
            tooltip: tr(c, 'Редактировать|Edit'),
          ),
          IconButton(
            onPressed: () async {
              if (await confirm(
                c,
                'Удалить желание?|Delete wish?',
                'Паспорт куклы не будет затронут.|This will not affect any doll passport.',
                accept: 'Удалить|Delete',
              )) {
                if (c.mounted) Navigator.pop(c);
                await db.remove('wishlist_items', id);
              }
            },
            icon: const Icon(Icons.delete_outline),
            tooltip: tr(c, 'Удалить|Delete'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(17, 4, 17, 26),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(15),
            child: AspectRatio(
              aspectRatio: 1.65,
              child: LocalPhoto(db, d.photosByWish[id]?.firstOrNull),
            ),
          ),
          const SizedBox(height: 10),
          Text(s(wish, 'name'), style: Theme.of(c).textTheme.headlineLarge),
          keyValue(
            c,
            'Производитель|Maker',
            d.term(s(wish, 'manufacturer_id'), english(c)),
          ),
          keyValue(c, 'Модель|Model', s(wish, 'mold')),
          keyValue(
            c,
            'Приоритет|Priority',
            tr(c, priorities[n(wish, 'priority').clamp(0, 3)]),
          ),
          keyValue(c, 'Цена|Price', costs == null ? '' : amount(costs, cur)),
          keyValue(
            c,
            'Накоплено|Saved',
            saved == null ? '' : amount(saved, cur),
          ),
          if (costs != null && costs > 0 && saved != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: LinearProgressIndicator(
                value: (saved / costs).clamp(0, 1),
                semanticsLabel: tr(c, 'Прогресс накоплений|Savings progress'),
              ),
            ),
          keyValue(c, 'Магазин|Shop', s(wish, 'url')),
          if (s(wish, 'description').isNotEmpty) Text(s(wish, 'description')),
          Wrap(
            spacing: 6,
            children: [
              for (final tid in d.tagsByWish[id] ?? {})
                Chip(label: Text(d.term(tid, english(c)))),
            ],
          ),
          const SizedBox(height: 10),
          Photos(
            table: 'wishlist_photos',
            owner: 'wish_id',
            ownerId: id,
            categories: const {'extra': 'Фотографии|Photos'},
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: FilledButton.icon(
            onPressed: () async {
              final action = await showDialog<(bool, bool)>(
                context: c,
                builder: (c) => _Convert(costs != null),
              );
              if (action == null || !c.mounted) return;
              try {
                final rid = await db.acquire(
                  wish,
                  pay: action.$2,
                  received: action.$1 ? today() : null,
                );
                if (c.mounted)
                  Navigator.of(c).pushReplacement(
                    MaterialPageRoute(builder: (_) => Passport(rid)),
                  );
              } catch (_) {
                if (c.mounted)
                  notice(
                    c,
                    'Не удалось создать паспорт.|Could not create a passport.',
                  );
              }
            },
            icon: const Icon(Icons.check),
            label: Text(tr(c, 'Приобретена|Acquired')),
          ),
        ),
      ),
    );
  }
}

class _Convert extends StatefulWidget {
  final bool hasCost;
  const _Convert(this.hasCost);
  @override
  State<_Convert> createState() => _ConvertState();
}

class _ConvertState extends State<_Convert> {
  bool received = false, pay = false;
  @override
  Widget build(BuildContext c) => AlertDialog(
    title: Text(tr(c, 'Перевести в коллекцию?|Move to collection?')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          tr(
            c,
            'Фото, описание и теги перейдут в паспорт.|Photos, description and tags will move to the passport.',
          ),
        ),
        CheckboxListTile(
          value: received,
          onChanged: (v) => setState(() => received = v ?? false),
          title: Text(tr(c, 'Уже получена|Already received')),
        ),
        if (widget.hasCost)
          CheckboxListTile(
            value: pay,
            onChanged: (v) => setState(() => pay = v ?? false),
            title: Text(
              tr(
                c,
                'Записать указанную цену как расход|Record the listed price as an expense',
              ),
            ),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(c),
        child: Text(tr(c, 'Отмена|Cancel')),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(c, (received, pay)),
        child: Text(tr(c, 'Создать паспорт|Create passport')),
      ),
    ],
  );
}

Future<String?> wishEditor(BuildContext c, R? wish) {
  final scope = DataScope.of(c), data = scope.data;
  final tags = {...?data.tagsByWish[s(wish, 'id')]};
  final values = wish == null
      ? <String, Object?>{'priority': '1', 'currency': data.currency}
      : (<String, Object?>{
          ...wish,
          'priority': s(wish, 'priority'),
          'rate': s(wish, 'rate_currency') == data.currency
              ? wish['rate']
              : null,
        });
  return push(
    c,
    FieldsEditor(
      title: 'Желание|Wish',
      row: values,
      keys: [
        'name',
        'manufacturer_id',
        'mold',
        'priority',
        'currency',
        'amount',
        'saved',
        'rate',
        'url',
        'description',
      ],
      labels: {
        'name': 'Название|Name',
        'priority': 'Приоритет|Priority',
        'currency': 'Валюта|Currency',
        'amount': 'Плановая цена|Target price',
        'saved': 'Накоплено|Saved',
        'rate':
            'Курс: 1 единица → ${data.currency}|Rate: 1 unit → ${data.currency}',
      },
      linkedTerms: {'manufacturer_id'},
      moneyFields: {'amount', 'saved'},
      moneyCurrency: data.currency,
      multiline: {'description'},
      requiredKeys: {'name', 'currency'},
      choices: {
        'priority': {for (final (i, p) in priorities.indexed) '$i': p},
        'currency': {for (final cur in currencies) cur: cur},
      },
      groups: (c, field, cur, update) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...spaced(
            [
              'name',
              'manufacturer_id',
              'mold',
              'priority',
              'currency',
              'amount',
              'saved',
              if (s(cur, 'currency') != data.currency) 'rate',
              'url',
              'description',
            ].map(field).toList(),
          ),
          PickTerms(
            'tags',
            tags,
            onChange: (ids) {
              tags
                ..clear()
                ..addAll(ids);
              update('_tagsPending', ids.join(','));
            },
          ),
        ],
      ),
      onSave: (r) => scope.db.saveRecord('wishlist_items', {
        if (wish != null) 'id': wish['id'],
        for (final k in [
          'name',
          'manufacturer_id',
          'mold',
          'currency',
          'amount',
          'saved',
          'description',
          'url',
        ])
          k: r[k],
        'priority': int.tryParse(s(r, 'priority')) ?? 1,
        'rate': s(r, 'currency') == data.currency ? null : r['rate'],
        'rate_currency': data.currency,
      }, tags),
    ),
  );
}
