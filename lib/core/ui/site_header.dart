import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../state/app_state.dart';
import '../i18n/strings.dart';
import '../theme/app_theme.dart';
import 'dd_icons.dart';

/// Mobile `SiteHeader` (frontend/src/components/SiteHeader.jsx + header.css @max-width 720).
class SiteHeader extends ConsumerWidget {
  const SiteHeader({super.key, this.showLocation = true});
  final bool showLocation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = DD.of(context);
    final mode = ref.watch(themeProvider);
    final location = ref.watch(cartProvider).location;
    final isDark = mode == ThemeMode.dark;

    final courier = ref.watch(authProvider).isCourier;
    final lang = ref.watch(localeProvider);
    String? chip;
    DDIcon chipIcon = DDIcon.pin;
    String chipRoute = '/points';
    if (courier) {
      chip = tr(lang, 'deliveries');
      chipIcon = DDIcon.truck;
      chipRoute = '/';
    } else if (showLocation && location != null) {
      chip = [
        location['display_name'] ?? location['name_ru'] ?? location['name'],
        location['display_address'] ?? location['address'],
      ].where((e) => e != null && '$e'.isNotEmpty).join(' · ');
    }

    return Container(
      decoration: BoxDecoration(
        color: t.dark ? const Color(0xF01A1F2E) : const Color(0xD1FFFFFF),
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 60,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => context.go('/'),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.asset(
                          'assets/logo.png',
                          width: 40,
                          height: 40,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.high,
                          isAntiAlias: true,
                          gaplessPlayback: true,
                        ),
                      ),
                      if (!courier) ...[
                        const SizedBox(width: 8),
                        const LogoWord(size: 17),
                      ],
                    ],
                  ),
                ),
                if (chip != null) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: GestureDetector(
                        onTap: () => context.go(chipRoute),
                        child: Container(
                          height: 36,
                          constraints: BoxConstraints(maxWidth: courier ? 140 : double.infinity),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(color: t.primarySoft, borderRadius: BorderRadius.circular(999)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              DDIconView(chipIcon, size: 16, color: brandHover),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  chip,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: brandHover, fontWeight: FontWeight.w700, fontSize: 13),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (courier) const Spacer(),
                ] else
                  const Spacer(),
                const SizedBox(width: 8),
                _Circle(
                  size: 40,
                  bg: t.surface,
                  onTap: () => ref.read(themeProvider.notifier).set(isDark ? ThemeMode.light : ThemeMode.dark),
                  child: DDIconView(isDark ? DDIcon.sun : DDIcon.moon, size: 18, color: isDark ? brand : t.black),
                ),
                const SizedBox(width: 8),
                _Circle(
                  size: 42,
                  bg: t.dark ? t.surface : t.inkStrong,
                  onTap: () {},
                  child: DDIconView(DDIcon.bell, size: 18, color: t.dark ? t.black : Colors.white),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Circle extends StatelessWidget {
  const _Circle({required this.size, required this.bg, required this.onTap, required this.child});
  final double size;
  final Color bg;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(width: size, height: size, child: Center(child: child)),
      ),
    );
  }
}

/// Page heading used under the shared header (site `h1` = 28 / 800).
class PageTitle extends StatelessWidget {
  const PageTitle(this.text, {super.key, this.trailing, this.inset = 20});
  final String text;
  final Widget? trailing;
  final double inset;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 20, inset, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, height: 1.15, letterSpacing: -0.56, color: DD.of(context).black),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
