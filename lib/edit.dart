import 'dart:io';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'certificates.dart';
import 'package:image_picker/image_picker.dart';
import 'model.dart';
import 'store.dart';
import 'ui.dart';

Future<XFile?> pickOne(BuildContext c) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: c,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(tr(c, 'Из галереи|From gallery')),
            onTap: () => Navigator.pop(c, ImageSource.gallery),
          ),
          ListTile(
            leading: const Icon(Icons.camera_alt_outlined),
            title: Text(tr(c, 'Камера|Camera')),
            onTap: () => Navigator.pop(c, ImageSource.camera),
          ),
        ],
      ),
    ),
  );
  return source == null ? null : ImagePicker().pickImage(source: source);
}

class FieldsEditor extends StatefulWidget {
  final String title;
  final R? row;
  final List<String> keys;
  final Map<String, String> labels;
  final Map<String, Map<String, String>> choices;
  final Set<String> dates, numbers, multiline, requiredKeys, linkedTerms;
  final String? moneyCurrency;
  final Set<String> moneyFields;
  final Future<String> Function(R) onSave;
  final bool blocked;
  final Widget Function(
    BuildContext c,
    Widget Function(String) field,
    R current,
    void Function(String, Object?) update,
  )?
  groups;
  const FieldsEditor({
    super.key,
    required this.title,
    required this.keys,
    required this.onSave,
    this.blocked = false,
    this.row,
    this.labels = const {},
    this.choices = const {},
    this.dates = const {},
    this.numbers = const {},
    this.multiline = const {},
    this.requiredKeys = const {},
    this.linkedTerms = const {},
    this.moneyCurrency,
    this.moneyFields = const {},
    this.groups,
  });
  @override
  State<FieldsEditor> createState() => _FieldsEditor();
}

class _FieldsEditor extends State<FieldsEditor> {
  final form = GlobalKey<FormState>();
  late final R data = {...?widget.row};
  late final R baseline = {...data};
  final text = <String, TextEditingController>{};
  bool busy = false, leave = false;
  bool get dirty =>
      data.entries.any((e) => e.value != baseline[e.key]) ||
      text.entries.any((e) => e.value.text.trim() != _initial(e.key, baseline));
  String _currency([R? r]) => s(r ?? data, 'currency').isEmpty
      ? (widget.moneyCurrency ?? 'RUB')
      : s(r ?? data, 'currency');
  String _initial(String k, R r) {
    if (widget.moneyFields.contains(k)) {
      final valuation = k == 'valuation' || k == 'sale';
      final c = valuation
          ? (s(r, '${k}_currency').isEmpty
                ? _currency(r)
                : s(r, '${k}_currency'))
          : _currency(r);
      return r[k] == null ? '' : amount(r[k] as int, c, unit: false);
    }
    if (k == 'rate') {
      final v = n(r, k);
      return v <= 0 ? '' : (v / 1000000).toString();
    }
    return s(r, k);
  }

  @override
  void dispose() {
    for (final c in text.values) {
      c.dispose();
    }
    super.dispose();
  }

  void update(String k, Object? v) {
    if (v is String && text[k] != null && text[k]!.text != v) text[k]!.text = v;
    setState(() => data[k] = v);
  }

