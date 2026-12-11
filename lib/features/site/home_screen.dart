import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';

import '../../core/i18n/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/dd_icons.dart';
import '../../state/app_state.dart';

/// `frontend/src/pages/site/Home.jsx` + `styles/site/hero.css` (mobile breakpoints).
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with TickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 40))..repeat();
  late final AnimationController _float = AnimationController(vsync: this, duration: const Duration(milliseconds: 2500))
    ..repeat(reverse: true);
  late final AnimationController _blob1 = AnimationController(vsync: this, duration: const Duration(milliseconds: 4500))
    ..repeat(reverse: true);
  late final AnimationController _blob2 = AnimationController(vsync: this, duration: const Duration(milliseconds: 5500))
    ..repeat(reverse: true);
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat();
  late final AnimationController _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..forward();
  String geo = 'idle';

  @override
  void dispose() {
    _spin.dispose();
    _float.dispose();
    _blob1.dispose();
    _blob2.dispose();
    _pulse.dispose();
    _intro.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() => geo = 'locating');
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) setState(() => geo = 'denied');
        if (mounted) context.go('/points');
        return;
      }
      await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)),
      );
      if (mounted) {
        setState(() => geo = 'ok');
        context.go('/points');
      }
    } catch (_) {
      if (mounted) {
        setState(() => geo = 'denied');
        context.go('/points');
      }
    }
  }

  Animation<double> _step(double begin, double end) =>
      CurvedAnimation(parent: _intro, curve: Interval(begin, end, curve: Curves.easeOut));

  Widget _reveal(Widget child, double begin, {double dy = 0}) {
    final a = _step(begin, math.min(1, begin + 0.45));
    return AnimatedBuilder(
      animation: a,
      builder: (_, c) => Opacity(
        opacity: a.value,
        child: Transform.translate(offset: Offset(0, dy * (1 - a.value)), child: c),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider);
    final location = ref.watch(cartProvider).location;
    final t = DD.of(context);
    final words = tr(lang, 'heroTitle').split(' ');

    return LayoutBuilder(
      builder: (context, box) {
        // Fit the whole home hero in one viewport (header + tab bar already outside).
        const textBlock = 248.0;
        final visual = (math.min(box.maxWidth - 48, box.maxHeight - textBlock)).clamp(156.0, 220.0);
        final titleSize = box.maxHeight < 620 ? 28.0 : 32.0;
        return SizedBox(
          width: box.maxWidth,
          height: box.maxHeight,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(child: _DotGrid(dark: t.dark)),
              AnimatedBuilder(
                animation: _blob1,
                builder: (_, _) {
                  final v = Curves.easeInOut.transform(_blob1.value);
                  return Positioned(
                    right: -80 - 20 * v,
                    top: -100 - 16 * v,
                    child: const _Blob(size: 280, color: Color(0x47F19114)),
                  );
                },
              ),
              AnimatedBuilder(
                animation: _blob2,
                builder: (_, _) {
                  final v = Curves.easeInOut.transform(_blob2.value);
                  return Positioned(
                    left: -90 - 16 * v,
                    bottom: -70 - 12 * v,
                    child: const _Blob(size: 220, color: Color(0x24F19114)),
                  );
                },
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: AnimatedBuilder(
                        animation: _intro,
                        builder: (_, c) {
                          final s = Curves.elasticOut.transform(_step(0.1, 0.9).value);
                          return Opacity(
                            opacity: _step(0.1, 0.5).value,
                            child: Transform.scale(scale: 0.9 + 0.1 * s, child: c),
                          );
                        },
                        child: SizedBox(
                          width: visual,
                          height: visual,
                          child: _HeroVisual(
                            size: visual,
                            spin: _spin,
                            float: _float,
                            tagline: tr(lang, 'tagline'),
                            services: tr(lang, 'services'),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _reveal(_Eyebrow(text: tr(lang, 'eyebrow'), pulse: _pulse), 0, dy: 8),
                    const SizedBox(height: 8),
                    _reveal(
                      Text.rich(
                        TextSpan(
                          style: TextStyle(
                            fontSize: titleSize,
                            fontWeight: FontWeight.w900,
                            height: 1.12,
                            letterSpacing: -1.0,
                            color: t.black,
                          ),
                          children: [
                            for (var i = 0; i < words.length; i++)
                              TextSpan(text: '${words[i]} ', style: i == 0 ? const TextStyle(color: brand) : null),
                          ],
                        ),
                      ),
                      0.1,
                      dy: 16,
                    ),
                    const SizedBox(height: 6),
                    _reveal(
                      Text(
                        tr(lang, 'heroSub'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, height: 1.35, color: t.muted),
                      ),
                      0.2,
                    ),
                    const Spacer(),
                    _reveal(
                      Column(
                        children: [
                          location?['id'] != null
                              ? _BtnPrimary(
                                  label: tr(lang, 'openMenu'),
                                  expand: true,
                                  onTap: () => context.go('/menu/${location!['id']}'),
                                )
                              : _BtnPrimary(
                                  label: geo == 'locating' ? tr(lang, 'locating') : tr(lang, 'locate'),
                                  icon: DDIcon.target,
                                  expand: true,
                                  onTap: geo == 'locating' ? null : _locate,
                                ),
                          const SizedBox(height: 10),
                          _BtnOutline(label: tr(lang, 'listTitle'), expand: true, onTap: () => context.go('/points')),
                        ],
                      ),
                      0.3,
                      dy: 12,
                    ),
                    if (geo == 'denied') ...[
                      const SizedBox(height: 8),
                      Text(tr(lang, 'geoDenied'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.muted)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _HeroVisual extends StatelessWidget {
  const _HeroVisual({
    required this.size,
    required this.spin,
    required this.float,
    required this.tagline,
    required this.services,
  });
  final double size;
  final Animation<double> spin;
  final Animation<double> float;
  final String tagline;
  final String services;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final ring = size * 0.92;
    final glow = size * 0.68;
    final logo = size * 0.68;
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        RotationTransition(
          turns: spin,
          child: CustomPaint(size: Size.square(ring), painter: _DashedCircle()),
        ),
        // Solid white disk inside the dashed ring — clean corners behind the logo sign.
        Container(
          width: ring * 0.96,
          height: ring * 0.96,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: t.dark ? const Color(0xFFF7F7F7) : Colors.white,
            boxShadow: const [
              BoxShadow(color: Color(0x1A0A0A0A), blurRadius: 28, offset: Offset(0, 10)),
            ],
          ),
        ),
        Container(
          width: glow,
          height: glow,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [t.primarySoft.withValues(alpha: 0.55), t.primarySoft.withValues(alpha: 0)],
              stops: const [0, 0.7],
            ),
          ),
        ),
        AnimatedBuilder(
          animation: float,
          builder: (_, c) => Transform.translate(
            offset: Offset(0, -14 * Curves.easeInOut.transform(float.value)),
            child: c,
          ),
          child: SizedBox(
            width: logo,
            height: logo,
            child: Image.asset(
              'assets/logo.png',
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
              isAntiAlias: true,
            ),
          ),
        ),
        Positioned(
          top: size * 0.10,
          left: -size * 0.01,
          child: _Sticker(
            text: '🔥 $tagline',
            bg: t.dark ? const Color(0xFFE8EBF2) : ink,
            fg: t.dark ? brandDark : Colors.white,
            compact: size < 220,
          ),
        ),
        Positioned(
          bottom: size * 0.08,
          right: 0,
          child: _Sticker(text: services, bg: brand, fg: Colors.white, compact: size < 220),
        ),
      ],
    );
  }
}

class _DashedCircle extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0x73F19114)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    const dash = 6.0;
    const gap = 6.0;
    final r = size.width / 2 - 1;
    final c = Offset(size.width / 2, size.height / 2);
    final n = (2 * math.pi * r / (dash + gap)).floor();
    final step = 2 * math.pi / n;
    final sweep = step * dash / (dash + gap);
    for (var i = 0; i < n; i++) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), i * step, sweep, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _DotGrid extends StatelessWidget {
  const _DotGrid({required this.dark});
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.black, Colors.black, Colors.transparent],
        stops: [0, 0.3, 0.95],
      ).createShader(r),
      child: CustomPaint(painter: _DotPainter(dark ? const Color(0x12FFFFFF) : const Color(0x120A0A0A))),
    );
  }
}

