import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// `.skeleton-shine`: solid grey base + one skewed white sweep (1.4s, infinite).
class Shimmer extends StatefulWidget {
  const Shimmer({this.radius = BorderRadius.zero, this.width, this.height, super.key});
  final BorderRadius radius;
  final double? width;
  final double? height;

  static Color base(BuildContext context) => DD.of(context).dark ? const Color(0xFF3A4458) : const Color(0xFF8B93A1);

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: widget.radius,
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: ColoredBox(
          color: Shimmer.base(context),
          child: LayoutBuilder(
            builder: (_, box) {
              final w = box.maxWidth.isFinite ? box.maxWidth : 200.0;
              final band = w * 0.55;
              return AnimatedBuilder(
                animation: _c,
                builder: (_, _) {
                  final t = Curves.easeInOut.transform(_c.value);
                  return Stack(
                    children: [
                      Positioned(
                        top: 0,
                        bottom: 0,
                        left: -w * 0.6 + t * band * 2.8,
                        width: band,
                        child: Transform(
                          transform: Matrix4.skewX(-0.314),
                          alignment: Alignment.center,
                          child: const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Color(0x00FFFFFF),
                                  Color(0x1FFFFFFF),
                                  Color(0x73FFFFFF),
                                  Color(0x1FFFFFFF),
                                  Color(0x00FFFFFF),
                                ],
                                stops: [0, 0.35, 0.5, 0.65, 1],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
