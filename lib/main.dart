import 'package:flutter/material.dart';

import 'api.dart';
import 'location_gate.dart';
import 'notification_service.dart';
import 'offline_gate.dart';
import 'splash_screen.dart';
import 'update_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await NotificationService.init();
    await NotificationService.scheduleReminders();
  } catch (_) {
    // لو حصل أي خطأ في الإشعارات التطبيق يكمّل عادي
  }
  runApp(const SguApp());
}

class SguApp extends StatelessWidget {
  const SguApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: kAppName,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF1A237E),
        useMaterial3: true,
      ),
      // واجهة عربية من اليمين لليسار
      // البوابة الإجبارية لـ GPS بتغطي كل الشاشات (Splash / Login / Home)
      builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: UpdateGate(
              child: OfflineGate(child: LocationGate(child: child!)))),
      home: const SplashScreen(),
    );
  }
}