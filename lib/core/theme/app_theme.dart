import 'package:flutter/material.dart';

const brand = Color(0xFFF19114);
const brandHover = Color(0xFFD97F0F);
const brandDark = Color(0xFF1A1F2E);
const ink = Color(0xFF0A0A0A);

/// Site design tokens from `frontend/src/styles/brand.css`.
class DD {
  DD._(this.dark);
  final bool dark;

  static DD of(BuildContext context) => DD._(Theme.of(context).brightness == Brightness.dark);

  Color get primarySoft => dark ? const Color(0x2EF19114) : const Color(0xFFFFF3E3);
  Color get black => dark ? const Color(0xFFE8EBF2) : ink;
  Color get white => dark ? brandDark : Colors.white;
  Color get muted => dark ? const Color(0xFF9AA3B5) : const Color(0xFF6B6B6B);
  Color get surface => dark ? const Color(0xFF242B3D) : const Color(0xFFF7F7F7);
  Color get border => dark ? const Color(0xFF343B4F) : const Color(0xFFE8E8E8);
  Color get elevated => dark ? const Color(0xFF222938) : Colors.white;
  Color get inkStrong => dark ? const Color(0xFFE8EBF2) : ink;
  List<BoxShadow> get shadowSoft => [
        BoxShadow(color: dark ? const Color(0x660A0E1C) : const Color(0x14000000), blurRadius: 30, offset: const Offset(0, 10)),
      ];
  List<BoxShadow> get shadowLift => [
        BoxShadow(color: dark ? const Color(0x800A0E1C) : const Color(0x240A0A0A), blurRadius: 50, offset: const Offset(0, 22)),
      ];
}

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final fg = dark ? const Color(0xFFE8EBF2) : ink;
  final scheme = ColorScheme.fromSeed(
    seedColor: brand,
    brightness: brightness,
    primary: brand,
    surface: dark ? brandDark : Colors.white,
    onSurface: fg,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Montserrat',
    scaffoldBackgroundColor: dark ? brandDark : Colors.white,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: fg, displayColor: fg, fontFamily: 'Montserrat'),
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? brandDark : Colors.white,
      foregroundColor: fg,
      elevation: 0,
      centerTitle: false,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: dark ? const Color(0xFF141824) : Colors.white,
      indicatorColor: brand.withValues(alpha: 0.18),
      labelTextStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: 'Montserrat', fontSize: 10, fontWeight: FontWeight.w800)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: brand,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontFamily: 'Montserrat', fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: fg,
        backgroundColor: dark ? brandDark : Colors.white,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        shape: const StadiumBorder(),
        side: BorderSide(color: dark ? const Color(0xFF343B4F) : const Color(0xFFE8E8E8), width: 1.5),
        textStyle: const TextStyle(fontFamily: 'Montserrat', fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xFF1C2230) : Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: dark ? const Color(0xFF343B4F) : const Color(0xFFE8E8E8))),
    ),
  );
}

class LogoWord extends StatelessWidget {
  const LogoWord({super.key, this.size = 22});
  final double size;

  @override
  Widget build(BuildContext context) {
    final digar = DD.of(context).black;
    return Text.rich(
      TextSpan(
        style: TextStyle(fontFamily: 'Appetite', fontSize: size, fontWeight: FontWeight.w700, color: digar, height: 1, letterSpacing: -0.4),
        children: const [
          TextSpan(text: 'Digar'),
          TextSpan(text: 'Dog', style: TextStyle(color: brand)),
        ],
      ),
    );
  }
}
