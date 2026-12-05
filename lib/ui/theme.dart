import 'package:material_ui/material_ui.dart';

/// Printivo brand, taken from the logo: deep navy, bright blue, orange.
abstract class C {
  static const navy = Color(0xFF021638);
  static const navy2 = Color(0xFF0A2A66);
  static const blue = Color(0xFF1E6BFF);
  static const blueSoft = Color(0xFFE7EFFF);
  static const orange = Color(0xFFFF9F1C);
  static const orangeSoft = Color(0xFFFFF3E0);
  static const bg = Color(0xFFF3F6FB);
  static const card = Colors.white;
  static const ink = Color(0xFF0B1B3F);
  static const sub = Color(0xFF55627A);
  static const line = Color(0xFFD8DFEC);
  static const seg = Color(0xFFEBEFF7);
  static const ok = Color(0xFF15803D);
  static const okSoft = Color(0xFFE3F5EA);
  static const bad = Color(0xFFC0262D);
  static const badSoft = Color(0xFFFDECEC);
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    fontFamily: 'Plex',
    colorScheme: ColorScheme.fromSeed(seedColor: C.blue, primary: C.blue, secondary: C.orange, surface: C.bg),
    scaffoldBackgroundColor: C.bg,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: C.ink, displayColor: C.ink, fontFamily: 'Plex'),
    appBarTheme: const AppBarTheme(backgroundColor: C.bg, foregroundColor: C.ink, elevation: 0, scrolledUnderElevation: 0, centerTitle: false,
        titleTextStyle: TextStyle(fontFamily: 'Plex', fontSize: 22, fontWeight: FontWeight.w700, color: C.ink)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFFF8FAFD),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: C.line, width: 1.5)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: C.line, width: 1.5)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: C.blue, width: 2)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: C.navy),
  );
}
