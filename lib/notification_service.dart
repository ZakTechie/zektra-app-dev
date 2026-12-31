import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

// ====== إعدادات التذكير (عدّل هنا بس) ======

/// خليها true بعد ما تحط ملفات الصوت في:
/// android/app/src/main/res/raw/
const bool kUseCustomSound = true;

/// أيام التذكير (DateTime.monday = 1 ... DateTime.sunday = 7)
/// مثال لو مش عاوزه الجمعة والسبت: [7, 1, 2, 3, 4]
const List<int> kReminderDays = [1, 2, 3, 4, 7];

class _Reminder {
  final int slot; // رقم مميّز لكل تذكير
  final int hour;
  final int minute;
  final String title;
  final String body;
  final String sound; // اسم ملف الصوت في res/raw من غير الامتداد
  const _Reminder(
      this.slot, this.hour, this.minute, this.title, this.body, this.sound);
}

const _reminders = <_Reminder>[
  // تذكير الصبح 8:45
  _Reminder(1, 8, 45, 'ميعاد البصمة ⏰',
      'افتح التطبيق وسجّل حضورك قبل الساعة 9.', 'morning'),
  // تذكير الانصراف 3:30
  _Reminder(2, 15, 45, 'ميعاد البصمة ⏰',
      'متنساش تسجّل انصرافك من التطبيق.', 'evening'),
];

// ==========================================

class NotificationService {
  NotificationService._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  // لو غيّرت ملف الصوت لاحقاً، غيّر الرقم v2 لـ v3 (أندرويد بيحفظ صوت القناة أول مرة بس)
  static String _channelId(_Reminder r) =>
      kUseCustomSound ? 'fingerprint_${r.sound}_v2' : 'fingerprint_default_v2';

  static Future<void> init() async {
    if (_ready || !(Platform.isAndroid || Platform.isIOS)) return;

    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Africa/Cairo'));

    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    );
    await _plugin.initialize(settings);
    _ready = true;
  }

  /// بيطلب الصلاحيات ويجدول التذكيرات. آمن تناديه كل مرة التطبيق يفتح.
  static Future<void> scheduleReminders() async {
    if (!_ready) return;

    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();

    var mode = AndroidScheduleMode.inexactAllowWhileIdle;
    if (android != null) {
      var canExact = await android.canScheduleExactNotifications() ?? false;
      if (!canExact) {
        await android.requestExactAlarmsPermission();
        canExact = await android.canScheduleExactNotifications() ?? false;
      }
      if (canExact) mode = AndroidScheduleMode.exactAllowWhileIdle;
    }

    // نمسح القديم ونجدول من جديد عشان أي تعديل في الأوقات/الأيام يتطبّق
    await _plugin.cancelAll();

    for (final r in _reminders) {
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId(r),
          'تذكير البصمة (${r.hour}:${r.minute.toString().padLeft(2, '0')})',
          channelDescription: 'تنبيه بميعاد تسجيل الحضور والانصراف',
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
          sound: kUseCustomSound
              ? RawResourceAndroidNotificationSound(r.sound)
              : null,
          category: AndroidNotificationCategory.reminder,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentSound: true,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
      );

      for (final day in kReminderDays) {
        await _plugin.zonedSchedule(
          r.slot * 10 + day,
          r.title,
          r.body,
          _next(day, r.hour, r.minute),
          details,
          androidScheduleMode: mode,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        );
      }
    }
  }

  /// أقرب موعد قادم لليوم والساعة دي (بتوقيت القاهرة)
  static tz.TZDateTime _next(int weekday, int hour, int minute) {
    final now = tz.TZDateTime.now(tz.local);
    var d = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    while (d.weekday != weekday || !d.isAfter(now)) {
      d = tz.TZDateTime(tz.local, d.year, d.month, d.day + 1, hour, minute);
    }
    return d;
  }
}