  Future<void> save() async {
    if (busy || widget.blocked || !(form.currentState?.validate() ?? false))
      return;
    final result = {...data};
    for (final entry in text.entries) {
      final k = entry.key, v = entry.value.text.trim();
      if (widget.moneyFields.contains(k)) {
        final own = k == 'valuation' || k == 'sale';
        final c = own && s(data, '${k}_currency').isNotEmpty
            ? s(data, '${k}_currency')
            : _currency();
        result[k] = v.isEmpty ? null : minor(v, c);
        if (own) result['${k}_currency'] = v.isEmpty ? null : c;
      } else if (k == 'rate') {
        result[k] = rateMillionths(v);
      } else if (widget.numbers.contains(k)) {
        result[k] = ints.contains(k) ? int.tryParse(v) : number(v);
      } else {
        result[k] = v.isEmpty ? null : v;
      }
    }
    setState(() => busy = true);
    try {
      final id = await widget.onSave(result);
      if (mounted) {
        leave = true;
        Navigator.pop(context, id);
      }
    } catch (e) {
      if (mounted)
        notice(
          context,
          'Не удалось сохранить. Проверьте поля и свободное место.|Could not save. Check the fields and free space.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(String k) {
    final dataScope = DataScope.of(context);
    final library = dataScope.data;
    final title = tr(context, widget.labels[k] ?? fields[k] ?? k);
    if (widget.linkedTerms.contains(k)) {
      final dict = fk[k]!;
      return Row(
        children: [
          Expanded(
            child: _drop(k, title, {
              for (final r in library.terms[dict]!)
                s(r, 'id'): library.term(s(r, 'id'), english(context)),
            }),
          ),
          IconButton(
            tooltip: tr(context, 'Новое значение|New value'),
            onPressed: () async {
              final name = await askText(context, dicts[dict]!);
              if (name == null) return;
              try {
                final v = await dataScope.db.term(dict, name);
                if (mounted) update(k, v);
              } catch (_) {
                if (mounted)
                  notice(
                    context,
                    'Не удалось добавить значение.|Could not add value.',
                  );
              }
            },
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      );
    }
    if (widget.choices.containsKey(k)) {
      final opts = widget.choices[k]!.map(
        (i, label) => MapEntry(i, tr(context, label)),
      );
      return _drop(k, title, opts);
    }
    if (widget.dates.contains(k)) {
      return Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () async {
                final initial = DateTime.tryParse(s(data, k)) ?? DateTime.now();
                final d = await showDatePicker(
                  context: context,
                  initialDate: initial,
                  firstDate: DateTime(1800),
                  lastDate: DateTime(2200),
                );
                if (d != null && mounted) update(k, iso(d));
              },
              icon: const Icon(Icons.event_outlined),
              label: Text(
                s(data, k).isEmpty
                    ? title
                    : '$title · ${dateLabel(context, s(data, k))}',
              ),
            ),
          ),
          if (s(data, k).isNotEmpty)
            IconButton(
              onPressed: () => update(k, null),
              icon: const Icon(Icons.close),
              tooltip: tr(context, 'Очистить|Clear'),
            ),
        ],
      );
    }
    final t = text.putIfAbsent(
      k,
      () => TextEditingController(text: _initial(k, data)),
    );
    final isMoney = widget.moneyFields.contains(k);
    final decimal = widget.numbers.contains(k) || isMoney || k == 'rate';
    final own = k == 'valuation' || k == 'sale';
    final unit = own && s(data, '${k}_currency').isNotEmpty
        ? s(data, '${k}_currency')
        : _currency();
    final input = TextFormField(
      controller: t,
      minLines: widget.multiline.contains(k) ? 3 : 1,
      maxLines: widget.multiline.contains(k) ? 12 : 1,
      textCapitalization: decimal
          ? TextCapitalization.none
          : TextCapitalization.sentences,
      keyboardType: decimal
          ? const TextInputType.numberWithOptions(decimal: true)
          : widget.multiline.contains(k)
          ? TextInputType.multiline
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: title,
        suffixText: isMoney && !own ? unit : null,
      ),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (value) {
        final v = value?.trim() ?? '';
        if (v.isEmpty)
          return widget.requiredKeys.contains(k)
              ? tr(context, 'Обязательное поле|Required')
              : null;
        if (k == 'rate' && (rateMillionths(v) ?? 0) <= 0)
          return tr(
            context,
            'Положительный курс, до 6 знаков после запятой|Positive rate, up to 6 decimals',
          );
        if (isMoney && minor(v, unit) == null)
          return tr(
            context,
            'Проверьте сумму и знаки после запятой|Check amount and decimal places',
          );
        if (!isMoney &&
            widget.numbers.contains(k) &&
            ((ints.contains(k) ? int.tryParse(v) : number(v)) ?? -1) < 0)
          return tr(context, 'Введите корректное число|Enter a valid number');
        return null;
      },
    );
    if (!own) return input;
    return Row(
      children: [
        Expanded(child: input),
        const SizedBox(width: 8),
        SizedBox(
          width: 116,
          child: _drop(
            '${k}_currency',
            tr(context, 'Валюта|Currency'),
            {for (final c in currencies) c: c},
            fallback: unit,
            allowEmpty: false,
          ),
        ),
      ],
    );
  }

  Widget _drop(
    String key,
    String title,
    Map<String, String> opts, {
    String? fallback,
    bool allowEmpty = true,
  }) {
    final v = s(data, key);
    return DropdownButtonFormField<String>(
      key: ValueKey('$key|$v|${opts.length}'),
      initialValue: opts.containsKey(v)
          ? v
          : fallback ?? (allowEmpty ? '' : null),
      isExpanded: true,
      decoration: InputDecoration(labelText: title),
      items: [
        if (allowEmpty) const DropdownMenuItem(value: '', child: Text('—')),
        for (final e in opts.entries)
          DropdownMenuItem(
            value: e.key,
            child: Text(e.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => update(key, (v ?? '').isEmpty ? null : v),
      validator: (v) => widget.requiredKeys.contains(key) && (v ?? '').isEmpty
          ? tr(context, 'Выберите значение|Select a value')
          : null,
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: leave || (!dirty && !busy && !widget.blocked),
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop || busy || leave || widget.blocked) return;
      if (!dirty ||
          await confirm(
            context,
            'Выйти без сохранения?|Discard changes?',
            'Изменения в этой форме не сохранятся.|Changes in this form will be lost.',
            accept: 'Выйти|Discard',
          )) {
        if (mounted) {
          setState(() => leave = true);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) Navigator.pop(context);
          });
        }
      }
    },
    child: Scaffold(
      appBar: AppBar(title: Text(tr(context, widget.title))),
      body: AbsorbPointer(
        absorbing: busy || widget.blocked,
        child: Form(
          key: form,
          onChanged: () {
            if (mounted) setState(() {});
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(17, 10, 17, 28),
            children: [
              if (widget.groups != null)
                widget.groups!(context, field, data, update)
              else
                ...spaced(widget.keys.map(field).toList()),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(17, 7, 17, 9),
          child: FilledButton.icon(
            onPressed: busy || widget.blocked ? null : save,
            icon: busy
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check),
            label: Text(tr(context, 'Сохранить|Save')),
          ),
        ),
      ),
    ),
  );
}

