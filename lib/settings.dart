import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'export.dart';
import 'legal.dart';
import 'model.dart';
import 'notify.dart';
import 'passport.dart' show units;
import 'ui.dart';

Future<T?> busyWork<T>(BuildContext c, Future<T> Function() task) async {
  NavigatorState? nav;
  bool done = false;
  showDialog<void>(
    context: c,
    barrierDismissible: false,
    builder: (ctx) {
      nav = Navigator.of(ctx, rootNavigator: true);
      if (done)
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (ctx.mounted) Navigator.pop(ctx);
        });
      return PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 16),
              Expanded(child: Text(tr(ctx, 'Выполняется…|Working…'))),
            ],
          ),
        ),
      );
    },
  );
  try {
    return await task();
  } finally {
    done = true;
    nav?.pop();
  }
}

String _csv(String value) {
  final clean = RegExp(r'^\s*[=+\-@]').hasMatch(value) ? "'$value" : value;
  return '"${clean.replaceAll('"', '""')}"';
}

String _xml(String s) => s
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');
Uint8List tabular(List<List<String>> rows, {required bool xlsx}) {
  if (!xlsx)
    return Uint8List.fromList(
      utf8.encode(
        '\uFEFF${rows.map((r) => r.map(_csv).join(';')).join('\r\n')}',
      ),
    );
  final archive = Archive();
  void add(String k, String v) => archive.addFile(
    ArchiveFile.string(k, '<?xml version="1.0" encoding="UTF-8"?>$v'),
  );
  add(
    '[Content_Types].xml',
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>',
  );
  add(
    '_rels/.rels',
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>',
  );
  add(
    'xl/workbook.xml',
    '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Dollarium" sheetId="1" r:id="rId1"/></sheets></workbook>',
  );
  add(
    'xl/_rels/workbook.xml.rels',
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
  );
  final rowText = rows
      .map(
        (r) =>
            '<row>${r.map((v) => '<c t="inlineStr"><is><t xml:space="preserve">${_xml(v)}</t></is></c>').join()}</row>',
      )
      .join();
  add(
    'xl/worksheets/sheet1.xml',
    '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>$rowText</sheetData></worksheet>',
  );
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

const _supportEmail = 'arttali@mail.ru';
const _supportVk = 'https://vk.ru/talidoom_handmade';
const _appVersion = '0.6.0';
const _authorCredit = 'Автор: talidoom|Author: talidoom';

class Settings extends StatelessWidget {
  const Settings({super.key});
  @override
  Widget build(BuildContext c) {
    final scope = DataScope.of(c),
        d = scope.data,
        db = scope.db,
        preferences = d.prefs;
    final cur = d.currency;
    Widget drop(
      String k,
      String title,
      Map<String, String> opts,
      String fallback,
    ) => DropdownButtonFormField<String>(
      initialValue: opts.containsKey(preferences[k])
          ? preferences[k]
          : fallback,
      isExpanded: true,
      decoration: InputDecoration(labelText: tr(c, title)),
      items: [
        for (final e in opts.entries)
          DropdownMenuItem(
            value: e.key,
            child: Text(tr(c, e.value), overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) {
        if (v != null) db.setting(k, v);
      },
    );
    Widget toggle(String k, String title, bool fallback) => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(tr(c, title)),
      value: preferences.containsKey(k) ? preferences[k] == 'true' : fallback,
      onChanged: (v) => db.setting(k, v.toString()),
    );
    Widget item(
      String title,
      VoidCallback action, {
      IconData? icon,
      String? subtitle,
    }) => ListTile(
      contentPadding: EdgeInsets.zero,
      leading: icon == null ? null : Icon(icon),
      title: Text(tr(c, title)),
      subtitle: subtitle == null ? null : Text(tr(c, subtitle)),
      onTap: action,
      trailing: const Icon(Icons.chevron_right),
    );
    Future<void> openContact(Uri url, String fallback) async {
      try {
        if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
      } catch (_) {
        // If no external app can open the address, make it easy to paste.
      }
      if (!c.mounted) return;
      await Clipboard.setData(ClipboardData(text: fallback));
      if (c.mounted) notice(c, 'Адрес скопирован|Address copied');
    }

    return Scaffold(
      appBar: AppBar(title: Text(tr(c, 'Настройки|Settings'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(17, 4, 17, 28),
        children: [
          Section('Благодарности и предложения|Thanks & suggestions', [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                tr(c, _authorCredit),
                style: Theme.of(c).textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                c,
                'Я сделала Dollarium для коллекционеров и мастеров кукол, чтобы было удобно вести коллекцию и хранить паспорта в одном месте. Приложение бесплатное и без рекламы.|I made Dollarium to help doll collectors and makers organise their collections and keep doll passports in one place. The app is free and has no ads.',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                c,
                'Если хотите поблагодарить меня, предложить улучшение или сообщить об ошибке, напишите на почту или в группу ВКонтакте.|To say thanks, suggest an improvement or report a bug, email me or reach out on VK.',
              ),
            ),
            const SizedBox(height: 6),
            item(
              _supportEmail,
              () => openContact(
                Uri(scheme: 'mailto', path: _supportEmail),
                _supportEmail,
              ),
              icon: Icons.mail_outline,
            ),
            item(
              'Группа ВКонтакте|VK community',
              () => openContact(Uri.parse(_supportVk), _supportVk),
              icon: Icons.people_outline,
              subtitle: 'vk.ru/talidoom_handmade',
            ),
          ], icon: Icons.favorite_border),
          Section(
            'Оформление|Appearance',
            spaced([
              drop('theme', 'Тема|Theme', {
                'system': 'Системная|System',
                'light': 'Светлая|Light',
                'dark': 'Тёмная|Dark',
              }, 'system'),
              drop('view', 'Вид каталога|Catalogue view', {
                'grid': 'Плитка|Grid',
                'list': 'Список|List',
              }, 'grid'),
              drop('size', 'Размер карточек|Card size', {
                'small': 'Маленькие|Small',
                'medium': 'Средние|Medium',
                'large': 'Крупные|Large',
              }, 'medium'),
              drop(
                'template',
                'Шаблон по умолчанию|Default passport template',
                {for (final (i, t) in templates.indexed) '$i': t},
                '0',
              ),
              toggle(
                'showPrice',
                'Стоимость на карточках|Cost on cards',
                false,
              ),
              toggle('showTags', 'Теги на карточках|Tags on cards', true),
            ]),
            icon: Icons.palette_outlined,
            open: true,
          ),
          Section(
            'Общее|General',
            spaced([
              drop('language', 'Язык|Language', {
                'system': 'Как на телефоне|Device language',
                'ru': 'Русский',
                'en': 'English',
              }, 'ru'),
              drop('currency', 'Основная валюта|Base currency', {
                for (final c in currencies) c: c,
              }, cur),
              drop('units', 'Единицы по умолчанию|Default units', units, 'cm'),
              drop('dateFormat', 'Формат даты|Date format', {
                'locale': 'По языку|Locale',
                'iso': 'ГГГГ-ММ-ДД|YYYY-MM-DD',
                'dots': 'ДД.ММ.ГГГГ|DD.MM.YYYY',
              }, 'locale'),
              item(
                'Видимые характеристики паспорта|Visible passport fields',
                () => push(c, const VisibleFields()),
              ),
            ]),
            icon: Icons.language,
          ),
          Section('Справочники|Dictionaries', [
            for (final e in dicts.entries)
              item(e.value, () => push(c, Dictionary(e.key))),
          ], icon: Icons.list_alt_outlined),
          Section('Фотографии|Photos', [
            drop('quality', 'Качество новых фото|New photo quality', {
              '100': 'Оригиналы без сжатия|Keep originals',
              '88': 'Высокое · до 3000 px|High · up to 3000 px',
              '74': 'Компактное · до 1800 px|Compact · up to 1800 px',
            }, '88'),
            FutureBuilder(
              future: db.mediaBytes(),
              builder: (c, x) => keyValue(
                c,
                'Занято фотографиями|Photo storage',
                x.data == null
                    ? '—'
                    : '${(x.data! / 1048576).toStringAsFixed(1)} MB',
              ),
            ),
            item(
              'Удалить неиспользуемые копии|Remove unused copies',
              () async {
                try {
                  await db.cleanMedia();
                  db.changed();
                  if (c.mounted)
                    notice(
                      c,
                      'Неиспользуемые файлы удалены. Фото в паспортах сохранены.|Unused files removed. Passport photos are intact.',
                    );
                } catch (_) {
                  if (c.mounted)
                    notice(
                      c,
                      'Не удалось завершить очистку.|Could not finish cleanup.',
                    );
                }
              },
              subtitle:
                  'Фотографии в паспортах останутся|Photos in passports are kept',
            ),
          ], icon: Icons.photo_library_outlined),
          Section('Данные и защита|Data & security', [
            item(
              'Сделать резервную копию ZIP|Create ZIP backup',
              () => _backup(c, scope),
              icon: Icons.backup_outlined,
            ),
            item(
              'Восстановить из ZIP|Restore from ZIP',
              () => _restore(c, scope),
              icon: Icons.restore,
            ),
            item(
              'Экспорт коллекции в CSV|Export collection to CSV',
              () => _table(c, scope, false),
              icon: Icons.table_rows_outlined,
            ),
            item(
              'Экспорт коллекции в Excel|Export collection to Excel',
              () => _table(c, scope, true),
              icon: Icons.table_chart_outlined,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr(c, 'Блокировка устройства|Device lock')),
              subtitle: Text(
                tr(
                  c,
                  'Биометрия или код устройства|Biometrics or device passcode',
                ),
              ),
              value: preferences['lock'] == 'true',
              onChanged: (v) async {
                try {
                  final auth = LocalAuthentication();
                  if (!await auth.isDeviceSupported()) {
                    if (c.mounted)
                      notice(
                        c,
                        'На телефоне нет доступной защиты.|No device protection is available.',
                      );
                    return;
                  }
                  if (!c.mounted) return;
                  if (await auth.authenticate(
                    localizedReason: tr(
                      c,
                      'Подтвердите изменение защиты Dollarium|Confirm Dollarium protection change',
                    ),
                    persistAcrossBackgrounding: true,
                  ))
                    await db.setting('lock', v.toString());
                } catch (_) {
                  if (c.mounted)
                    notice(
                      c,
                      'Не удалось подтвердить защиту.|Could not verify device protection.',
                    );
                }
              },
            ),
            item('Удалить все данные|Erase all data', () async {
              if (!await confirm(
                    c,
                    'Удалить коллекцию, фото и настройки?|Erase collection, photos and settings?',
                    'Чтобы восстановиться, понадобится ранее сохранённая копия ZIP.|A previously saved ZIP will be required to recover.',
                    accept: 'Продолжить|Continue',
                  ) ||
                  !c.mounted)
                return;
              if (!await confirm(
                    c,
                    'Подтвердите удаление всех данных|Confirm erasing all data',
                    'Текущая коллекция будет заменена пустой.|Your current collection will be replaced with an empty one.',
                    accept: 'Удалить всё|Erase everything',
                  ) ||
                  !c.mounted)
                return;
              try {
                await busyWork(c, db.wipe);
                if (c.mounted) {
                  try {
                    await reminders.reconcile(db, english(c));
                  } catch (_) {}
                  if (c.mounted) notice(c, 'Данные удалены.|Data erased.');
                }
              } catch (_) {
                if (c.mounted)
                  notice(c, 'Удаление не выполнено.|Data was not erased.');
              }
            }, icon: Icons.delete_forever_outlined),
          ], icon: Icons.security_outlined),
          Section('Напоминания|Reminders', [
            item(
              'Локальные напоминания|Local reminders',
              () => push(c, const RemindersScreen()),
              icon: Icons.notifications_outlined,
            ),
          ], icon: Icons.notifications_none),
          Section('Правовая информация|Legal information', [
            for (final doc in LegalDocument.values)
              item(
                doc.label,
                () => push(c, LegalReader(doc)),
                icon: Icons.description_outlined,
              ),
            item(
              'Лицензии сторонних компонентов|Third-party licenses',
              () => showLicensePage(
                context: c,
                applicationName: 'Dollarium',
                applicationVersion: _appVersion,
              ),
              icon: Icons.code,
            ),
          ], icon: Icons.gavel_outlined),
          Section('О Dollarium|About Dollarium', [
            item(
              'О приложении и версия|App information and version',
              () => showAboutDialog(
                context: c,
                applicationName: 'Dollarium',
                applicationVersion: _appVersion,
                applicationIcon: Image.asset(
                  'assets/brand/dollarium-icon.png',
                  width: 43,
                  height: 43,
                ),
                children: [
                  Text(tr(c, _authorCredit)),
                  const SizedBox(height: 8),
                  Text(
                    tr(
                      c,
                      'Персональный музейный каталог кукол. Без аккаунта и сети.|A private museum catalogue for dolls. No account or network.',
                    ),
                  ),
                ],
              ),
            ),
            item(
              'Обратная связь|Feedback',
              () async {
                final feedback = await askText(
                  c,
                  'Опишите, что произошло|Tell us what happened',
                  action: 'Подготовить файл|Prepare file',
                );
                if (feedback == null || !c.mounted) return;
                final bytes = Uint8List.fromList(
                  utf8.encode(
                    'Dollarium $_appVersion · ${Platform.operatingSystem}\n\n$feedback',
                  ),
                );
                try {
                  await shareBytes(
                    c,
                    'Dollarium-feedback.txt',
                    bytes,
                    'text/plain',
                  );
                } catch (_) {
                  if (c.mounted)
                    notice(
                      c,
                      'Не удалось подготовить файл.|Could not prepare the file.',
                    );
                }
              },
              subtitle:
                  'Файл без данных коллекции; получателя выбираете вы|Contains no collection data; you choose the recipient',
            ),
          ], icon: Icons.info_outline),
        ],
      ),
    );
  }

  Future<void> _backup(BuildContext c, DataScope scope) async {
    try {
      final work = await getTemporaryDirectory();
      if (!c.mounted) return;
      final output = await busyWork(c, () => scope.db.backup(work));
      if (output == null) return;
      try {
        final bool saved;
        if (Platform.isAndroid) {
          saved =
              await const MethodChannel(
                'dollarium/document',
              ).invokeMethod<bool>('saveBackup', {'path': output.path}) ??
              false;
        } else {
          saved =
              await saveBytes(
                output.uri.pathSegments.last,
                await output.readAsBytes(),
              ) !=
              null;
        }
        if (saved && c.mounted)
          notice(c, 'Резервная копия сохранена.|Backup saved.');
      } finally {
        await output.delete();
      }
    } catch (_) {
      if (c.mounted)
        notice(
          c,
          'Не удалось сохранить копию. Проверьте свободное место.|Could not save backup. Check free space.',
        );
    }
  }

  Future<void> _restore(BuildContext c, DataScope scope) async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['zip'],
        withData: false,
      );
      final path = picked?.files.single.path;
      if (path == null || !c.mounted) return;
      if (!await confirm(
            c,
            'Восстановить резервную копию?|Restore backup?',
            'После проверки ZIP заменит текущую коллекцию. Сохраните текущую копию заранее, если она нужна.|Once verified, the ZIP will replace the current collection. Save a backup first if you need it.',
            accept: 'Восстановить|Restore',
          ) ||
          !c.mounted)
        return;
      await busyWork(c, () => scope.db.restore(File(path)));
      if (c.mounted) {
        try {
          await reminders.reconcile(scope.db, english(c));
        } catch (_) {}
      }
      if (c.mounted) notice(c, 'Коллекция восстановлена.|Collection restored.');
    } catch (_) {
      if (c.mounted)
        notice(
          c,
          'Копия повреждена, несовместима или не хватает места. Текущая коллекция не заменена.|Backup is invalid, incompatible, or there is not enough space. Current collection was not replaced.',
        );
    }
  }

  Future<void> _table(BuildContext c, DataScope scope, bool xlsx) async {
    final d = scope.data, en = english(c);
    const keys = [
      'name',
      'manufacturer_id',
      'mold',
      'type_id',
      'material_id',
      'scale',
      'height',
      'status',
      'ordered',
      'acquired',
      'received',
      'sold',
      'description',
    ];
    final rows = [
      [
        for (final k in keys) tr(c, fields[k]!),
        tr(c, 'Теги|Tags'),
        tr(c, 'Вложения по валютам|Expenses by currency'),
      ],
      for (final r in d.dolls)
        [
          for (final k in keys) d.value(r, k, en),
          (d.tagsByDoll[s(r, 'id')] ?? {})
              .map((id) => d.term(id, en))
              .join(', '),
          Money(d.costs(r), d.currency).label(d.currency),
        ],
    ];
    try {
      final f = await saveBytes(
        'Dollarium-${today()}.${xlsx ? 'xlsx' : 'csv'}',
        tabular(rows, xlsx: xlsx),
      );
      if (f != null && c.mounted) notice(c, 'Таблица сохранена.|Table saved.');
    } catch (_) {
      if (c.mounted)
        notice(c, 'Не удалось сохранить таблицу.|Could not save table.');
    }
  }
}

