import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'analytics.dart';
import 'catalog.dart';
import 'edit.dart';
import 'export.dart';
import 'model.dart';
import 'notify.dart';
import 'passport.dart';
import 'settings.dart';
import 'store.dart';
import 'ui.dart';
import 'wishes.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Noto Sans',
    ], await rootBundle.loadString('assets/fonts/NotoSans-OFL.txt'));
    yield LicenseEntryWithLineBreaks([
      'Jost',
    ], await rootBundle.loadString('assets/fonts/Jost-OFL.txt'));
    yield LicenseEntryWithLineBreaks([
      'Playfair Display',
    ], await rootBundle.loadString('assets/fonts/Playfair-OFL.txt'));
  });
  final directory = await getApplicationSupportDirectory();
  runApp(InitApp(directory: Directory(p.join(directory.path, 'dollarium'))));
}

class InitApp extends StatefulWidget {
  final Directory directory;
  const InitApp({super.key, required this.directory});
  @override
  State<InitApp> createState() => _InitApp();
}

class _InitApp extends State<InitApp> {
  late Future<Store> init = _start();
  Future<Store> _start() async {
    final db = Store(widget.directory);
    await db.start();
    return db;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Store>(
    future: init,
    builder: (c, s) {
      if (s.data != null) return Dollarium(s.data!);
      return MaterialApp(
        theme: style(Brightness.light),
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: s.hasError
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Glyph(size: 82),
                        const Text(
                          'Не удалось открыть коллекцию / Could not open collection',
                        ),
                        TextButton(
                          onPressed: () => setState(() => init = _start()),
                          child: const Text('Повторить / Retry'),
                        ),
                      ],
                    )
                  : const CircularProgressIndicator(),
            ),
          ),
        ),
      );
    },
  );
}

class Dollarium extends StatefulWidget {
  final Store db;
  const Dollarium(this.db, {super.key});
  @override
  State<Dollarium> createState() => _AppState();
}