class DollEditor extends StatefulWidget {
  final R? doll;
  const DollEditor({super.key, this.doll});
  @override
  State<DollEditor> createState() => _DollEditor();
}

class _DollEditor extends State<DollEditor> {
  Set<String>? tags, groups;
  XFile? firstPhoto;
  bool dirtyOther = false;
  bool pickingCertificate = false;
  final pendingCertificates = <CertificateInput>[];
  final removedCertificates = <String>{};

  Future<void> attachCertificates(
    BuildContext editor,
    void Function(String, Object?) update,
  ) async {
    if (pickingCertificate) return;
    setState(() => pickingCertificate = true);
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png', 'pdf'],
        allowMultiple: true,
        withData: false,
      );
      if (!mounted || picked == null) return;
      var rejected = 0;
      final valid = <CertificateInput>[];
      for (final file in picked.files) {
        try {
          final input = CertificateInput(file.path!, file.name);
          await input.format();
          valid.add(input);
        } catch (_) {
          rejected++;
        }
      }
      if (!mounted || !editor.mounted) return;
      if (valid.isNotEmpty) {
        setState(() => pendingCertificates.addAll(valid));
        update('_certificatesPending', true);
      }
      if (rejected > 0) {
        notice(
          editor,
          'Некоторые файлы не добавлены. Нужен JPG, PNG или PDF до 25 МБ.|Some files were not added. Use JPG, PNG or PDF up to 25 MB.',
        );
      }
    } catch (_) {
      if (editor.mounted)
        notice(
          editor,
          'Не удалось выбрать сертификат.|Could not select the certificate.',
        );
    } finally {
      if (mounted) setState(() => pickingCertificate = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final scope = DataScope.of(c),
        data = scope.data,
        db = scope.db,
        rid = s(widget.doll, 'id');
    tags ??= {...?data.tagsByDoll[rid]};
    groups ??= {...?data.groupsByDoll[rid]};
    final initial = widget.doll ?? {'status': 'owned'};
    return FieldsEditor(
      title: widget.doll == null
          ? 'Новый паспорт|New passport'
          : 'Редактировать паспорт|Edit passport',
      row: initial,
      blocked: pickingCertificate,
      keys: [
        'name',
        ...baseFields,
        'status',
        ...buyFields,
        'valuation',
        'sale',
        'sold',
        'archived',
      ],
      requiredKeys: {'name'},
      dates: {'ordered', 'acquired', 'received', 'sold', 'archived'},
      numbers: {'year', 'edition', 'height'},
      multiline: {'description', 'notes', 'comment'},
      moneyFields: {'valuation', 'sale'},
      moneyCurrency: data.currency,
      choices: {
        'status': states,
        'cert': {'yes': 'Да|Yes', 'no': 'Нет|No'},
        'box': {'yes': 'Да|Yes', 'no': 'Нет|No'},
      },
      linkedTerms: {'manufacturer_id', 'type_id', 'material_id', 'race_id'},
      groups: (c, field, values, update) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          field('name'),
          const SizedBox(height: 10),
          if (widget.doll == null) ...[
            OutlinedButton.icon(
              onPressed: () async {
                try {
                  final f = await pickOne(c);
                  if (f != null && mounted) {
                    setState(() => firstPhoto = f);
                    update('_photosPending', true);
                  }
                } catch (_) {
                  if (c.mounted)
                    notice(c, 'Не удалось открыть фото.|Could not open photo.');
                }
              },
              icon: Icon(
                firstPhoto == null
                    ? Icons.add_a_photo_outlined
                    : Icons.check_circle_outline,
              ),
              label: Text(
                tr(
                  c,
                  firstPhoto == null
                      ? 'Добавить обложку|Add cover photo'
                      : 'Обложка выбрана · заменить|Cover selected · change',
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final cert in data.certificatesOf(rid))
                    if (!removedCertificates.contains(s(cert, 'id')))
                      CertificateTile(
                        s(cert, 'name'),
                        db.path(s(cert, 'path')),
                        onRemove: () {
                          setState(
                            () => removedCertificates.add(s(cert, 'id')),
                          );
                          update('_certificatesPending', true);
                        },
                      ),
                  for (final cert in pendingCertificates)
                    CertificateTile(
                      cert.name,
                      cert.source,
                      onRemove: () {
                        setState(() => pendingCertificates.remove(cert));
                        update(
                          '_certificatesPending',
                          pendingCertificates.isEmpty &&
                                  removedCertificates.isEmpty
                              ? null
                              : true,
                        );
                      },
                    ),
                  OutlinedButton.icon(
                    onPressed: pickingCertificate
                        ? null
                        : () => attachCertificates(c, update),
                    icon: const Icon(Icons.attach_file),
                    label: Text(tr(c, addCertificateLabel)),
                  ),
                  Text(
                    tr(c, certificateFormats),
                    textAlign: TextAlign.center,
                    style: Theme.of(c).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Section('Характеристики|Details', [
            ...spaced(
              baseFields.where((k) => k != 'scale').map(field).toList(),
            ),
            const SizedBox(height: 10),
            field('scale'),
            Wrap(
              spacing: 5,
              children: [
                for (final v in scales)
                  ActionChip(
                    label: Text(tr(c, v)),
                    onPressed: () => update('scale', tr(c, v)),
                  ),
              ],
            ),
          ], icon: Icons.badge_outlined),
          Section(
            'Приобретение|Acquisition',
            spaced(
              [
                'status',
                ...buyFields,
                'sold',
                'archived',
                'valuation',
                'sale',
              ].map(field).toList(),
            ),
            icon: Icons.inventory_2_outlined,
          ),
          Section('Теги и коллекции|Tags & groups', [
            PickTerms(
              'tags',
              tags!,
              onChange: (ids) {
                setState(() => tags = ids);
                update('_tagsPending', ids.join(','));
              },
            ),
            const SizedBox(height: 10),
            PickTerms(
              'collections',
              groups!,
              onChange: (ids) {
                setState(() => groups = ids);
                update('_groupsPending', ids.join(','));
              },
            ),
          ], icon: Icons.label_outline),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr(c, 'Гибридная кукла|Hybrid doll')),
            value: n(values, 'hybrid') == 1,
            onChanged: (v) => update('hybrid', v ? 1 : 0),
          ),
        ],
      ),
      onSave: (values) async {
        final result = await db.saveRecord(
          'dolls',
          {
            if (rid.isNotEmpty) 'id': rid,
            for (final k in dollCols)
              if (values.containsKey(k)) k: values[k],
            'status': s(values, 'status').isEmpty ? 'owned' : values['status'],
            if (pendingCertificates.isNotEmpty) 'cert': 'yes',
          },
          tags!,
          collections: groups,
          certificates: List.of(pendingCertificates),
          removeCertificates: Set.of(removedCertificates),
        );
        if (firstPhoto != null) {
          try {
            await db.photo(
              'doll_photos',
              result,
              firstPhoto!.path,
              'portrait',
              quality: int.tryParse(data.prefs['quality'] ?? '88') ?? 88,
            );
          } catch (_) {
            if (c.mounted)
              notice(
                c,
                'Паспорт сохранён, но фото не загрузилось.|Passport saved, but the photo failed to import.',
              );
          }
        }
        return result;
      },
    );
  }
}

