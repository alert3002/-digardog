import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'shimmer.dart';

/// `components/FoodImage.jsx`: shimmer + percent while loading, 280ms fade-in,
/// logo on a soft radial gradient when there is no image or it failed.
///
/// Uses [CachedNetworkImage] (not [Image] + [ScrollAwareImageProvider]) so closing
/// a modal mid-load does not throw "deactivated widget's ancestor".
class FoodImage extends StatefulWidget {
  const FoodImage({required this.src, this.size, this.radius = 0, this.progress = true, super.key});
  final String src;
  final double? size;
  final double radius;
  final bool progress;

  @override
  State<FoodImage> createState() => _FoodImageState();
}

class _FoodImageState extends State<FoodImage> {
  int _fake = 0;
  int _real = 0;
  bool _loaded = false;
  bool _failed = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(covariant FoodImage old) {
    super.didUpdateWidget(old);
    if (old.src != widget.src) _start();
  }

  void _start() {
    _tick?.cancel();
    _fake = 0;
    _real = 0;
    _loaded = false;
    _failed = false;
    if (widget.src.isEmpty) return;
    _tick = Timer.periodic(const Duration(milliseconds: 110), (_) {
      if (!mounted || _loaded) return;
      setState(() => _fake = math.min(92, _fake + (_fake < 35 ? 5 : _fake < 65 ? 3 : 1)));
    });
  }

  void _markLoaded() {
    if (!mounted || _loaded) return;
    _tick?.cancel();
    setState(() => _loaded = true);
  }

  void _markFailed() {
    if (!mounted || _failed) return;
    _tick?.cancel();
    setState(() => _failed = true);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Widget _placeholder(DD t) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.2),
            colors: [t.dark ? t.elevated : Colors.white, t.primarySoft],
          ),
        ),
        child: Center(
          child: FractionallySizedBox(
            widthFactor: 0.55,
            heightFactor: 0.55,
            child: Opacity(
              opacity: 0.9,
              child: Image.asset(
                'assets/logo.png',
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
                isAntiAlias: true,
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final Widget child;
    if (widget.src.isEmpty || _failed) {
      child = _placeholder(t);
    } else {
      final percent = math.max(0, math.min(99, math.max(_fake, _real)));
      child = ColoredBox(
        color: Shimmer.base(context),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (!_loaded) const Shimmer(),
            CachedNetworkImage(
              imageUrl: widget.src,
              fit: BoxFit.cover,
              fadeInDuration: const Duration(milliseconds: 280),
              fadeOutDuration: Duration.zero,
              // octo_image forbids placeholder + progressIndicatorBuilder together.
              errorWidget: (_, _, _) {
                WidgetsBinding.instance.addPostFrameCallback((_) => _markFailed());
                return const SizedBox.shrink();
              },
              imageBuilder: (_, image) {
                WidgetsBinding.instance.addPostFrameCallback((_) => _markLoaded());
                // DecorationImage avoids ScrollAwareImageProvider (safe after modal close).
                return DecoratedBox(
                  decoration: BoxDecoration(image: DecorationImage(image: image, fit: BoxFit.cover)),
                );
              },
              progressIndicatorBuilder: (_, _, progress) {
                final total = progress.totalSize;
                if (total != null && total > 0) {
                  final p = (progress.downloaded * 100 / total).round();
                  if (p > _real) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && p > _real) setState(() => _real = p);
                    });
                  }
                }
                return const SizedBox.shrink();
              },
            ),
            if (!_loaded && widget.progress)
              Center(
                child: Text(
                  '$percent%',
                  style: const TextStyle(
                    fontSize: 17,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.34,
                    color: Color(0xF2FFFFFF),
                    fontFeatures: [FontFeature.tabularFigures()],
                    shadows: [Shadow(color: Color(0x59000000), blurRadius: 2, offset: Offset(0, 1))],
                  ),
                ),
              ),
          ],
        ),
      );
    }
    final clipped = ClipRRect(borderRadius: BorderRadius.circular(widget.radius), child: child);
    return widget.size == null ? clipped : SizedBox(width: widget.size, height: widget.size, child: clipped);
  }
}