class VisibleFields extends StatelessWidget {
  const VisibleFields({super.key});
  @override
  Widget build(BuildContext c) {
    final scope = DataScope.of(c);
    final all = [...baseFields, ...buyFields, 'sold', 'archived'];
    final saved = scope.data.prefs['visible'];
    final active = saved == null ? all.toSet() : saved.split(',').toSet();
    return Scaffold(
      appBar: AppBar(title: Text(tr(c, 'Видимые поля|Visible fields'))),
      body: ListView(
        children: [
          for (final k in all)
            CheckboxListTile(
              value: active.contains(k),
              title: Text(tr(c, fields[k]!)),
              onChanged: (v) {
                final next = {...active};
                v == true ? next.add(k) : next.remove(k);
                scope.db.setting(
                  'visible',
                  next.isEmpty ? '-' : next.join(','),
                );
              },
            ),
        ],
      ),
    );
  }
}

const tagColors = [
  0xff9a78ad,
  0xffbb7796,
  0xffbd9450,
  0xff7c9b8a,
  0xff7992b5,
  0xffa19b95,
];

class Dictionary extends StatelessWidget {
  final String table;
  const Dictionary(this.table, {super.key});
  @override
  Widget build(BuildContext c) {
    final scope = DataScope.of(c), rows = scope.data.terms[table] ?? [];
    final tag = table == 'tags';
    return Scaffold(
      appBar: AppBar(title: Text(tr(c, dicts[table]!))),
      body: rows.isEmpty
          ? const EmptyBox(
              Icons.list_alt_outlined,
              'Пока пусто|Nothing here yet',
              'Здесь можно создать свои значения.|Add your own values here.',
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(14, 3, 14, 92),
              itemCount: rows.length,
              itemBuilder: (c, i) {
                final r = rows[i], rid = s(r, 'id');
                return ListTile(
                  leading: tag
                      ? CircleAvatar(
                          radius: 10,
                          backgroundColor: r['color'] == null
                              ? Theme.of(c).colorScheme.outlineVariant
                              : Color(n(r, 'color')),
                        )
                      : null,
                  title: Text(scope.data.term(rid, english(c))),
                  onTap: () => _rename(c, scope, r),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'rename') await _rename(c, scope, r);
                      if (v == 'color' && c.mounted) {
                        final choice = await showDialog<int>(
                          context: c,
                          builder: (x) => AlertDialog(
                            title: Text(tr(x, 'Цвет тега|Tag color')),
                            content: Wrap(
                              spacing: 8,
                              children: [
                                for (final color in tagColors)
                                  IconButton(
                                    icon: Icon(
                                      Icons.circle,
                                      color: Color(color),
                                    ),
                                    onPressed: () => Navigator.pop(x, color),
                                  ),
                              ],
                            ),
                          ),
                        );
                        if (choice != null)
                          await scope.db.save(table, {
                            'id': rid,
                            'color': choice,
                          });
                      }
                      if (v == 'merge' && c.mounted) {
                        final chosen = await showDialog<String>(
                          context: c,
                          builder: (x) => SimpleDialog(
                            title: Text(tr(x, 'Объединить с…|Merge into…')),
                            children: [
                              for (final entry in rows.where(
                                (d) => d['id'] != rid,
                              ))
                                SimpleDialogOption(
                                  onPressed: () =>
                                      Navigator.pop(x, s(entry, 'id')),
                                  child: Text(
                                    scope.data.term(s(entry, 'id'), english(x)),
                                  ),
                                ),
                            ],
                          ),
                        );
                        if (chosen != null)
                          await scope.db.merge(table, rid, chosen);
                      }
                      if (v == 'delete' &&
                          c.mounted &&
                          await confirm(
                            c,
                            'Удалить значение?|Delete value?',
                            'Паспорта останутся, но связь с этим значением исчезнет.|Passports remain, but the link to this value will be removed.',
                            accept: 'Удалить|Delete',
                          ))
                        await scope.db.remove(table, rid);
                    },
                    itemBuilder: (c) => [
                      PopupMenuItem(
                        value: 'rename',
                        child: Text(tr(c, 'Переименовать|Rename')),
                      ),
                      if (tag)
                        PopupMenuItem(
                          value: 'color',
                          child: Text(tr(c, 'Цвет|Color')),
                        ),
                      if (rows.length > 1)
                        PopupMenuItem(
                          value: 'merge',
                          child: Text(tr(c, 'Объединить|Merge')),
                        ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(tr(c, 'Удалить|Delete')),
                      ),
                    ],
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => _rename(c, scope, null),
        icon: const Icon(Icons.add),
        label: Text(tr(c, 'Создать|Create')),
      ),
    );
  }