class PickTerms extends StatelessWidget {
  final String table;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChange;
  const PickTerms(
    this.table,
    this.selected, {
    super.key,
    required this.onChange,
  });
  @override
  Widget build(BuildContext c) {
    final d = DataScope.of(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr(c, dicts[table]!),
                style: Theme.of(c).textTheme.labelLarge,
              ),
            ),
            IconButton(
              tooltip: tr(c, 'Создать|Create'),
              onPressed: () async {
                final v = await askText(c, dicts[table]!);
                if (v == null) return;
                try {
                  final id = await d.db.term(table, v);
                  onChange({...selected, id});
                } catch (_) {
                  if (c.mounted)
                    notice(c, 'Не удалось добавить.|Could not add.');
                }
              },
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        if ((d.data.terms[table] ?? []).isEmpty)
          Text(tr(c, 'Значений пока нет.|No values yet.')),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final item in d.data.terms[table] ?? [])
              FilterChip(
                label: Text(d.data.term(s(item, 'id'), english(c))),
                selected: selected.contains(item['id']),
                onSelected: (on) {
                  final next = {...selected};
                  on ? next.add(s(item, 'id')) : next.remove(item['id']);
                  onChange(next);
                },
                avatar: item['color'] == null
                    ? null
                    : CircleAvatar(backgroundColor: Color(n(item, 'color'))),
              ),
          ],
        ),
      ],
    );
  }
}