class _AppState extends State<Dollarium> with WidgetsBindingObserver {
  final nav = GlobalKey<NavigatorState>();
  LibraryData? data;
  DateTime? backgrounded;
  bool lock = false, authing = false;
  bool running = false, queued = false, failed = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.db.addListener(_schedule);
    reminders.onOpen = _go;
    _schedule();
    _notifyInit();
  }

  Future<void> _notifyInit() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      await reminders.start();
      if (mounted && data != null)
        await reminders.reconcile(widget.db, data!.prefs['language'] == 'en');
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.db.removeListener(_schedule);
    reminders.onOpen = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (authing) return;
    if (state == AppLifecycleState.paused) backgrounded = DateTime.now();
    if (state == AppLifecycleState.resumed &&
        data?.prefs['lock'] == 'true' &&
        backgrounded != null &&
        DateTime.now().difference(backgrounded!) > const Duration(minutes: 2)) {
      setState(() => lock = true);
    }
  }

  void _go(String rid) {
    if (lock || data == null || nav.currentState == null) return;
    reminders.pendingDoll = null;
    if (data!.dolls.any((r) => r['id'] == rid))
      nav.currentState!.push(MaterialPageRoute(builder: (_) => Passport(rid)));
  }

  void _schedule() {
    if (running) {
      queued = true;
      return;
    }
    _load();
  }

  Future<void> _load() async {
    running = true;
    try {
      final result = await LibraryData.load(widget.db);
      if (!mounted) return;
      final initial = data == null;
      setState(() {
        data = result;
        failed = false;
        if (initial) lock = result.prefs['lock'] == 'true';
      });
      final rid = reminders.pendingDoll;
      if (rid != null && !lock)
        WidgetsBinding.instance.addPostFrameCallback((_) => _go(rid));
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      running = false;
      if (queued && mounted) {
        queued = false;
        _schedule();
      }
    }
  }

  Future<void> unlock(BuildContext c) async {
    if (authing) return;
    setState(() => authing = true);
    try {
      final success = await LocalAuthentication().authenticate(
        localizedReason: tr(
          c,
          'Откройте коллекцию Dollarium|Unlock your Dollarium collection',
        ),
        persistAcrossBackgrounding: true,
      );
      if (success && mounted) {
        setState(() => lock = false);
        final rid = reminders.pendingDoll;
        if (rid != null) _go(rid);
      }
    } catch (_) {
      if (c.mounted)
        notice(
          c,
          'Не удалось подтвердить защиту устройства.|Could not confirm device protection.',
        );
    } finally {
      if (mounted) setState(() => authing = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final d = data;
    return MaterialApp(
      navigatorKey: nav,
      debugShowCheckedModeBanner: false,
      title: 'Dollarium',
      theme: style(Brightness.light),
      darkTheme: style(Brightness.dark),
      themeMode: switch (d?.prefs['theme']) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      locale: switch (d?.prefs['language']) {
        'en' => const Locale('en'),
        'system' => null,
        _ => const Locale('ru'),
      },
      supportedLocales: const [Locale('ru'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (c, child) {
        if (d == null) return child!;
        return DataScope(
          data: d,
          db: widget.db,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ExcludeSemantics(
                excluding: lock,
                child: AbsorbPointer(absorbing: lock, child: child),
              ),
              if (lock)
                const ModalBarrier(dismissible: false, color: Colors.black),
              if (lock)
                PopScope(
                  canPop: false,
                  child: Scaffold(
                    body: SafeArea(
                      child: Center(
                        child: EmptyBox(
                          Icons.lock_outline,
                          'Dollarium',
                          'Коллекция защищена|Collection locked',
                          action: FilledButton(
                            onPressed: authing ? null : () => unlock(c),
                            child: Text(tr(c, 'Разблокировать|Unlock')),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
      routes: {'/settings': (_) => const Settings()},
      home: d == null
          ? Scaffold(
              body: Center(
                child: failed
                    ? TextButton(
                        onPressed: _schedule,
                        child: const Text('Повторить / Retry'),
                      )
                    : const CircularProgressIndicator(),
              ),
            )
          : const Home(),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> {
  int index = 0;
  bool opened = false;
  @override
  Widget build(BuildContext c) {
    final scope = DataScope.of(c);
    if (!opened && scope.data.prefs['welcomed'] != 'true') {
      opened = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await showDialog<void>(
          context: c,
          builder: (c) => AlertDialog(
            icon: const Glyph(size: 76),
            title: const Text('Dollarium'),
            content: Text(
              tr(
                c,
                'Заведите паспорт для первой куклы: имя и фото уже достаточно. Характеристики, расходы и историю можно добавить позже. Всё хранится на этом устройстве.|Start with your first doll’s name and photo. Add details, expenses and history later. Everything stays on this device.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(tr(c, 'Пропустить|Skip')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c),
                child: Text(tr(c, 'В коллекцию|Open collection')),
              ),
            ],
          ),
        );
        await scope.db.setting('welcomed', 'true');
      });
    }
    return PopScope(
      canPop: index == 0,
      onPopInvokedWithResult: (did, _) {
        if (!did && index != 0) setState(() => index = 0);
      },
      child: Scaffold(
        body: IndexedStack(
          index: index,
          children: const [Catalog(), Wishes(), Analytics(), Profile()],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (i) => setState(() => index = i),
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.auto_stories_outlined),
              selectedIcon: const Icon(Icons.auto_stories),
              label: tr(c, 'Коллекция|Collection'),
            ),
            NavigationDestination(
              icon: const Icon(Icons.favorite_border),
              selectedIcon: const Icon(Icons.favorite),
              label: tr(c, 'Желания|Wishlist'),
            ),
            NavigationDestination(
              icon: const Icon(Icons.bar_chart_outlined),
              label: tr(c, 'Аналитика|Analytics'),
            ),
            NavigationDestination(
              icon: const Icon(Icons.person_outline),
              selectedIcon: const Icon(Icons.person),
              label: tr(c, 'Профиль|Profile'),
            ),
          ],
        ),
      ),
    );
  }
}

const profileLabels = {
  'name': 'Имя или псевдоним|Name or alias',
  'city': 'Город|City',
  'country': 'Страна|Country',
  'year': 'Коллекционирую с года|Collecting since',
  'role': 'Роль|Role',
  'description': 'О себе|About',
  'interests': 'Любимые направления|Interests',
  'social': 'Социальная сеть|Social link',
  'portfolio': 'Портфолио|Portfolio',
  'shop': 'Магазин|Shop',
};
const roles = [
  'Коллекционер|Collector',
  'Автор|Artist',
  'Кастомайзер|Customizer',
  'Скульптор|Sculptor',
  'Фотограф|Photographer',
  'Другое|Other',
];

class Profile extends StatelessWidget {
  const Profile({super.key});
  @override
  Widget build(BuildContext c) {
    final scope = DataScope.of(c), db = scope.db, d = scope.data;
    final actual = d.dolls.where(current).toList();
    final counts = <String, int>{};
    for (final r in actual) {
      final type = d.term(s(r, 'type_id'), english(c));
      if (type.isNotEmpty) counts.update(type, (x) => x + 1, ifAbsent: () => 1);
    }
    final top = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(c, 'Паспорт кукольника|Collector card')),
        actions: [
          IconButton(
            onPressed: () => Navigator.pushNamed(c, '/settings'),
            icon: const Icon(Icons.settings_outlined),
            tooltip: tr(c, 'Настройки|Settings'),
          ),
        ],
      ),
      body: FutureBuilder<(R?, R?)>(
        future: (() async => (
          await db.row('collector_profile', 'owner'),
          (await db.rows(
            'profile_photos',
            key: 'profile_id',
            value: 'owner',
            order: 'cover DESC, created DESC',
          )).firstOrNull,
        ))(),
        builder: (c, snapshot) {
          final profile = snapshot.data?.$1 ?? <String, Object?>{},
              pic = snapshot.data?.$2;
          final name = s(profile, 'name'), year = profile['year'] as int?;
          return ListView(
            padding: const EdgeInsets.fromLTRB(17, 5, 17, 28),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: ClipOval(
                          child: SizedBox.square(
                            dimension: 112,
                            child: LocalPhoto(db, pic),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        name.isEmpty ? tr(c, 'Коллекционер|Collector') : name,
                        style: Theme.of(c).textTheme.headlineMedium,
                        textAlign: TextAlign.center,
                      ),
                      if (s(profile, 'role').isNotEmpty)
                        Text(
                          tr(c, s(profile, 'role')),
                          textAlign: TextAlign.center,
                        ),
                      if (s(profile, 'city').isNotEmpty ||
                          s(profile, 'country').isNotEmpty)
                        Text(
                          [
                            s(profile, 'city'),
                            s(profile, 'country'),
                          ].where((x) => x.isNotEmpty).join(', '),
                          textAlign: TextAlign.center,
                        ),
                      const Divider(),
                      keyValue(c, 'Куклы|Dolls', '${actual.length}'),
                      keyValue(
                        c,
                        'Производители|Makers',
                        '${actual.map((r) => s(r, 'manufacturer_id')).where((x) => x.isNotEmpty).toSet().length}',
                      ),
                      if (year != null &&
                          year <= DateTime.now().year &&
                          year >= 1800)
                        keyValue(
                          c,
                          'Стаж (лет)|Years collecting',
                          '${DateTime.now().year - year}',
                        ),
                      if (top.isNotEmpty)
                        keyValue(
                          c,
                          'Любимые типы|Favorite types',
                          top.take(3).map((e) => e.key).join(', '),
                        ),
                    ],
                  ),
                ),
              ),
              for (final k in ['description', 'interests'])
                keyValue(c, profileLabels[k]!, s(profile, k)),
              for (final k in ['social', 'portfolio', 'shop'])
                if (s(profile, k).isNotEmpty)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr(c, profileLabels[k]!)),
                    subtitle: Text(s(profile, k)),
                    trailing: const Icon(Icons.open_in_new),
                    onTap: () async {
                      final url = Uri.tryParse(s(profile, k));
                      if (url == null ||
                          !['https', 'http'].contains(url.scheme) ||
                          url.host.isEmpty) {
                        notice(
                          c,
                          'Укажите ссылку с https://.|Use a link starting with https://.',
                        );
                        return;
                      }
                      if (!await launchUrl(
                            url,
                            mode: LaunchMode.externalApplication,
                          ) &&
                          c.mounted)
                        notice(
                          c,
                          'Не удалось открыть ссылку.|Could not open link.',
                        );
                    },
                  ),
              const SizedBox(height: 13),
              OutlinedButton.icon(
                onPressed: () => push(
                  c,
                  FieldsEditor(
                    title: 'Редактировать профиль|Edit profile',
                    row: profile,
                    keys: profileCols,
                    labels: profileLabels,
                    numbers: {'year'},
                    choices: {
                      'role': {for (final r in roles) r: r},
                    },
                    multiline: {'description', 'interests'},
                    onSave: (r) => db.save('collector_profile', {
                      'id': 'owner',
                      for (final k in profileCols) k: r[k],
                    }),
                  ),
                ),
                icon: const Icon(Icons.edit_outlined),
                label: Text(tr(c, 'Редактировать профиль|Edit profile')),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  if (await db.row('collector_profile', 'owner') == null)
                    await db.save('collector_profile', {'id': 'owner'});
                  if (c.mounted)
                    await push(
                      c,
                      Scaffold(
                        appBar: AppBar(title: Text(tr(c, 'Аватар|Avatar'))),
                        body: ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            const Photos(
                              table: 'profile_photos',
                              owner: 'profile_id',
                              ownerId: 'owner',
                              categories: {'portrait': 'Аватар|Avatar'},
                            ),
                          ],
                        ),
                      ),
                    );
                },
                icon: const Icon(Icons.photo_camera_outlined),
                label: Text(tr(c, 'Аватар|Avatar')),
              ),
              FilledButton.icon(
                onPressed: () => push(
                  c,
                  ExportPassport(
                    dolls: const [],
                    profile: profile,
                    profilePhoto: pic,
                  ),
                ),
                icon: const Icon(Icons.ios_share),
                label: Text(tr(c, 'Экспорт карточки|Export card')),
              ),
            ],
          );
        },
      ),
    );
  }
}
