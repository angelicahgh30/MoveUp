import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:moveup/models/reminder.dart';
import 'package:moveup/services/social_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class WorkoutReminders {
  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  static final notice = ValueNotifier<String?>(null);
  static Future<void> _queue = Future.value();
  static bool _zonesReady = false;
  static String? _asked;

  static List<dynamic>? parse(String? payload) {
    if (payload == null || !payload.startsWith('workout:')) return null;
    try {
      final fields = jsonDecode(payload.substring(8));
      if (fields case [
        String _,
        String _,
        int _,
        int _,
        int _,
        String _,
        String _,
        bool _,
      ]) {
        return fields;
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  static tz.TZDateTime next(tz.TZDateTime now, int day, int hour, int minute) {
    final delta = (day - now.weekday) % 7;
    final first = tz.TZDateTime(
      now.location,
      now.year,
      now.month,
      now.day + delta,
      hour,
      minute,
    );
    return first.isAfter(now)
        ? first
        : tz.TZDateTime(
            now.location,
            now.year,
            now.month,
            now.day + delta + 7,
            hour,
            minute,
          );
  }

  static Future<void> refresh(String? uid, List<Reminder> reminders) {
    if (!supported) return Future.value();
    _queue = _queue.then((_) => _apply(uid, reminders)).catchError((
      Object error,
    ) {
      debugPrint('Jadwal notifikasi: $error');
      notice.value =
          'Jadwal tersimpan. Gagal memperbarui notifikasi di perangkat ini.';
    });
    return _queue;
  }

  static Future<void> _apply(String? uid, List<Reminder> reminders) async {
    await SocialNotifications.initializePlugin();
    final plugin = SocialNotifications.plugin;
    final pending = await plugin.pendingNotificationRequests();
    final scheduled = {
      for (final p in pending)
        if (parse(p.payload) != null) p.payload!: p,
    };
    final active = reminders.where((r) => r.enabled && r.days.isNotEmpty);
    if (uid == null || active.isEmpty) {
      for (final old in scheduled.values) {
        await plugin.cancel(id: old.id);
      }
      if (uid == null) _asked = null;
      notice.value = null;
      return;
    }
    if (!_zonesReady) {
      tzdata.initializeTimeZones();
      _zonesReady = true;
    }
    const channel = MethodChannel('moveup/timezone');
    final zone = tz.getLocation((await channel.invokeMethod<String>('local'))!);
    final now = tz.TZDateTime.now(zone);
    final android = SocialNotifications.android;
    bool allowed;
    var exact = true;
    if (android) {
      final platform = SocialNotifications.platform;
      if (_asked != uid) await SocialNotifications.requestPermission();
      allowed = await platform.areNotificationsEnabled() == true;
      exact = await platform.canScheduleExactNotifications() == true;
    } else {
      final platform = plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()!;
      if (_asked != uid) {
        await platform.requestPermissions(
          alert: true,
          sound: true,
          badge: false,
        );
      }
      allowed = (await platform.checkPermissions())?.isEnabled == true;
    }
    _asked = uid;
    final desired = <({Reminder reminder, String payload, tz.TZDateTime at})>[];
    for (final r in active) {
      for (final day in r.days.toSet()) {
        final payload =
            'workout:${jsonEncode([uid, r.id, day, r.hour, r.minute, r.sportTypeId, zone.name, exact])}';
        desired.add((
          reminder: r,
          payload: payload,
          at: next(now, day, r.hour, r.minute),
        ));
      }
    }
    desired.sort((a, b) => a.at.compareTo(b.at));
    final capacity = android ? 500 : 64;
    final slots = (capacity - (pending.length - scheduled.length)).clamp(
      0,
      capacity,
    );
    final kept = desired.take(slots).toList();
    final keys = kept.map((e) => e.payload).toSet();
    for (final stale in scheduled.keys.where((k) => !keys.contains(k))) {
      await plugin.cancel(id: scheduled[stale]!.id);
    }
    final used = pending.map((p) => p.id).toSet();
    var id = 20000;
    for (final entry in kept) {
      final r = entry.reminder;
      final previous = scheduled[entry.payload];
      if (previous != null && previous.title == r.title) continue;
      while (used.contains(id)) {
        id++;
      }
      final action = 'Mulai ${r.sportType.label.toLowerCase()}';
      await plugin.zonedSchedule(
        id: previous?.id ?? id++,
        title: r.title,
        body: 'Waktunya latihan. $action sekarang.',
        payload: entry.payload,
        scheduledDate: entry.at,
        matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        androidScheduleMode: exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'workout_reminders',
            'Pengingat latihan',
            importance: Importance.high,
            priority: Priority.high,
            actions: [
              AndroidNotificationAction(
                'start',
                action,
                showsUserInterface: true,
              ),
            ],
          ),
          iOS: const DarwinNotificationDetails(categoryIdentifier: 'workout'),
        ),
      );
    }
    notice.value = !allowed
        ? 'Aktifkan izin notifikasi MoveUp di pengaturan HP untuk menerima pengingat.'
        : desired.length > slots
        ? 'Batas perangkat tercapai. Hanya $slots jadwal mingguan terdekat yang aktif.'
        : !exact
        ? 'Untuk pengingat tepat waktu, izinkan Alarm dan pengingat untuk MoveUp di pengaturan HP.'
        : null;
  }
}
