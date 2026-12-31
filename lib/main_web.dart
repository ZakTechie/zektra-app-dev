import 'package:flutter/material.dart';

import 'schedule.dart';

/// نقطة تشغيل نسخة الويب: شاشة الجدول بشكل الأبلكيشن نفسه.
/// الأبلكيشن الأساسي (تسجيل الدخول والحضور) بيفضل زي ما هو في main.dart.
void main() => runApp(const JadwaliWebApp());

class JadwaliWebApp extends StatelessWidget {
  const JadwaliWebApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'جدولي',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF1A237E),
        useMaterial3: true,
      ),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child!,
      ),
      home: const SchedulePage(),
    );
  }
}