class _DotPainter extends CustomPainter {
  _DotPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    for (double y = 0; y < size.height; y += 22) {
      for (double x = 0; x < size.width; x += 22) {
        canvas.drawCircle(Offset(x, y), 1, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotPainter old) => old.color != color;
}

class _Blob extends StatelessWidget {
  const _Blob({required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: 30, sigmaY: 30, tileMode: TileMode.decal),
        child: Container(width: size, height: size, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      ),
    );
  }
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow({required this.text, required this.pulse});
  final String text;
  final Animation<double> pulse;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: t.white,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: t.border),
        boxShadow: t.shadowSoft,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: pulse,
            builder: (_, _) {
              final v = math.sin(pulse.value * math.pi);
              return Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: brand,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Color.lerp(t.primarySoft, const Color(0x00F19114), v)!,
                      spreadRadius: 4 + 4 * v,
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.5, color: t.black)),
          ),
        ],
      ),
    );
  }
}

class _Sticker extends StatelessWidget {
  const _Sticker({required this.text, required this.bg, required this.fg, this.compact = false});
  final String text;
  final Color bg;
  final Color fg;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12, vertical: compact ? 6 : 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        boxShadow: DD.of(context).shadowLift,
      ),
      child: Text(
        text,
        softWrap: false,
        style: TextStyle(color: fg, fontSize: compact ? 11 : 12, fontWeight: FontWeight.w800, height: 1.35),
      ),
    );
  }
}

class _BtnPrimary extends StatelessWidget {
  const _BtnPrimary({required this.label, required this.onTap, this.icon, this.expand = false});
  final String label;
  final VoidCallback? onTap;
  final DDIcon? icon;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final child = Opacity(
      opacity: onTap == null ? 0.55 : 1,
      child: Container(
        height: 50,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF5A623), brand, Color(0xFFE07800)],
          ),
          boxShadow: const [
            BoxShadow(color: Color(0x59F19114), blurRadius: 18, offset: Offset(0, 8)),
            BoxShadow(color: Color(0x1A0A0A0A), blurRadius: 6, offset: Offset(0, 2)),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[DDIconView(icon!, size: 18, color: Colors.white), const SizedBox(width: 8)],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: -0.2),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: child) : child;
  }
}

class _BtnOutline extends StatelessWidget {
  const _BtnOutline({required this.label, required this.onTap, this.expand = false});
  final String label;
  final VoidCallback onTap;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final child = SizedBox(
      height: 50,
      child: Material(
        color: t.dark ? t.elevated : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: t.dark ? const Color(0x47F19114) : t.border, width: 1.5),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                DDIconView(DDIcon.pin, size: 17, color: t.black),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: t.black, fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: -0.2),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: child) : child;
  }
}
