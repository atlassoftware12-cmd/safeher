import 'package:material_ui/material_ui.dart';

class AppColors {
  static const bg = Color(0xFFFBF8F7);
  static const surface = Color(0xFFFFFFFF);
  static const ink = Color(0xFF1D1418);
  static const muted = Color(0xFF6F6468);
  static const line = Color(0xFFEADFE2);
  static const sos = Color(0xFFC4122F);
  static const sosDeep = Color(0xFF8E0C22);
  static const sosTint = Color(0xFFFCE9EC);
  static const safe = Color(0xFF1D7A52);
  static const safeTint = Color(0xFFE6F3EC);
  static const share = Color(0xFF5B3FD1);
  static const shareTint = Color(0xFFEEEAFB);
  static const warn = Color(0xFFB45309);
  static const warnTint = Color(0xFFFDF3E4);
}

const radius = 14.0;

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.sos,
    primary: AppColors.ink,
    onPrimary: Colors.white,
    secondary: AppColors.sos,
    error: AppColors.sos,
    surface: AppColors.surface,
    onSurface: AppColors.ink,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
  const text = TextTheme(
    headlineMedium: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, height: 1.2, color: AppColors.ink),
    titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.ink),
    titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.ink),
    bodyLarge: TextStyle(fontSize: 16, height: 1.45, color: AppColors.ink),
    bodyMedium: TextStyle(fontSize: 14, height: 1.45, color: AppColors.ink),
    bodySmall: TextStyle(fontSize: 13, height: 1.4, color: AppColors.muted),
    labelLarge: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.bg,
    textTheme: text,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.bg, foregroundColor: AppColors.ink, elevation: 0, scrolledUnderElevation: 0,
      centerTitle: false, titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.ink),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(54), shape: shape, textStyle: text.labelLarge,
      backgroundColor: AppColors.ink, foregroundColor: Colors.white,
    )),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(54), shape: shape, textStyle: text.labelLarge,
      foregroundColor: AppColors.ink, side: const BorderSide(color: AppColors.ink, width: 1.5),
    )),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: AppColors.ink)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: AppColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(radius), borderSide: const BorderSide(color: AppColors.line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(radius), borderSide: const BorderSide(color: AppColors.line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(radius), borderSide: const BorderSide(color: AppColors.ink, width: 1.5)),
      errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(radius), borderSide: const BorderSide(color: AppColors.sos)),
      labelStyle: const TextStyle(color: AppColors.muted),
    ),
    cardTheme: CardThemeData(
      color: AppColors.surface, elevation: 0, margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: const BorderSide(color: AppColors.line)),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.line, space: 1),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.surface, indicatorColor: AppColors.sosTint, height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
        fontSize: 12, fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
        color: s.contains(WidgetState.selected) ? AppColors.ink : AppColors.muted)),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
        color: s.contains(WidgetState.selected) ? AppColors.sos : AppColors.muted)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating, backgroundColor: AppColors.ink,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.bg, showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    ),
  );
}