class Photos extends StatelessWidget {
  final String table, owner, ownerId;
  final Map<String, String> categories;
  final bool editable;
  const Photos({
    super.key,
    required this.table,
    required this.owner,
    required this.ownerId,
    this.categories = photoKinds,
    this.editable = true,
  });
  @override
  Widget build(BuildContext c) {
    final scope = DataScope.of(c);
    return FutureBuilder<List<R>>(
      future: scope.db.rows(
        table,
        key: owner,
        value: ownerId,
        order: 'sort,created',
      ),
      builder: (c, snap) {
        final rows = snap.data ?? [];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final e in categories.entries)
              if (editable || rows.any((r) => r['category'] == e.key))
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  tr(c, e.value),
                                  style: Theme.of(c).textTheme.titleLarge
                                      ?.copyWith(fontSize: 16),
                                ),
                              ),
                              if (editable)
                                IconButton(
                                  icon: const Icon(Icons.add_a_photo_outlined),
                                  tooltip: tr(c, 'Добавить фото|Add photo'),
                                  onPressed: () => _add(c, scope, e.key),
                                ),
                            ],
                          ),
                          if (rows.any((r) => r['category'] == e.key))
                            SizedBox(
                              height: 124,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: rows
                                    .where((r) => r['category'] == e.key)
                                    .length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 8),
                                itemBuilder: (c, i) {
                                  final photo = rows
                                      .where((r) => r['category'] == e.key)
                                      .elementAt(i);
                                  return SizedBox(
                                    width: 108,
                                    child: Column(
                                      children: [
                                        Expanded(
                                          child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(9),
                                                child: InkWell(
                                                  onTap: () => push(
                                                    c,
                                                    Gallery(
                                                      rows: rows,
                                                      initial: rows.indexOf(
                                                        photo,
                                                      ),
                                                    ),
                                                  ),
                                                  child: LocalPhoto(
                                                    scope.db,
                                                    photo,
                                                  ),
                                                ),
                                              ),
                                              if (editable)
                                                Positioned(
                                                  top: 0,
                                                  right: 0,
                                                  child: IconButton.filledTonal(
                                                    tooltip: tr(
                                                      c,
                                                      'Настроить фото|Photo options',
                                                    ),
                                                    iconSize: 16,
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    onPressed: () => _menu(
                                                      c,
                                                      scope,
                                                      rows,
                                                      photo,
                                                    ),
                                                    icon: const Icon(
                                                      Icons.more_horiz,
                                                    ),
                                                  ),
                                                ),
                                              if (n(photo, 'cover') == 1)
                                                const Positioned(
                                                  bottom: 5,
                                                  left: 5,
                                                  child: Icon(
                                                    Icons.bookmark,
                                                    color: Colors.white,
                                                    shadows: [
                                                      Shadow(blurRadius: 4),
                                                    ],
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        if (s(photo, 'caption').isNotEmpty)
                                          Text(
                                            s(photo, 'caption'),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
          ],
        );
      },
    );
  }

  Future<void> _add(BuildContext c, DataScope scope, String cat) async {
    try {
      final files = await showModalBottomSheet<List<XFile>>(
        context: c,
        builder: (c) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(tr(c, 'Выбрать фотографии|Choose photos')),
                onTap: () async {
                  try {
                    final a = await ImagePicker().pickMultiImage();
                    if (c.mounted) Navigator.pop(c, a);
                  } catch (_) {
                    if (c.mounted) Navigator.pop(c, <XFile>[]);
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined),
                title: Text(tr(c, 'Снять фото|Take photo')),
                onTap: () async {
                  try {
                    final a = await ImagePicker().pickImage(
                      source: ImageSource.camera,
                    );
                    if (c.mounted)
                      Navigator.pop(c, a == null ? <XFile>[] : [a]);
                  } catch (_) {
                    if (c.mounted) Navigator.pop(c, <XFile>[]);
                  }
                },
              ),
            ],
          ),
        ),
      );
      if (files == null || files.isEmpty) return;
      final quality = int.tryParse(scope.data.prefs['quality'] ?? '88') ?? 88;
      var failed = 0;
      for (final f in files) {
        try {
          await scope.db.photo(table, ownerId, f.path, cat, quality: quality);
        } catch (_) {
          failed++;
        }
      }
      if (c.mounted) {
        notice(
          c,
          failed == 0
              ? 'Фото сохранены.|Photos saved.'
              : 'Часть фото не удалось открыть. Попробуйте JPG или PNG.|Some photos could not be read. Try JPG or PNG.',
        );
      }
    } catch (_) {
      if (c.mounted)
        notice(c, 'Не удалось загрузить фото.|Could not import photos.');
    }
  }

  Future<void> _menu(BuildContext c, DataScope scope, List<R> all, R r) async {
    final opt = await showModalBottomSheet<String>(
      context: c,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final e in {
              'cover': 'Сделать обложкой|Set as cover',
              'caption': 'Подпись и категория|Caption and category',
              'crop': 'Кадрировать / повернуть|Crop / rotate',
              'left': 'Сдвинуть вперёд|Move earlier',
              'right': 'Сдвинуть назад|Move later',
              'delete': 'Удалить фото|Delete photo',
            }.entries)
              ListTile(
                title: Text(tr(ctx, e.value)),
                onTap: () => Navigator.pop(ctx, e.key),
              ),
          ],
        ),
      ),
    );
    if (!c.mounted || opt == null) return;
    final rid = s(r, 'id');
    final db = scope.db;
    try {
      switch (opt) {
        case 'cover':
          await db.cover(table, r);
        case 'caption':
          await push(
            c,
            FieldsEditor(
              title: 'Параметры фотографии|Photo details',
              keys: ['caption', 'category'],
              row: r,
              labels: {
                'caption': 'Подпись|Caption',
                'category': 'Категория|Category',
              },
              requiredKeys: {'category'},
              choices: {'category': categories},
              onSave: (x) => db.save(table, {
                'id': rid,
                'caption': x['caption'],
                'category': x['category'],
              }),
            ),
          );
        case 'crop':
          await push(c, _Crop(table: table, photo: r));
        case 'left':
        case 'right':
          final a = all.indexOf(r);
          final b = a + (opt == 'left' ? -1 : 1);
          if (b >= 0 && b < all.length) {
            final next = [...all];
            next[b] = r;
            next[a] = all[b];
            await db.orderPhotos(table, next);
          }
        case 'delete':
          if (await confirm(
            c,
            'Удалить фото?|Delete photo?',
            'Оригинал в галерее телефона не изменится.|The original in your phone gallery will not change.',
            accept: 'Удалить|Delete',
          ))
            await db.remove(table, rid);
      }
    } catch (_) {
      if (c.mounted)
        notice(c, 'Не удалось изменить фото.|Could not change photo.');
    }
  }
}

