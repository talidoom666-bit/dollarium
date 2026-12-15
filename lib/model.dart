import 'dart:math';

typedef R = Map<String, Object?>;

String s(R? row, String k) => row?[k]?.toString() ?? '';
int n(R? row, String k) => row?[k] as int? ?? 0;
double? number(String value) {
  final v = double.tryParse(value.trim().replaceAll(',', '.'));
  return v != null && v.isFinite ? v : null;
}

String id() {
  final rng = Random.secure();
  return List.generate(
    16,
    (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

String iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String today() => iso(DateTime.now());
String bi(String pair, bool en) =>
    en && pair.contains('|') ? pair.split('|').last : pair.split('|').first;

const photoKinds = {
  'full': 'Полный рост|Full length',
  'portrait': 'Портрет|Portrait',
  'look': 'В образе|Styled',
  'mark': 'Клеймо производителя|Maker’s mark',
  'certificate': 'Сертификат|Certificate',
  'box': 'Упаковка|Packaging',
  'extra': 'Дополнительные|Additional',
};
const states = {
  'owned': 'В коллекции|In collection',
  'preorder': 'Предзаказ|Preorder',
  'waiting': 'Ожидает отправки|Awaiting dispatch',
  'transit': 'В пути|In transit',
  'custom': 'На кастомизации|Being customized',
  'repair': 'На реставрации|Being restored',
  'selling': 'Выставлена на продажу|For sale',
  'sold': 'Продана|Sold',
  'archive': 'В архиве|Archived',
};
const pending = {'preorder', 'waiting', 'transit'};
bool current(R d) => !{'sold', 'archive', ...pending}.contains(s(d, 'status'));
const templates = [
  'Архив|Archive',
  'Мистика|Mystic',
  'Зефир|Marshmallow',
  'Ретро|Retro',
];
const priorities = [
  'Низкий|Low',
  'Средний|Medium',
  'Высокий|High',
  'Мечта|Dream',
];
const measures = [
  'Высота|Height',
  'Обхват головы|Head circumference',
  'Размер парика|Wig size',
  'Размер глаз|Eye size',
  'Обхват шеи|Neck circumference',
  'Ширина плеч|Shoulder width',
  'Обхват груди|Chest',
  'Обхват талии|Waist',
  'Обхват бёдер|Hips',
  'Длина рук|Arm length',
  'Длина ног|Leg length',
  'Длина стопы|Foot length',
  'Ширина стопы|Foot width',
  'Обхват запястья|Wrist',
  'Обхват бедра|Thigh',
];
const fields = {
  'name': 'Имя куклы|Doll name',
  'manufacturer_id': 'Производитель|Maker',
  'mold': 'Молд / модель|Sculpt / model',
  'sculptor': 'Автор / скульптор|Artist / sculptor',
  'series': 'Серия|Series',
  'year': 'Год выпуска|Release year',
  'serial': 'Серийный номер|Serial number',
  'edition': 'Размер тиража|Edition size',
  'type_id': 'Тип куклы|Doll type',
  'material_id': 'Материал|Material',
  'gender': 'Пол|Gender',
  'age': 'Визуальный возраст|Apparent age',
  'race_id': 'Раса|Race',
  'scale': 'Масштаб|Scale',
  'height': 'Высота, см|Height, cm',
  'color': 'Цвет материала|Material color',
  'eyes': 'Цвет глаз|Eye color',
  'hair': 'Цвет волос|Hair color',
  'condition': 'Состояние|Condition',
  'description': 'Описание|Description',
  'notes': 'Личные заметки|Private notes',
  'status': 'Статус|Status',
  'ordered': 'Дата заказа|Ordered',
  'acquired': 'Дата приобретения|Acquired',
  'received': 'Дата получения|Received',
  'vendor': 'Продавец|Seller',
  'url': 'Ссылка|Link',
  'order': 'Номер заказа|Order number',
  'country': 'Страна происхождения|Country of origin',
  'cert': 'Сертификат имеется|Has certificate',
  'box': 'Оригинальная упаковка имеется|Has original box',
  'comment': 'Комментарий|Comment',
  'valuation': 'Текущая оценка|Current valuation',
  'sale': 'Цена продажи|Sale price',
  'sold': 'Дата продажи|Sold on',
  'archived': 'Дата архивации|Archived on',
};
const baseFields = [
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
];
const buyFields = [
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
];
const publicFields = [
  'manufacturer_id',
  'mold',
  'type_id',
  'material_id',
  'scale',
  'height',
  'acquired',
  'sculptor',
  'series',
  'year',
  'condition',
];
const scales = [
  '1/12',
  '1/8',
  '1/6',
  '1/4',
  '1/3',
  '70+',
  '1/2',
  'Нестандартный|Custom',
];
const dicts = {
  'manufacturers': 'Производители|Makers',
  'doll_types': 'Типы кукол|Doll types',
  'materials': 'Материалы|Materials',
  'races': 'Расы|Races',
  'tags': 'Теги|Tags',
  'collections': 'Коллекции|Collections',
  'expense_categories': 'Категории расходов|Expense categories',
  'measurement_types': 'Виды измерений|Measurement types',
  'event_types': 'Типы событий|Event types',
};
const fk = {
  'manufacturer_id': 'manufacturers',
  'type_id': 'doll_types',
  'material_id': 'materials',
  'race_id': 'races',
  'category_id': 'expense_categories',
  'kind_id': 'event_types',
  'measurement_id': 'measurement_types',
};
const expenseGroups = {
  'purchase': 'Покупка куклы|Doll purchase',
  'clothes': 'Одежда и обувь|Clothes and shoes',
  'accessories': 'Аксессуары|Accessories',
  'custom': 'Кастомизация|Customization',
  'other': 'Прочее|Other',
};
String expenseGroup(R row, Map<String, R> index) {
  final saved = s(row, 'bucket');
  if (expenseGroups.containsKey(saved)) return saved;
  return expenseGroupForSeed(index[s(row, 'category_id')]?['seed'] as int?);
}

String expenseGroupForSeed(int? seed) => switch (seed) {
  0 || 1 || 2 => 'purchase',
  3 || 4 => 'clothes',
  5 || 6 || 7 => 'accessories',
  8 || 9 || 10 || 11 => 'custom',
  _ => 'other',
};
const expenseSeeds = [
  'Покупка куклы|Doll purchase',
  'Покупка головы|Head purchase',
  'Покупка тела|Body purchase',
  'Одежда|Clothes',
  'Обувь|Shoes',
  'Парики|Wigs',
  'Глаза|Eyes',
  'Аксессуары|Accessories',
  'Мейкап|Face-up',
  'Блашинг|Blushing',
  'Кастомизация|Customization',
  'Реставрация|Restoration',
  'Доставка|Shipping',
  'Таможенные расходы|Customs',
  'Материалы|Supplies',
  'Прочее|Other',
];
const seeds = {
  'doll_types': [
    'BJD',
    'Fashion Doll',
    'Авторская|Artist doll',
    'Шарнирная|Articulated',
    'Интерьерная|Decorative',
    'Винтажная|Vintage',
    'Антикварная|Antique',
    'Фарфоровая|Porcelain',
    'Reborn',
    'Текстильная|Textile',
    'Игровая|Play doll',
    'Другая|Other',
  ],
  'materials': [
    'Полиуретан|Polyurethane',
    'Пластик|Plastic',
    'ABS',
    'PVC',
    'Фарфор|Porcelain',
    'Полимерная глина|Polymer clay',
    'Текстиль|Textile',
    'Дерево|Wood',
    'Силикон|Silicone',
    'Комбинированный|Composite',
    'Другой|Other',
  ],
  'expense_categories': expenseSeeds,
  'measurement_types': measures,
  'event_types': [
    'Приобретение|Acquisition',
    'Получение|Arrival',
    'Новый образ|New look',
    'Замена глаз|New eyes',
    'Замена парика|New wig',
    'Мейкап|Face-up',
    'Реставрация|Restoration',
    'Ремонт|Repair',
    'Выставка|Exhibition',
    'Фотосессия|Photo shoot',
    'Продажа|Sale',
  ],
};
const currencies = [
  'RUB',
  'USD',
  'EUR',
  'CNY',
  'JPY',
  'KRW',
  'GBP',
  'KWD',
  'CHF',
  'PLN',
  'BYN',
  'KZT',
  'CAD',
  'AUD',
  'UAH',
  'HKD',
  'TWD',
  'THB',
  'SGD',
  'INR',
  'AED',
  'BHD',
  'VND',
  'SEK',
  'NOK',
  'CZK',
  'GEL',
  'TRY',
  'BRL',
  'ILS',
];
int decimals(String c) => {'JPY', 'KRW', 'VND'}.contains(c)
    ? 0
    : {'KWD', 'BHD', 'OMR', 'JOD', 'TND'}.contains(c)
    ? 3
    : 2;
int factor(String c) => pow(10, decimals(c)).toInt();
int? minor(String input, String c) {
  final t = input.trim().replaceAll(' ', '').replaceAll(',', '.');
  if (!RegExp(r'^\d{1,12}(\.\d{1,3})?$').hasMatch(t)) return null;
  final p = t.split('.');
  if (p.length > 1 && p[1].length > decimals(c)) return null;
  return int.parse(p[0]) * factor(c) +
      (p.length > 1 ? int.parse(p[1].padRight(decimals(c), '0')) : 0);
}

String amount(int? value, String c, {bool unit = true}) {
  if (value == null) return '—';
  final f = factor(c);
  final v = value.abs();
  final fraction = (v % f).toString().padLeft(decimals(c), '0');
  return '${value < 0 ? '-' : ''}${v ~/ f}${decimals(c) == 0 ? '' : '.$fraction'}${unit ? ' $c' : ''}';
}

int? converted(R row, String currency) {
  final value = row['amount'] as int?;
  final src = s(row, 'currency');
  if (value == null || src.isEmpty) return null;
  if (src == currency) return value;
  final rate = n(row, 'rate');
  if (rate <= 0 || s(row, 'rate_currency') != currency) return null;
  final numerator =
      BigInt.from(value) * BigInt.from(rate) * BigInt.from(factor(currency));
  final denominator = BigInt.from(factor(src) * 1000000);
  final total = (numerator + denominator ~/ BigInt.two) ~/ denominator;
  return total <= BigInt.from(9007199254740991) ? total.toInt() : null;
}

int? rateMillionths(String input) {
  final t = input.trim().replaceAll(',', '.');
  if (!RegExp(r'^\d{1,8}(\.\d{1,6})?$').hasMatch(t)) return null;
  final p = t.split('.');
  return int.parse(p[0]) * 1000000 +
      (p.length > 1 ? int.parse(p[1].padRight(6, '0')) : 0);
}

class Money {
  final Map<String, int> groups;
  final int? base;
  final int unknown;
  Money(Iterable<R> rows, String currency)
    : groups = {},
      base = _base(rows, currency),
      unknown = rows.where((r) => converted(r, currency) == null).length {
    for (final r in rows) {
      final c = s(r, 'currency');
      final v = r['amount'] as int?;
      if (v != null && c.isNotEmpty)
        groups.update(c, (old) => old + v, ifAbsent: () => v);
    }
  }
  static int? _base(Iterable<R> rows, String c) {
    final values = rows.map((r) => converted(r, c)).whereType<int>().toList();
    return values.isEmpty ? null : values.reduce((a, b) => a + b);
  }

  String label(String currency) => groups.isEmpty
      ? '—'
      : unknown > 0
      ? groups.entries.map((e) => amount(e.value, e.key)).join('  ·  ')
      : amount(base, currency);
}
