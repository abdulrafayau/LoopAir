import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../data/app_store.dart';
import '../data/models.dart';

class Reminder {
  final int id;
  final DateTime at;
  final String title;
  final String body;
  const Reminder(this.id, this.at, this.title, this.body);

  @override
  String toString() => '$id|${at.toIso8601String()}|$title|$body';
}

/// Phone notifications for the student's own schedule: an hour before each
/// event they registered for, and when an event ends while they are still
/// checked in. Planned on the device, so they also arrive offline.
class Reminders {
  Reminders._();

  static const _prefKey = 'loopair.reminders';
  static const _channel = AndroidNotificationDetails(
    'events',
    'Event reminders',
    channelDescription: 'Events you registered for, and a nudge to tap Leave',
    importance: Importance.high,
    priority: Priority.high,
  );

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static String? _planned;
  static Future<void> _queue = Future.value();

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Future<bool> enabled() async =>
      supported && ((await SharedPreferences.getInstance()).getBool(_prefKey) ?? false);

  static Future<void> _init() async {
    if (_ready) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/launcher_icon'),
        iOS: DarwinInitializationSettings(
            requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      ),
    );
    _ready = true;
  }

  /// Turns reminders on or off. Returns false when the phone refused.
  static Future<bool> setEnabled(bool on, AppStore store) async {
    if (!supported) return false;
    await _init();
    if (on) {
      final granted = defaultTargetPlatform == TargetPlatform.android
          ? await _plugin
              .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
              ?.requestNotificationsPermission()
          : await _plugin
              .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
              ?.requestPermissions(alert: true, badge: true, sound: true);
      if (granted == false) return false;
    }
    await (await SharedPreferences.getInstance()).setBool(_prefKey, on);
    _planned = null;
    await sync(store);
    return true;
  }

  /// What should be scheduled right now. Pure, so it can be tested.
  static List<Reminder> plan(AppStore store, DateTime now) {
    final u = store.currentUser;
    if (u == null || u.role != UserRole.student) return const [];
    final out = <Reminder>[];
    for (final e in store.myRegistrations) {
      // An hour's notice, or ten minutes when the event is closer than that.
      for (final lead in const [Duration(hours: 1), Duration(minutes: 10)]) {
        final at = e.startAt.subtract(lead);
        if (!at.isAfter(now)) continue;
        final when = lead.inHours > 0 ? 'in 1 hour' : 'in 10 minutes';
        out.add(Reminder(_id('start', e.id), at, '${e.title} starts $when',
            '${e.venue}. Scan the QR at the gate to check in.'));
        break;
      }
    }
    final open = store.openRecordFor(u.id);
    final event = open == null ? null : store.eventById(open.eventId);
    if (event != null && event.endAt.isAfter(now)) {
      out.add(Reminder(_id('leave', event.id), event.endAt, 'Leaving ${event.title}?',
          'Open LoopAir and slide to leave, so your slip is complete.'));
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out.take(40).toList(); // iOS keeps at most 64
  }

  static int _id(String kind, String eventId) {
    var h = 17;
    for (final c in '$kind:$eventId'.codeUnits) {
      h = (h * 31 + c) & 0x3fffffff;
    }
    return h;
  }

  /// Brings the phone's schedule in line with the store. Cheap when nothing
  /// changed, so it can run after every store update.
  static Future<void> sync(AppStore store) {
    if (!supported) return Future.value();
    return _queue = _queue.then((_) => _sync(store)).catchError((Object e) {
      debugPrint('Reminders failed: $e');
    });
  }

  static Future<void> _sync(AppStore store) async {
    final on = await enabled();
    final list = on ? plan(store, DateTime.now()) : const <Reminder>[];
    final key = list.join('\n');
    if (key == _planned) return;
    await _init();
    await _plugin.cancelAll();
    for (final r in list) {
      await _plugin.zonedSchedule(
        id: r.id,
        title: r.title,
        body: r.body,
        scheduledDate: tz.TZDateTime.from(r.at, tz.UTC),
        notificationDetails:
            const NotificationDetails(android: _channel, iOS: DarwinNotificationDetails()),
        // Inexact is fine here and needs no special "alarms" permission.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
    _planned = key;
  }
}
