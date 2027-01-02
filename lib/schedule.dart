import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'schedule_xlsx.dart';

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

const _dayNamesEn = ['Sat.', 'Sun.', 'Mon.', 'Tue.', 'Wed.', 'Thur.'];

const _uniLogo = 'assets/university_logo.png';
const _facLogo = 'assets/faculty_logo.jpg';

String _hoursText(double h) =>
    h % 1 == 0 ? h.toStringAsFixed(0) : h.toStringAsFixed(1);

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

  bool _exporting = false;

  /// بيرسم نفس ويدجت الجدول اللي على الشاشة (بعرض ثابت وبعيد عن العين)
  /// ويرجّعه صورة، عشان الملف يطلع نفس الشكل بالظبط والعربي مظبوط.
  Future<Uint8List> _captureSheet(SchedulePerson person) async {
    for (final path in [_uniLogo, _facLogo]) {
      if (!mounted) break;
      await precacheImage(AssetImage(path), context, onError: (_, __) {});
    }
    if (!mounted) throw Exception('الشاشة اتقفلت');

    final key = GlobalKey();
    final entry = OverlayEntry(
      builder: (context) => Positioned(
        left: -10000,
        top: 0,
        width: 900,
        child: MediaQuery(
          // حجم خط ثابت مهما كانت إعدادات الموبايل
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
          child: RepaintBoundary(
            key: key,
            child: Material(
              color: Colors.white,
              child: _Sheet(person: person),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(entry);
    try {
      await WidgetsBinding.instance.endOfFrame;
      await Future.delayed(const Duration(milliseconds: 100));
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data!.buffer.asUint8List();
    } finally {
      entry.remove();
    }
  }

  Future<Uint8List> _buildPdf(SchedulePerson person) async {
    final picture = pw.MemoryImage(await _captureSheet(person));
    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(20),
        build: (_) =>
            pw.Center(child: pw.Image(picture, fit: pw.BoxFit.contain)),
      ),
    );
    return doc.save();
  }

  Future<Uint8List?> _asset(String path) async {
    try {
      final d = await rootBundle.load(path);
      return d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes);
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List> _buildExcel(SchedulePerson person) async {
    final sign = _sign[person.faculty];
    return buildScheduleXlsx(
      titleEn: 'Faculty of Computer and Information',
      termEn: 'Fall Term Time Table 2026 - 2027',
      titleAr: 'جدول العبئ التدريسي',
      nameLine: '${person.title} / ${person.name}',
      infoLine:
          'الكود ${person.code} • ${person.faculty} • ${_hoursText(person.hours)} ساعة أسبوعياً',
      dayNames: _dayNamesEn,
      emptyNote: 'الكود ده موجود، بس مفيش له سكاشن مسجّلة في الجدول الحالي.',
      rows: [
        for (final t in person.times)
          XlsxRow('${t[0]} - ${t[1]}', [
            for (var d = 0; d < 6; d++)
              [
                for (final s in person.slots)
                  if (s.day == d && s.start == t[0] && s.end == t[1])
                    [s.course, '${s.kind} ${s.group}', s.room],
              ],
          ]),
      ],
      rightLogo: await _asset(_uniLogo),
      leftLogo: await _asset(_facLogo),
      signatures: sign == null
          ? const []
          : [
              ['وكيل الكلية', sign[1]],
              ['عميد الكلية', sign[0]],
            ],
    );
  }

  Future<void> _export(SchedulePerson person, {required bool pdf}) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    final label = pdf ? 'PDF' : 'Excel';
    try {
      final bytes =
          pdf ? await _buildPdf(person) : await _buildExcel(person);
      final dir = await getApplicationDocumentsDirectory();
      final file = File(
          '${dir.path}/schedule_${person.code}.${pdf ? 'pdf' : 'xlsx'}');
      await file.writeAsBytes(bytes);
      await OpenFilex.open(file.path);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تم حفظ $label: ${file.path}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تصدير $label: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Widget _downloadButtons(SchedulePerson person) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 10,
          runSpacing: 6,
          children: [
            OutlinedButton.icon(
              onPressed:
                  _exporting ? null : () => _export(person, pdf: true),
              icon: const Icon(Icons.picture_as_pdf, color: Colors.red),
              label: const Text('تحميل PDF'),
            ),
            OutlinedButton.icon(
              onPressed:
                  _exporting ? null : () => _export(person, pdf: false),
              icon: const Icon(Icons.table_chart, color: Colors.green),
              label: const Text('تحميل Excel'),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final code = (widget.code ?? Api.code ?? '').trim();
    final person = _data?.people[code];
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

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Sheet(person: person, actions: _downloadButtons(person)),
        ],
      ),
    );
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.person, this.actions});

  final SchedulePerson person;

  /// أزرار التحميل تحت سطر الساعات (مش بتظهر في الملف المتصدّر)
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final navy = const Color(0xFF1A237E);
    final hours = _hoursText(person.hours);

    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: const [
                _Logo(path: _uniLogo),
                _Logo(path: _facLogo),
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
            const Text('جدول العبئ التدريسي',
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
            if (actions != null) actions!,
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
              LayoutBuilder(
                builder: (context, constraints) {
                  final tableW = math.max(constraints.maxWidth, 560.0);
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: tableW,
                      child: Stack(
                        children: [
                          Positioned(
                            top: 0,
                            bottom: 0,
                            right: 0,
                            width: tableW * (1.1 / (1.1 + 6 * 1.2)),
                            child: Container(color: const Color(0xFF9DC3E6)),
                          ),
                          Table(
                            border: TableBorder.all(
                                color: const Color(0xFF94A3B8), width: 1),
                            columnWidths: {
                              0: const FlexColumnWidth(1.1),
                              for (var i = 1; i <= 6; i++)
                                i: const FlexColumnWidth(1.2),
                            },
                            children: [
                              _headerRow(),
                              ...person.times.map(_timeRow),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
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
        constraints: const BoxConstraints(minHeight: 68),
        color: color,
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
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