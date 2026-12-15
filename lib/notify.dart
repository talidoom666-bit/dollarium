import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'model.dart';
import 'store.dart';

final reminders = Notifications();
const reminderKinds = {
  'arrival': 'Получение куклы|Doll arrival',
  'installment': 'Платёж по рассрочке|Installment',
  'exhibit': 'Выставка|Exhibition',
  'repair': 'Обслуживание или ремонт|Maintenance or repair',
  'backup': 'Резервная копия|Backup',
  'custom': 'Своё напоминание|Custom reminder',
};

class Notifications {
  final _plugin = FlutterLocalNotificationsPlugin();
  String? pendingDoll;
  void Function(String)? onOpen;
  bool ready = false;
  void _open(NotificationResponse r) {
    final id = r.payload;
    if (id != null && id.isNotEmpty) {
      pendingDoll = id;
      onOpen?.call(id);
    }
  }

  Future<void> start() async {
    if (ready) return;
    tzdata.initializeTimeZones();
    try {
      tz.setLocalLocation(
        tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier),
      );
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: _open,
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true &&
        launch?.notificationResponse != null)
      _open(launch!.notificationResponse!);
    ready = true;
  }

  Future<bool> permission() async {
    await start();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null)
      return await android.requestNotificationsPermission() ?? false;
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null)
      return await ios.requestPermissions(
            alert: true,
            badge: false,
            sound: true,
          ) ??
          false;
    return false;
  }

  Future<void> schedule(R entry, bool en) async {
    await start();
    final when = DateTime.tryParse(s(entry, 'when'));
    if (when == null || !when.isAfter(DateTime.now())) return;
    final notification = n(entry, 'notification_id');
    if (notification == 0) throw StateError('Notification id missing');
    await _plugin.zonedSchedule(
      id: notification,
      title: s(entry, 'name'),
      body: bi(reminderKinds[s(entry, 'kind')] ?? reminderKinds['custom']!, en),
      scheduledDate: tz.TZDateTime.from(when, tz.local),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'dollarium_reminders',
          'Dollarium',
          channelDescription: 'Reminder messages',
        ),
        iOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: s(entry, 'doll_id'),
    );
  }

  Future<void> cancel(int id) async {
    await start();
    if (id != 0) await _plugin.cancel(id: id);
  }

  Future<void> reconcile(Store db, bool en) async {
    await start();
    final rows = await db.rows('reminders');
    final active = rows.map((r) => n(r, 'notification_id')).toSet();
    for (final pending in await _plugin.pendingNotificationRequests()) {
      if (!active.contains(pending.id)) await cancel(pending.id);
    }
    for (final r in rows) {
      await schedule(r, en);
    }
  }
}