class Gallery extends StatefulWidget {
  final List<R> rows;
  final int initial;
  const Gallery({super.key, required this.rows, required this.initial});
  @override
  State<Gallery> createState() => _Gallery();
}

class _Gallery extends State<Gallery> {
  late int i = widget.initial;
  late final PageController pager = PageController(initialPage: i);
  @override
  void dispose() {
    pager.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    backgroundColor: const Color(0xff17141b),
    appBar: AppBar(
      backgroundColor: const Color(0xff17141b),
      foregroundColor: Colors.white,
      title: Text('${i + 1} / ${widget.rows.length}'),
    ),
    body: PageView.builder(
      controller: pager,
      itemCount: widget.rows.length,
      onPageChanged: (v) => setState(() => i = v),
      itemBuilder: (c, x) => InteractiveViewer(
        maxScale: 6,
        child: LocalPhoto(
          DataScope.of(c).db,
          widget.rows[x],
          large: true,
          fit: BoxFit.contain,
        ),
      ),
    ),
    bottomNavigationBar: s(widget.rows[i], 'caption').isEmpty
        ? null
        : SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                s(widget.rows[i], 'caption'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ),
  );
}

class _Crop extends StatefulWidget {
  final String table;
  final R photo;
  const _Crop({required this.table, required this.photo});
  @override
  State<_Crop> createState() => _CropState();
}

