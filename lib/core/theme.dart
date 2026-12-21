import 'package:flutter/material.dart';

import 'config.dart';

/// Design tokens for the Sawt Aljazair "premium civic" look.
/// Identity colours stay the Algerian green / white / red; neutrals are warmer and surfaces
/// use soft elevation instead of hard borders.
class AppTokens {
  static const double radiusS = 12;
  static const double radiusM = 16;
  static const double radiusL = 22;
  static const double gap = 12;
  static const Duration fast = Duration(milliseconds: 180);
  static const Duration medium = Duration(milliseconds: 280);

  static const lightBg = Color(0xFFF5F7F4);
  static const lightSurface = Colors.white;
  static const lightLine = Color(0xFFE6ECE7);
  static const darkBg = Color(0xFF0A0F0C);
  static const darkSurface = Color(0xFF131B16);
  static const darkLine = Color(0xFF223028);

  static const brandGradient = LinearGradient(
    begin: AlignmentDirectional.topStart,
    end: AlignmentDirectional.bottomEnd,
    colors: [kDeepGreen, kGreen, Color(0xFF10A055)],
  );

  /// Ring used around avatars that have unseen stories.
  static const storyGradient = SweepGradient(colors: [kRed, Color(0xFFFF8A3D), kGreen, Color(0xFF16B364), kRed]);

  static List<BoxShadow> softShadow(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (dark) return const [];
    return [
      BoxShadow(color: kDeepGreen.withValues(alpha: 0.06), blurRadius: 24, offset: const Offset(0, 8)),
      BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 4, offset: const Offset(0, 1)),
    ];
  }
}

const String kFontFamily = 'Cairo';

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final base = ColorScheme.fromSeed(seedColor: kGreen, brightness: b);
  final scheme = base.copyWith(
    primary: dark ? const Color(0xFF4FCB86) : kGreen,
    onPrimary: dark ? const Color(0xFF00301A) : Colors.white,
    secondary: kRed,
    onSecondary: Colors.white,
    error: const Color(0xFFD32F2F),
    surface: dark ? AppTokens.darkSurface : AppTokens.lightSurface,
    surfaceContainerLowest: dark ? AppTokens.darkBg : Colors.white,
    surfaceContainerLow: dark ? const Color(0xFF111814) : const Color(0xFFF9FBF9),
    surfaceContainer: dark ? const Color(0xFF17201A) : const Color(0xFFF1F5F2),
    surfaceContainerHigh: dark ? const Color(0xFF1C2620) : const Color(0xFFEAF0EC),
    surfaceContainerHighest: dark ? const Color(0xFF222E27) : const Color(0xFFE3EAE5),
    outlineVariant: dark ? AppTokens.darkLine : AppTokens.lightLine,
  );
  final radius = BorderRadius.circular(AppTokens.radiusM);
  final textTheme = (dark ? Typography.material2021().white : Typography.material2021().black).apply(
    fontFamily: kFontFamily,
    bodyColor: scheme.onSurface,
    displayColor: scheme.onSurface,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: b,
    colorScheme: scheme,
    fontFamily: kFontFamily,
    textTheme: textTheme.copyWith(
      titleLarge: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 0),
      titleMedium: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      bodyLarge: textTheme.bodyLarge?.copyWith(height: 1.55),
      bodyMedium: textTheme.bodyMedium?.copyWith(height: 1.5),
      labelLarge: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
    ),
    scaffoldBackgroundColor: dark ? AppTokens.darkBg : AppTokens.lightBg,
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.standard,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
    }),
    appBarTheme: AppBarTheme(
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      backgroundColor: dark ? AppTokens.darkBg : AppTokens.lightBg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: scheme.onSurface,
      titleTextStyle: TextStyle(fontFamily: kFontFamily, fontSize: 20, fontWeight: FontWeight.w800, color: scheme.onSurface),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusL),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: dark ? 1 : 0.7)),
      ),
    ),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.radiusM)),
      iconColor: scheme.onSurfaceVariant,
      titleTextStyle: TextStyle(fontFamily: kFontFamily, fontSize: 15, fontWeight: FontWeight.w700, color: scheme.onSurface),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xFF16201A) : Colors.white,
      border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: scheme.outlineVariant)),
      enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: scheme.outlineVariant)),
      focusedBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: scheme.primary, width: 1.6)),
      errorBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: scheme.error)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      hintStyle: TextStyle(color: scheme.onSurfaceVariant.withValues(alpha: 0.75)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: kGreen,
        foregroundColor: Colors.white,
        minimumSize: const Size(64, 52),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: const TextStyle(fontFamily: kFontFamily, fontWeight: FontWeight.w800, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        side: BorderSide(color: scheme.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: const TextStyle(fontFamily: kFontFamily, fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: scheme.primary,
        textStyle: const TextStyle(fontFamily: kFontFamily, fontWeight: FontWeight.w700),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: kGreen,
      foregroundColor: Colors.white,
      elevation: 3,
      highlightElevation: 6,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      extendedTextStyle: const TextStyle(fontFamily: kFontFamily, fontWeight: FontWeight.w800),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 68,
      elevation: 0,
      backgroundColor: dark ? const Color(0xFF0F1612) : Colors.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: kGreen.withValues(alpha: dark ? 0.28 : 0.13),
      indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontFamily: kFontFamily,
            fontSize: 11.5,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w600,
          )),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            size: 25,
            color: s.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant,
          )),
    ),
    tabBarTheme: TabBarThemeData(
      dividerColor: Colors.transparent,
      indicatorSize: TabBarIndicatorSize.tab,
      labelColor: Colors.white,
      unselectedLabelColor: scheme.onSurfaceVariant,
      labelStyle: const TextStyle(fontFamily: kFontFamily, fontWeight: FontWeight.w800, fontSize: 13.5),
      unselectedLabelStyle: const TextStyle(fontFamily: kFontFamily, fontWeight: FontWeight.w700, fontSize: 13.5),
      indicator: BoxDecoration(gradient: AppTokens.brandGradient, borderRadius: BorderRadius.circular(30)),
      splashBorderRadius: BorderRadius.circular(30),
      tabAlignment: TabAlignment.start,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.radiusL)),
      titleTextStyle: TextStyle(fontFamily: kFontFamily, fontSize: 19, fontWeight: FontWeight.w800, color: scheme.onSurface),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.radiusM)),
      textStyle: TextStyle(fontFamily: kFontFamily, fontWeight: FontWeight.w600, color: scheme.onSurface),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? const Color(0xFF1F2B24) : kInk,
      contentTextStyle: const TextStyle(fontFamily: kFontFamily, color: Colors.white, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.radiusM)),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
      side: BorderSide(color: scheme.outlineVariant),
      labelStyle: const TextStyle(fontFamily: kFontFamily, fontWeight: FontWeight.w700),
      selectedColor: kGreen.withValues(alpha: dark ? 0.3 : 0.14),
      showCheckmark: false,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : null),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? kGreen : null),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant.withValues(alpha: 0.6), space: 1),
  );
}
