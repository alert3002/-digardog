import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Animated DigarDog splash: full original logo + «Дигар — Дог».
class AppSplash extends StatefulWidget {
  const AppSplash({required this.child, super.key});
  final Widget child;

  @override
  State<AppSplash> createState() => _AppSplashState();
}

class _AppSplashState extends State<AppSplash> with TickerProviderStateMixin {
  late final AnimationController _intro =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat(reverse: true);
  late final AnimationController _out =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 480));
  bool _show = true;

  @override
  void initState() {
    super.initState();
    _intro.forward();
    Future<void>.delayed(const Duration(milliseconds: 2200), () async {
      if (!mounted) return;
      await _out.forward();
      if (mounted) setState(() => _show = false);
    });
  }

  @override
  void dispose() {
    _intro.dispose();
    _pulse.dispose();
    _out.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return widget.child;

    final logoScale = Tween<double>(begin: 0.62, end: 1).animate(
      CurvedAnimation(parent: _intro, curve: const Interval(0, 0.7, curve: Curves.easeOutBack)),
    );
    final logoFade = CurvedAnimation(parent: _intro, curve: const Interval(0, 0.45, curve: Curves.easeOut));
    final titleFade = CurvedAnimation(parent: _intro, curve: const Interval(0.35, 0.85, curve: Curves.easeOut));
    final titleSlide = Tween<Offset>(begin: const Offset(0, 0.55), end: Offset.zero).animate(
      CurvedAnimation(parent: _intro, curve: const Interval(0.35, 1, curve: Curves.easeOutCubic)),
    );
    final fadeOut = Tween<double>(begin: 1, end: 0).animate(
      CurvedAnimation(parent: _out, curve: Curves.easeInCubic),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        FadeTransition(
          opacity: fadeOut,
          child: ColoredBox(
            color: Colors.white,
            child: AnimatedBuilder(
              animation: Listenable.merge([_intro, _pulse]),
              builder: (_, _) {
                final bob = 1 + 0.028 * math.sin(_pulse.value * math.pi);
                return SafeArea(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Opacity(
                          opacity: logoFade.value,
                          child: Transform.scale(
                            scale: logoScale.value * bob,
                            child: Image.asset(
                              'assets/logo.png',
                              width: 220,
                              height: 220,
                              fit: BoxFit.contain,
                              filterQuality: FilterQuality.high,
                              isAntiAlias: true,
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        FadeTransition(
                          opacity: titleFade,
                          child: SlideTransition(
                            position: titleSlide,
                            child: const Text.rich(
                              TextSpan(
                                style: TextStyle(
                                  fontFamily: 'Appetite',
                                  fontSize: 34,
                                  fontWeight: FontWeight.w700,
                                  height: 1.1,
                                  letterSpacing: -0.3,
                                ),
                                children: [
                                  TextSpan(text: 'Дигар', style: TextStyle(color: ink)),
                                  TextSpan(text: ' — ', style: TextStyle(color: ink)),
                                  TextSpan(text: 'Дог', style: TextStyle(color: brand)),
                                ],
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