class _CropState extends State<_Crop> {
  int angle = 0;
  double crop = 0, x = 0, y = 0;
  bool busy = false;
  Future<double>? shape;
  Future<double> _shape(String path) async {
    try {
      final codec = await ui.instantiateImageCodec(
        await File(path).readAsBytes(),
      );
      try {
        final frame = await codec.getNextFrame();
        final ratio = frame.image.width / frame.image.height;
        frame.image.dispose();
        return ratio;
      } finally {
        codec.dispose();
      }
    } catch (_) {
      return 1;
    }
  }

  @override
  Widget build(BuildContext c) {
    final db = DataScope.of(c).db;
    shape ??= _shape(db.path(s(widget.photo, 'thumb')));
    return Scaffold(
      appBar: AppBar(title: Text(tr(c, 'Кадрирование|Crop'))),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            children: [
              Expanded(
                child: FutureBuilder<double>(
                  future: shape,
                  builder: (c, snap) {
                    final ratio = snap.data ?? 1;
                    return Center(
                      child: AspectRatio(
                        aspectRatio: angle % 180 == 0 ? ratio : 1 / ratio,
                        child: LayoutBuilder(
                          builder: (c, cons) {
                            final zoom = 1 / (1 - crop);
                            final dx = cons.maxWidth * (zoom - 1) / 2,
                                dy = cons.maxHeight * (zoom - 1) / 2;
                            return GestureDetector(
                              onPanUpdate: busy || crop <= 0
                                  ? null
                                  : (event) => setState(() {
                                      x = (x - event.delta.dx / dx).clamp(
                                        -1,
                                        1,
                                      );
                                      y = (y - event.delta.dy / dy).clamp(
                                        -1,
                                        1,
                                      );
                                    }),
                              child: ClipRect(
                                child: Transform.translate(
                                  offset: Offset(-x * dx, -y * dy),
                                  child: Transform.scale(
                                    scale: zoom,
                                    child: RotatedBox(
                                      quarterTurns: angle ~/ 90,
                                      child: LocalPhoto(
                                        db,
                                        widget.photo,
                                        fit: BoxFit.fill,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Text(
                tr(
                  c,
                  'Увеличьте и перетащите фото внутри рамки|Zoom and drag the photo inside the frame',
                ),
                textAlign: TextAlign.center,
              ),
              Slider(
                value: crop,
                min: 0,
                max: .65,
                onChanged: busy ? null : (v) => setState(() => crop = v),
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            angle = (angle + 90) % 360;
                            x = 0;
                            y = 0;
                          }),
                    icon: const Icon(Icons.rotate_right),
                    label: Text(tr(c, 'Повернуть|Rotate')),
                  ),
                  FilledButton(
                    onPressed: busy
                        ? null
                        : () async {
                            setState(() => busy = true);
                            try {
                              await db.revisePhoto(
                                widget.table,
                                widget.photo,
                                angle: angle,
                                crop: crop,
                                xOffset: x,
                                yOffset: y,
                              );
                              if (c.mounted) Navigator.pop(c);
                            } catch (_) {
                              if (c.mounted) {
                                notice(
                                  c,
                                  'Не удалось обработать фото.|Could not edit photo.',
                                );
                                setState(() => busy = false);
                              }
                            }
                          },
                    child: Text(tr(c, 'Сохранить|Save')),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text('$angle° · ${(crop * 100).round()}%'),
            ],
          ),
        ),
      ),
    );
  }
}
