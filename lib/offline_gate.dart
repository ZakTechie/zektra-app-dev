import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_offline/flutter_offline.dart';
import 'package:http/http.dart' as http;

import 'api.dart';

const _navy = Color(0xFF1A237E);

/// بيغطي التطبيق بشاشة "مفيش إنترنت" لو:
/// 1) الواي فاي والداتا مقفولين (flutter_offline)
/// 2) أو متوصل بشبكة بس النت مش شغال (فحص فعلي كل كام ثانية)
class OfflineGate extends StatefulWidget {
  const OfflineGate({super.key, required this.child});
  final Widget child;

  @override
  State<OfflineGate> createState() => _OfflineGateState();
}

class _OfflineGateState extends State<OfflineGate> with WidgetsBindingObserver {
  Timer? _timer;
  bool _reachable = true;
  bool _checking = false;
  int _fails = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _check());
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<bool> _responds(String url, bool Function(int) ok) async {
    try {
      final res =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 5));
      return ok(res.statusCode);
    } catch (_) {
      return false;
    }
  }

  Future<void> _check() async {
    if (_checking || !mounted) return;
    setState(() => _checking = true);
    // جوجل الأول، ولو فشل نجرب سيرفر الجامعة نفسه
    final online = await _responds(
            'https://clients3.google.com/generate_204', (s) => s == 204) ||
        await _responds('${Api.baseUrl}/api/ping', (s) => s < 500);
    if (!mounted) return;
    final wasReachable = _reachable;
    setState(() {
      _checking = false;
      _fails = online ? 0 : _fails + 1;
      // محاولتين فاشلتين ورا بعض عشان الشاشة ماترعش مع أي تهنيجة
      _reachable = _fails < 2;
    });
    if (!wasReachable && _reachable) Api.ping();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // التطبيق يفضل شغال تحت، فمفيش حاجة بتضيع لما النت يرجع
        widget.child,
        Positioned.fill(
          child: OfflineBuilder(
            debounceDuration: const Duration(seconds: 1),
            errorBuilder: (_) => const SizedBox.shrink(),
            connectivityBuilder: (context, connectivity, _) {
              // النسخ القديمة من الباكدج بترجّع قيمة واحدة، والجديدة بترجّع List
              final Object value = connectivity;
              final noNetwork = value is List
                  ? value.contains(ConnectivityResult.none)
                  : value == ConnectivityResult.none;
              final offline = noNetwork || !_reachable;
              return AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                child: offline
                    ? _OfflineScreen(
                        noNetwork: noNetwork,
                        checking: _checking,
                        onRetry: _check,
                      )
                    : const SizedBox.shrink(),
              );
            },
            child: const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }
}

class _OfflineScreen extends StatefulWidget {
  const _OfflineScreen({
    required this.noNetwork,
    required this.checking,
    required this.onRetry,
  });

  final bool noNetwork;
  final bool checking;
  final VoidCallback onRetry;

  @override
  State<_OfflineScreen> createState() => _OfflineScreenState();
}

class _OfflineScreenState extends State<_OfflineScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _float = AnimationController(
      vsync: this, duration: const Duration(seconds: 3))
    ..repeat();

  @override
  void initState() {
    super.initState();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: Material(
        color: Colors.white,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  children: [
                    // الصورة بتطفو لفوق ولتحت
                    AnimatedBuilder(
                      animation: _float,
                      child: Image.asset(
                        'assets/internet_offline.png',
                        errorBuilder: (_, __, ___) => const Icon(
                            Icons.wifi_off_rounded,
                            size: 140,
                            color: _navy),
                      ),
                      builder: (_, child) => Transform.translate(
                        offset: Offset(
                            0, math.sin(_float.value * 2 * math.pi) * 8),
                        child: child,
                      ),
                    ),
                    const SizedBox(height: 24),
                    const Text('مفيش اتصال بالإنترنت',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: _navy)),
                    const SizedBox(height: 10),
                    Text(
                      widget.noNetwork
                          ? 'شغّل الواي فاي أو بيانات الموبايل.'
                          : 'إنت متوصل بالشبكة بس النت مش شغال. جرّب شبكة تانية.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 15, height: 1.6, color: Colors.black54),
                    ),
                    const SizedBox(height: 28),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: FilledButton.icon(
                        onPressed: widget.checking ? null : widget.onRetry,
                        icon: const Icon(Icons.refresh),
                        label: Text(
                            widget.checking ? 'جاري الفحص...' : 'حاول تاني'),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text('الشاشة هتختفي لوحدها أول ما النت يرجع',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: Colors.black45)),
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
