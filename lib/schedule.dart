import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

// ==================== البيانات ====================

class ScheduleSlot {
  final int day;
  final String start;
  final String end;
  final String course;
  final String kind;
  final String group;
  final String room;

  const ScheduleSlot({
    required this.day,
    required this.start,
    required this.end,
    required this.course,
    required this.kind,
    required this.group,
    required this.room,
  });

  factory ScheduleSlot.fromJson(Map<String, dynamic> j) => ScheduleSlot(
        day: (j['day'] as num?)?.toInt() ?? 0,
        start: (j['start'] ?? '').toString(),
        end: (j['end'] ?? '').toString(),
        course: (j['course'] ?? '').toString(),
        kind: (j['kind'] ?? '').toString(),
        group: (j['group'] ?? '').toString(),
        room: (j['room'] ?? '').toString(),
      );
}

class SchedulePerson {
  final String code;
  final String name;
  final String title;
  final String faculty;
  final double hours;
  final List<ScheduleSlot> slots;

  const SchedulePerson({
    required this.code,
    required this.name,
    required this.title,
    required this.faculty,
    required this.hours,
    required this.slots,
  });

  factory SchedulePerson.fromJson(String code, Map<String, dynamic> j) =>
      SchedulePerson(
        code: code,
        name: (j['name'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        faculty: (j['faculty'] ?? '').toString(),
        hours: (j['hours'] as num?)?.toDouble() ?? 0,
        slots: ((j['slots'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => ScheduleSlot.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );

  /// الصفوف الزمنية المختلفة مرتبة
  List<List<String>> get times {
    final set = <String>{};
    for (final s in slots) {
      set.add('${s.start}|${s.end}');
    }
    final list = set.map((e) => e.split('|')).toList();
    list.sort((a, b) => a[0].compareTo(b[0]));
    return list;
  }
}

class ScheduleData {
  final String semester;
  final Map<String, SchedulePerson> people;
  const ScheduleData(this.semester, this.people);
}

// ==================== التحميل ====================

class ScheduleRepo {
  /// لينك الفولدر اللي فيه manifest.json — لازم ينتهي بـ /
  /// سيبها فاضية لو عايز الأبلكيشن يشتغل من الملف اللي جوه الـ assets بس.
  static const String remoteBase = '';

  static Future<ScheduleData> load() async {
    // 1) نسخة محفوظة من آخر تحميل
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString('schedules_cache');
    final cachedSem = prefs.getString('schedules_semester') ?? '';

    // 2) محاولة التحميل من النت
    if (remoteBase.isNotEmpty) {
      try {
        final m = await http
            .get(Uri.parse('${remoteBase}manifest.json'))
            .timeout(const Duration(seconds: 6));
        if (m.statusCode == 200) {
          final man = jsonDecode(m.body) as Map<String, dynamic>;
          final url = (man['url'] ?? '').toString();
          final full = url.startsWith('http') ? url : '$remoteBase$url';
          final r = await http.get(Uri.parse(full)).timeout(const Duration(seconds: 10));
          if (r.statusCode == 200) {
            await prefs.setString('schedules_cache', r.body);
            await prefs.setString(
                'schedules_semester', (man['label'] ?? man['semester'] ?? '').toString());
            return _parse(r.body, (man['label'] ?? man['semester'] ?? '').toString());
          }
        }
      } catch (_) {
        // النت قطع — نكمّل بالنسخة المحفوظة
      }
    }

    if (cached != null && cached.isNotEmpty) {
      return _parse(cached, cachedSem);
    }

    // 3) الملف اللي جوه الأبلكيشن
    final raw = await rootBundle.loadString('assets/schedules.json');
    return _parse(raw, 'الفصل الدراسي الأول 2026 / 2027');
  }

  static ScheduleData _parse(String raw, String semester) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return ScheduleData(semester, const {});
    final people = <String, SchedulePerson>{};
    decoded.forEach((k, v) {
      if (v is Map) {
        people[k.toString()] =
            SchedulePerson.fromJson(k.toString(), Map<String, dynamic>.from(v));
      }
    });
    return ScheduleData(semester, people);
  }
}

// ==================== الشاشة ====================

const _dayNames = ['السبت', 'الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس'];
const _dayNamesEn = ['Sat.', 'Sun.', 'Mon.', 'Tue.', 'Wed.', 'Thur.'];

const _sign = <String, List<String>>{
  'الحاسبات والمعلومات': ['أ.د. مصطفي جاد الحق', 'أ.د. رشدي فاروق'],
};

class SchedulePage extends StatefulWidget {
  const SchedulePage({super.key, this.code});

  /// كود الشخص. لو null بيستخدم Api.code
  final String? code;

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  ScheduleData? _data;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await ScheduleRepo.load();
      if (!mounted) return;
      setState(() {
        _data = d;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذر تحميل الجدول';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final code = (widget.code ?? Api.code ?? '').trim();
    return Scaffold(
      appBar: AppBar(
        title: const Text('جدولي', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _ErrorView(message: _error!, onRetry: _load)
              : _content(code),
    );
  }

  Widget _content(String code) {
    final data = _data;
    if (data == null) return const SizedBox.shrink();

    if (code.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('مفيش كود مسجّل. سجّل دخول تاني.',
              textAlign: TextAlign.center),
        ),
      );
    }

    final person = data.people[code];
    if (person == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('الكود $code مش موجود في كشف الموظفين.',
              textAlign: TextAlign.center),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        _Sheet(person: person, semester: data.semester),
      ],
    );
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.person, required this.semester});

  final SchedulePerson person;
  final String semester;

  static const double _timeW = 88;
  static const double _dayW = 104;
  static const double _tableW = _timeW + _dayW * 6;

  @override
  Widget build(BuildContext context) {
    final navy = const Color(0xFF1A237E);
    final hours = person.hours % 1 == 0
        ? person.hours.toStringAsFixed(0)
        : person.hours.toStringAsFixed(1);

    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: const [
                _Logo(path: 'assets/university_logo.png'),
                _Logo(path: 'assets/faculty_logo.jpg'),
              ],
            ),
            const SizedBox(height: 8),
            const Text('Faculty of Computer and Information',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            const Text('Fall Term Time Table 2026 - 2027',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: Color(0xFF334155))),
            const SizedBox(height: 6),
            const Text('جدول العبء التدريسي',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text('${person.title} / ${person.name}',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 13.5, fontWeight: FontWeight.w800, color: navy)),
            const SizedBox(height: 2),
            Text('الكود ${person.code} • ${person.faculty} • $hours ساعة أسبوعياً',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B))),
            const SizedBox(height: 10),
            if (person.times.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 22),
                child: Text(
                  'الكود ده موجود، بس مفيش له سكاشن مسجّلة في الجدول الحالي.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                ),
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: _tableW,
                  child: Stack(
                    children: [
                      Positioned(
                        top: 0,
                        bottom: 0,
                        right: 0,
                        width: _timeW,
                        child: Container(color: const Color(0xFF9DC3E6)),
                      ),
                      Table(
                    border: TableBorder.all(color: const Color(0xFF94A3B8), width: 1),
                    columnWidths: {
                      0: const FixedColumnWidth(_timeW),
                      for (var i = 1; i <= 6; i++)
                        i: const FixedColumnWidth(_dayW),
                    },
                    children: [
                      _headerRow(),
                      ...person.times.map(_timeRow),
                    ],
                      ),
                    ],
                  ),
                ),
              ),
            if (_sign[person.faculty] != null) ...[
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _SignBlock(label: 'وكيل الكلية', name: _sign[person.faculty]![1]),
                  _SignBlock(label: 'عميد الكلية', name: _sign[person.faculty]![0]),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  TableRow _headerRow() {
    return TableRow(
      decoration: const BoxDecoration(color: Color(0xFF9DC3E6)),
      children: [
        _cell(const Text('Time',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800))),
        for (final d in _dayNamesEn)
          _cell(Text(d,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800))),
      ],
    );
  }

  TableRow _timeRow(List<String> t) {
    final here = <int, List<ScheduleSlot>>{};
    for (final s in person.slots) {
      if (s.start == t[0] && s.end == t[1]) {
        here.putIfAbsent(s.day, () => []).add(s);
      }
    }
    return TableRow(
      children: [
        _cell(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text('${t[0]} - ${t[1]}',
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800)),
          ),
          color: const Color(0xFF9DC3E6),
        ),
        for (var d = 0; d < 6; d++)
          _cell(here[d] == null
              ? const Text('—',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: Color(0xFFCBD5E1)))
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final s in here[d]!)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Column(children: [
                          Text(s.course,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 9.5, fontWeight: FontWeight.w700)),
                          Text('${s.kind} ${s.group}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 8.5, color: Color(0xFF475569))),
                          Text(s.room,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 8.5, fontWeight: FontWeight.w700)),
                        ]),
                      ),
                  ],
                )),
      ],
    );
  }

  Widget _cell(Widget child, {Color? color}) => Container(
        constraints: const BoxConstraints(minHeight: 58),
        color: color,
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 3),
        alignment: Alignment.center,
        child: child,
      );
}

class _Logo extends StatelessWidget {
  const _Logo({required this.path});
  final String path;

  @override
  Widget build(BuildContext context) => Image.asset(
        path,
        height: 44,
        errorBuilder: (_, __, ___) => const SizedBox(height: 44, width: 44),
      );
}

class _SignBlock extends StatelessWidget {
  const _SignBlock({required this.label, required this.name});
  final String label;
  final String name;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text(label,
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 3),
          Text(name, style: const TextStyle(fontSize: 11.5)),
        ],
      );
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 44),
              const SizedBox(height: 12),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(onPressed: onRetry, child: const Text('جرّب تاني')),
            ],
          ),
        ),
      );
}
