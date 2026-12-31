import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';

/// بيغطي التطبيق كله لما السيرفر يقول إن النسخة قديمة
class UpdateGate extends StatefulWidget {
  const UpdateGate({super.key, required this.child});
  final Widget child;

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) Api.ping();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, dynamic>?>(
      valueListenable: Api.update,
      child: widget.child,
      builder: (_, info, child) => Stack(
        fit: StackFit.expand,
        children: [
          child!,
          if (info != null) Positioned.fill(child: _UpdateScreen(info: info)),
        ],
      ),
    );
  }
}

class _UpdateScreen extends StatefulWidget {
  const _UpdateScreen({required this.info});
  final Map<String, dynamic> info;

  @override
  State<_UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<_UpdateScreen>
    with TickerProviderStateMixin {
  // حركة مستمرة: الصاروخ والنجوم والحلقات
  late final AnimationController _loop = AnimationController(
      vsync: this, duration: const Duration(seconds: 3))
    ..repeat();
  // دخول الشاشة مرة واحدة
  late final AnimationController _enter = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..forward();
  bool _busy = false;
  double? _progress; // null = حجم الملف لسه مش معروف
  bool _downloading = false;
  String? _apk; // مسار الملف بعد ما يخلص تحميل
  http.Client? _client;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  @override
  void dispose() {
    _client?.close();
    _loop.dispose();
    _enter.dispose();
    super.dispose();
  }

  Future<void> _update() async {
    var url = '${widget.info['url'] ?? ''}';
    if (url.startsWith('/')) url = '${Api.baseUrl}$url';
    if (url.isEmpty) {
      setState(() => _hint = 'كلّم الإدارة عشان تاخد النسخة الجديدة.');
      return;
    }
    // الآيفون مينفعش يثبّت من جوه التطبيق
    if (!Platform.isAndroid) {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      return;
    }
    // الملف نزل قبل كده: افتح التثبيت على طول
    if (_apk != null) return _install();

    setState(() {
      _downloading = true;
      _progress = null;
      _hint = null;
    });
    final client = _client = http.Client();
    IOSink? sink;
    try {
      final res = await client
          .send(http.Request('GET', Uri.parse(url)))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) throw const HttpException('bad status');
      final dir = await getTemporaryDirectory();
      final part = File('${dir.path}/sgu_update.part');
      sink = part.openWrite();
      final total = res.contentLength ?? 0;
      var received = 0;
      var percent = -1;
      await for (final chunk
      in res.stream.timeout(const Duration(seconds: 30))) {
        sink.add(chunk);
        received += chunk.length;
        final now = total > 0 ? received * 100 ~/ total : -1;
        if (now != percent && mounted) {
          percent = now;
          setState(() => _progress = now / 100);
        }
      }
      await sink.close();
      sink = null;
      if (total > 0 && received != total) {
        throw const HttpException('incomplete');
      }
      _apk = (await part.rename('${dir.path}/sgu_update.apk')).path;
      if (!mounted) return;
      setState(() => _downloading = false);
      await _install();
    } catch (_) {
      try {
        await sink?.close();
      } catch (_) {}
      if (mounted) {
        setState(() {
          _downloading = false;
          _hint = 'التحميل فشل. اتأكد من الإنترنت وحاول تاني.';
        });
      }
    } finally {
      client.close();
    }
  }

  Future<void> _install() async {
    final r = await OpenFilex.open(_apk!,
        type: 'application/vnd.android.package-archive');
    if (!mounted) return;
    setState(() => _hint = r.type == ResultType.done
        ? null
        : 'اسمح للتطبيق بتثبيت التحديثات، وبعدين دوس "تثبيت" تاني.');
  }

  String? _hint;

  Future<void> _retry() async {
    setState(() => _busy = true);
    await Api.ping();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final version = '${widget.info['latest_version'] ?? ''}';
    final message = '${widget.info['message'] ?? ''}';
    return Material(
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0D1245), Color(0xFF3949AB)],
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(
                child: CustomPaint(painter: _StarsPainter(_loop))),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(28),
                  child: FadeTransition(
                    opacity: _enter,
                    child: SlideTransition(
                      position: Tween(
                          begin: const Offset(0, 0.15), end: Offset.zero)
                          .animate(CurvedAnimation(
                          parent: _enter, curve: Curves.easeOutCubic)),
                      child: Column(
                        children: [
                          _rocket(),
                          const SizedBox(height: 24),
                          const Text('فيه تحديث جديد! 🎉',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800)),
                          if (version.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text('الإصدار $version',
                                style: const TextStyle(
                                    color: Colors.amberAccent, fontSize: 15)),
                          ],
                          const SizedBox(height: 14),
                          Text(message,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 16,
                                  height: 1.7)),
                          const SizedBox(height: 30),
                          if (_downloading) ...[
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: LinearProgressIndicator(
                                value: _progress,
                                minHeight: 12,
                                color: Colors.amberAccent,
                                backgroundColor: Colors.white24,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                                _progress == null
                                    ? 'جاري التحميل...'
                                    : 'جاري التحميل ${(_progress! * 100).round()}%',
                                style: const TextStyle(color: Colors.white)),
                          ] else
                            SizedBox(
                              width: double.infinity,
                              height: 52,
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    foregroundColor: const Color(0xFF1A237E)),
                                onPressed: _update,
                                icon: const Icon(Icons.system_update),
                                label: Text(
                                    _apk == null ? 'حدّث الآن' : 'تثبيت',
                                    style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700)),
                              ),
                            ),
                          TextButton(
                            onPressed: _busy ? null : _retry,
                            child: Text(
                                _busy ? 'جاري الفحص...' : 'إعادة المحاولة',
                                style:
                                const TextStyle(color: Colors.white70)),
                          ),
                          if (_hint != null)
                            Text(_hint!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: Colors.amberAccent)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _rocket() => SizedBox(
    width: 220,
    height: 220,
    child: AnimatedBuilder(
      animation: _loop,
      builder: (_, __) {
        final t = _loop.value;
        return Stack(
          alignment: Alignment.center,
          children: [
            // حلقات بتكبر وتختفي
            for (var i = 0; i < 3; i++)
              Container(
                width: 110 + 110 * ((t + i / 3) % 1),
                height: 110 + 110 * ((t + i / 3) % 1),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: Colors.white.withValues(
                          alpha: 0.45 * (1 - (t + i / 3) % 1)),
                      width: 2),
                ),
              ),
            // الصاروخ بيطلع وينزل
            Transform.translate(
              offset: Offset(0, sin(t * 2 * pi) * 10),
              child: Container(
                width: 120,
                height: 120,
                decoration: const BoxDecoration(
                    color: Colors.white, shape: BoxShape.circle),
                child: const Icon(Icons.rocket_launch,
                    size: 68, color: Color(0xFF1A237E)),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// نجوم بتتحرك لتحت كأن الصاروخ طالع
class _StarsPainter extends CustomPainter {
  _StarsPainter(this.t) : super(repaint: t);
  final Animation<double> t;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Random(7);
    for (var i = 0; i < 45; i++) {
      final x = r.nextDouble() * size.width;
      final y = (r.nextDouble() + t.value) % 1 * size.height;
      canvas.drawCircle(Offset(x, y), 0.8 + r.nextDouble() * 1.8,
          Paint()..color = Colors.white.withValues(alpha: 0.2 + r.nextDouble() * 0.5));
    }
  }

  @override
  bool shouldRepaint(_StarsPainter oldDelegate) => false;
}