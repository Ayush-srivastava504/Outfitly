import 'package:animations/animations.dart';
import 'package:flutter/material.dart';

import 'tokens.dart';

/// Design tokens: warm neutrals + one terracotta accent.
abstract final class AppColors {
  static const accent = Color(0xFFC2643C);
  static const accentDark = Color(0xFFE59670);
  static const lightBg = Color(0xFFF8F5F0);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSunken = Color(0xFFF0EBE3);
  static const darkBg = Color(0xFF141210);
  static const darkSurface = Color(0xFF1F1C19);
  static const darkSunken = Color(0xFF2A2622);
  static const ink = Color(0xFF2A2724);
  static const inkSoft = Color(0xFF6E665E);
}

/// Every Material button's label/icon dips and springs back when pressed — the app-wide "it reacted" cue.
Widget _pressedContent(BuildContext context, Set<WidgetState> states, Widget? child) => AnimatedScale(
  scale: states.contains(WidgetState.pressed) ? 0.92 : 1,
  duration: states.contains(WidgetState.pressed) ? Motion.fast : Motion.medium,
  curve: states.contains(WidgetState.pressed) ? Curves.easeOut : Motion.spring,
  child: child,
);

abstract final class AppTheme {
  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static TextTheme _text(TextTheme base, Color ink, Color soft) {
    TextStyle? d(TextStyle? s, double size, {double ls = -0.5, FontWeight w = FontWeight.w600}) =>
        s?.copyWith(fontFamily: Fonts.display, fontSize: size, fontWeight: w, letterSpacing: ls, height: 1.12, color: ink);
    TextStyle? b(TextStyle? s, {FontWeight? w, double? ls, Color? c}) =>
        s?.copyWith(fontFamily: Fonts.body, fontWeight: w, letterSpacing: ls, color: c ?? ink);
    return base.copyWith(
      displayLarge: d(base.displayLarge, 52, ls: -1.5),
      displayMedium: d(base.displayMedium, 42, ls: -1.2),
      displaySmall: d(base.displaySmall, 34, ls: -0.8),
      headlineLarge: d(base.headlineLarge, 30, ls: -0.6),
      headlineMedium: d(base.headlineMedium, 26, ls: -0.5),
      headlineSmall: d(base.headlineSmall, 22, ls: -0.3),
      titleLarge: d(base.titleLarge, 20, ls: -0.2),
      titleMedium: b(base.titleMedium, w: FontWeight.w700, ls: -0.1),
      titleSmall: b(base.titleSmall, w: FontWeight.w700),
      bodyLarge: b(base.bodyLarge, w: FontWeight.w500),
      bodyMedium: b(base.bodyMedium, w: FontWeight.w500),
      bodySmall: b(base.bodySmall, w: FontWeight.w500, c: soft),
      labelLarge: b(base.labelLarge, w: FontWeight.w700, ls: 0.1),
      labelMedium: b(base.labelMedium, w: FontWeight.w700, ls: 0.4),
      labelSmall: b(base.labelSmall, w: FontWeight.w700, ls: 0.6),
    );
  }

  static ThemeData _build(Brightness b) {
    final isDark = b == Brightness.dark;
    final bg = isDark ? AppColors.darkBg : AppColors.lightBg;
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final sunken = isDark ? AppColors.darkSunken : AppColors.lightSunken;
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.accent,
      brightness: b,
      primary: isDark ? AppColors.accentDark : AppColors.accent,
      surface: surface,
      surfaceContainerLowest: bg,
      surfaceContainerHighest: sunken,
    );
    final ink = scheme.onSurface;
    final soft = scheme.onSurfaceVariant;
    final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: b, fontFamily: Fonts.body);
    final text = _text(base.textTheme, ink, soft);
    final hairline = BorderSide(color: scheme.outlineVariant.withValues(alpha: isDark ? 0.35 : 0.55));

    return base.copyWith(
      scaffoldBackgroundColor: bg,
      textTheme: text,
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: surface,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: Radii.lgAll, side: hairline),
        clipBehavior: Clip.antiAlias,
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: Space.md),
        titleTextStyle: text.titleSmall,
        subtitleTextStyle: text.bodySmall,
        iconColor: soft,
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: const StadiumBorder(),
        side: hairline,
        labelStyle: text.labelLarge,
        backgroundColor: surface,
        selectedColor: scheme.primary.withValues(alpha: 0.14),
        checkmarkColor: scheme.primary,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: sunken.withValues(alpha: isDark ? 0.8 : 0.7),
        border: OutlineInputBorder(borderRadius: Radii.mdAll, borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: Radii.mdAll, borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: Radii.mdAll, borderSide: BorderSide(color: scheme.primary, width: 1.6)),
        errorBorder: OutlineInputBorder(borderRadius: Radii.mdAll, borderSide: BorderSide(color: scheme.error, width: 1.2)),
        contentPadding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 14),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 52),
          shape: RoundedRectangleBorder(borderRadius: Radii.mdAll),
          textStyle: text.labelLarge?.copyWith(fontSize: 15),
        ).copyWith(foregroundBuilder: _pressedContent, animationDuration: Motion.fast),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(borderRadius: Radii.mdAll),
          side: BorderSide(color: scheme.outlineVariant),
          textStyle: text.labelLarge,
        ).copyWith(foregroundBuilder: _pressedContent),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(textStyle: text.labelLarge).copyWith(foregroundBuilder: _pressedContent)),
      iconButtonTheme: IconButtonThemeData(style: const ButtonStyle(foregroundBuilder: _pressedContent)),
      segmentedButtonTheme: const SegmentedButtonThemeData(style: ButtonStyle(foregroundBuilder: _pressedContent)),
      splashFactory: InkSparkle.splashFactory,
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 2,
        highlightElevation: 4,
        shape: RoundedRectangleBorder(borderRadius: Radii.lgAll),
        extendedTextStyle: text.labelLarge,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 68,
        indicatorColor: scheme.primary.withValues(alpha: 0.14),
        indicatorShape: const StadiumBorder(),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => text.labelSmall?.copyWith(fontSize: 11.5, letterSpacing: 0, color: s.contains(WidgetState.selected) ? scheme.primary : soft),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? scheme.primary : soft, size: 24),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: scheme.outlineVariant,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.xl))),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: Radii.xlAll),
        titleTextStyle: text.headlineSmall,
        contentTextStyle: text.bodyMedium?.copyWith(color: soft),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFFF2ECE4) : AppColors.ink,
        contentTextStyle: text.bodyMedium?.copyWith(color: isDark ? AppColors.ink : Colors.white),
        actionTextColor: isDark ? AppColors.accent : AppColors.accentDark,
        shape: RoundedRectangleBorder(borderRadius: Radii.mdAll),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary, linearTrackColor: sunken),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant.withValues(alpha: 0.5), thickness: 1, space: 1),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: isDark ? const Color(0xFFF2ECE4) : AppColors.ink, borderRadius: Radii.smAll),
        textStyle: text.labelMedium?.copyWith(color: isDark ? AppColors.ink : Colors.white),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: SharedAxisPageTransitionsBuilder(transitionType: SharedAxisTransitionType.horizontal),        },
      ),
    );
  }
}