  Future<void> _rename(BuildContext c, DataScope scope, R? r) async {
    final name = await askText(
      c,
      r == null ? 'Новое значение|New value' : 'Переименовать|Rename',
      initial: r == null ? '' : scope.data.term(s(r, 'id'), english(c)),
    );
    if (name == null) return;
    try {
      await scope.db.term(
        table,
        name,
        termId: r == null ? null : s(r, 'id'),
        color: r?['color'] as int?,
      );
    } catch (_) {
      if (c.mounted)
        notice(
          c,
          'Такое значение уже есть. Используйте «Объединить».|This value exists. Use Merge instead.',
        );
    }
  }
}

class RemindersScreen extends StatelessWidget {
  const RemindersScreen({super.key});
  @override
  Widget build(BuildContext c) {
    final scope = DataScope.of(c);
    return Scaffold(
      appBar: AppBar(title: Text(tr(c, 'Напоминания|Reminders'))),
      body: FutureBuilder(
        future: scope.db.rows('reminders', order: '"when"'),
        builder: (c, snap) {
          final rows = snap.data ?? [];
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 3, 16, 88),
            children: [
              Text(
                tr(
                  c,
                  'Уведомления локальные. Android может доставить их чуть позже выбранного времени.|Reminders are local. Android may deliver them after the selected time.',
                ),
              ),
              if (rows.isEmpty)
                const EmptyBox(
                  Icons.notifications_none,
                  'Ничего не запланировано|Nothing scheduled',
                  'Запланируйте получение, платёж или резервную копию.|Schedule an arrival, an installment or a backup.',
                ),
              for (final r in rows)
                Card(
                  child: ListTile(
                    title: Text(s(r, 'name')),
                    subtitle: Text(
                      '${tr(c, reminderKinds[s(r, 'kind')] ?? reminderKinds['custom']!)} · ${s(r, 'when').replaceAll('T', ' ').split('.').first}',
                    ),
                    onTap: () => push(c, ReminderEditor(existing: r)),
                    trailing: IconButton(
                      tooltip: tr(c, 'Удалить|Delete'),
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        if (!await confirm(
                          c,
                          'Удалить напоминание?|Delete reminder?',
                          'Запланированное уведомление будет отменено.|This notification will be canceled.',
                          accept: 'Удалить|Delete',
                        ))
                          return;
                        try {
                          await reminders.cancel(n(r, 'notification_id'));
                          await scope.db.remove('reminders', s(r, 'id'));
                        } catch (_) {
                          if (c.mounted)
                            notice(
                              c,
                              'Не удалось удалить напоминание.|Could not remove the reminder.',
                            );
                        }
                      },
                    ),
                  ),
                ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => push(c, const ReminderEditor()),
        icon: const Icon(Icons.add),
        label: Text(tr(c, 'Добавить|Add')),
      ),
    );
  }
}

class ReminderEditor extends StatefulWidget {
  final R? existing;
  const ReminderEditor({super.key, this.existing});
  @override
  State<ReminderEditor> createState() => _ReminderEdit();
}

class _ReminderEdit extends State<ReminderEditor> {
  late String kind = s(widget.existing, 'kind').isEmpty
      ? 'custom'
      : s(widget.existing, 'kind');
  late String doll = s(widget.existing, 'doll_id');
  late DateTime when =
      DateTime.tryParse(s(widget.existing, 'when')) ??
      DateTime.now().add(const Duration(hours: 1));
  late final name = TextEditingController(text: s(widget.existing, 'name'));
  bool busy = false;
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final data = DataScope.of(c).data;
    return Scaffold(
      appBar: AppBar(title: Text(tr(c, 'Запланировать|Schedule'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: spaced([
          TextField(
            controller: name,
            decoration: InputDecoration(labelText: tr(c, 'Название|Title')),
          ),
          DropdownButtonFormField<String>(
            initialValue: kind,
            decoration: InputDecoration(labelText: tr(c, 'Тип|Type')),
            items: [
              for (final k in reminderKinds.entries)
                DropdownMenuItem(value: k.key, child: Text(tr(c, k.value))),
            ],
            onChanged: (v) => setState(() => kind = v ?? 'custom'),
          ),
          DropdownButtonFormField<String>(
            initialValue: data.dolls.any((d) => d['id'] == doll) ? doll : '',
            isExpanded: true,
            decoration: InputDecoration(
              labelText: tr(c, 'Связать с куклой|Link a doll'),
            ),
            items: [
              DropdownMenuItem(
                value: '',
                child: Text(tr(c, 'Без привязки|No linked doll')),
              ),
              for (final r in data.dolls)
                DropdownMenuItem(
                  value: s(r, 'id'),
                  child: Text(s(r, 'name'), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => doll = v ?? ''),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              final now = DateTime.now();
              final d = await showDatePicker(
                context: c,
                initialDate: when.isBefore(now) ? now : when,
                firstDate: DateTime(now.year, now.month, now.day),
                lastDate: DateTime(2200),
              );
              if (d != null && mounted)
                setState(
                  () => when = DateTime(
                    d.year,
                    d.month,
                    d.day,
                    when.hour,
                    when.minute,
                  ),
                );
            },
            icon: const Icon(Icons.event),
            label: Text(dateLabel(c, iso(when))),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              final time = await showTimePicker(
                context: c,
                initialTime: TimeOfDay.fromDateTime(when),
              );
              if (time != null && mounted)
                setState(
                  () => when = DateTime(
                    when.year,
                    when.month,
                    when.day,
                    time.hour,
                    time.minute,
                  ),
                );
            },
            icon: const Icon(Icons.schedule),
            label: Text(TimeOfDay.fromDateTime(when).format(c)),
          ),
          FilledButton.icon(
            onPressed: busy ? null : () => _save(c),
            icon: const Icon(Icons.check),
            label: Text(tr(c, 'Сохранить|Save')),
          ),
        ]),
      ),
    );
  }

  Future<void> _save(BuildContext c) async {
    if (!when.isAfter(DateTime.now())) {
      notice(c, 'Выберите будущее время.|Choose a future time.');
      return;
    }
    final db = DataScope.of(c).db;
    final en = english(c);
    setState(() => busy = true);
    try {
      if (!await reminders.permission()) {
        if (c.mounted)
          notice(
            c,
            'Разрешите уведомления в настройках телефона.|Allow notifications in phone settings.',
          );
        return;
      }
      final record = <String, Object?>{
        'id': widget.existing?['id'] ?? id(),
        'doll_id': doll.isEmpty ? null : doll,
        'name': name.text.trim().isEmpty
            ? bi(reminderKinds[kind]!, en)
            : name.text.trim(),
        'when': when.toIso8601String(),
        'kind': kind,
        'notification_id':
            widget.existing?['notification_id'] ??
            (Random.secure().nextInt(0x7ffffffe) + 1),
      };
      await reminders.schedule(record, en);
      try {
        await db.save('reminders', record);
      } catch (_) {
        await reminders.cancel(n(record, 'notification_id'));
        rethrow;
      }
      if (c.mounted) Navigator.pop(c);
    } catch (_) {
      if (c.mounted)
        notice(
          c,
          'Не удалось установить напоминание.|Could not schedule reminder.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
