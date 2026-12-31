import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
      home: const WebHome(),
    );
  }
}

class WebHome extends StatefulWidget {
  const WebHome({super.key});

  @override
  State<WebHome> createState() => _WebHomeState();
}

class _WebHomeState extends State<WebHome> {
  final TextEditingController _ctrl = TextEditingController();
  String _code = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final saved = (p.getString('web_code') ?? '').trim();
      if (!mounted) return;
      setState(() {
        _code = saved;
        _ctrl.text = saved;
        _loading = false;
      });
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _open(String raw) async {
    final code = raw.trim();
    if (code.isEmpty) return;
    final p = await SharedPreferences.getInstance();
    await p.setString('web_code', code);
    if (!mounted) return;
    setState(() => _code = code);
  }

  Future<void> _reset() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('web_code');
    if (!mounted) return;
    setState(() => _code = '');
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_code.isEmpty) return _form();
    return Stack(
      children: [
        SchedulePage(code: _code),
        Positioned(
          left: 12,
          bottom: 12,
          child: FloatingActionButton.extended(
            onPressed: _reset,
            icon: const Icon(Icons.pin_outlined),
            label: const Text('كود تاني'),
          ),
        ),
      ],
    );
  }

  Widget _form() {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('جدولي',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 22, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    const Text('اكتب كودك لعرض جدولك الدراسي',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: Color(0xFF64748B))),
                    const SizedBox(height: 18),
                    TextField(
                      controller: _ctrl,
                      keyboardType: TextInputType.number,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onSubmitted: _open,
                      decoration: const InputDecoration(
                        labelText: 'الكود',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: () => _open(_ctrl.text),
                      style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14)),
                      child: const Text('عرض'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
