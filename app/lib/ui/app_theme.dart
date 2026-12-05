import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Shared spacing and shape tokens for the presentation layer.
abstract final class AppSpace {
  static const xxs = 4.0;
  static const xs = 8.0;
  static const sm = 16.0;
  static const md = 24.0;
  static const lg = 32.0;
  static const touch = 48.0;
}

abstract final class AppRadius {
  static const control = 10.0;
  static const card = 12.0;
  static const dialog = 16.0;
  static const pill = 100.0;
}

abstract final class AppMotion {
  static const hover = Duration(milliseconds: 150);
  static const switchView = Duration(milliseconds: 200);
  static const expand = Duration(milliseconds: 240);
  static const open = Duration(milliseconds: 260);
  static const curve = Curves.easeOutCubic;

  static Duration effective(BuildContext context, Duration duration) =>
      MediaQuery.maybeOf(context)?.disableAnimations == true
      ? Duration.zero
      : duration;
}

abstract final class AppTheme {
  static const _lightPrimary = Color(0xFF315BB8);
  static const _darkPrimary = Color(0xFFADC5FF);

  static final ThemeData light = _build(Brightness.light);
  static final ThemeData dark = _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: dark ? _darkPrimary : _lightPrimary,
          brightness: brightness,
        ).copyWith(
          primary: dark ? _darkPrimary : _lightPrimary,
          onPrimary: dark ? const Color(0xFF15326C) : Colors.white,
          secondary: dark ? const Color(0xFF76D8CB) : const Color(0xFF0E766E),
          onSecondary: dark ? const Color(0xFF073F3A) : Colors.white,
          surface: dark ? const Color(0xFF1A2638) : Colors.white,
          onSurface: dark ? const Color(0xFFF0F4FA) : const Color(0xFF17263D),
          onSurfaceVariant: dark
              ? const Color(0xFFB8C6D9)
              : const Color(0xFF52647A),
          outline: dark ? const Color(0xFF41536A) : const Color(0xFFD7E0EA),
          error: dark ? const Color(0xFFFFB4BE) : const Color(0xFFB73548),
          onError: dark ? const Color(0xFF690018) : Colors.white,
        );
    final canvas = dark ? const Color(0xFF101827) : const Color(0xFFF5F7FA);
    final font = defaultTargetPlatform == TargetPlatform.windows
        ? 'Segoe UI'
        : 'Roboto';
    final text = Typography.material2021().black
        .apply(fontFamily: font)
        .copyWith(
          headlineMedium: TextStyle(
            fontFamily: font,
            fontSize: 28,
            height: 1.18,
            fontWeight: FontWeight.w700,
          ),
          titleLarge: TextStyle(
            fontFamily: font,
            fontSize: 20,
            height: 1.25,
            fontWeight: FontWeight.w700,
          ),
          titleMedium: TextStyle(
            fontFamily: font,
            fontSize: 16,
            height: 1.35,
            fontWeight: FontWeight.w600,
          ),
          bodyLarge: TextStyle(fontFamily: font, fontSize: 16, height: 1.45),
          bodyMedium: TextStyle(fontFamily: font, fontSize: 14, height: 1.45),
          labelMedium: TextStyle(fontFamily: font, fontSize: 13, height: 1.35),
        )
        .apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: font,
      textTheme: text,
      scaffoldBackgroundColor: canvas,
      canvasColor: canvas,
      dividerTheme: DividerThemeData(color: scheme.outlineVariant),
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(AppSpace.touch, AppSpace.touch),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.control),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(AppSpace.touch, AppSpace.touch),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          side: BorderSide(color: scheme.outline),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.control),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          borderSide: BorderSide(color: scheme.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        elevation: 0,
        height: 72,
        indicatorColor: scheme.primary.withValues(alpha: 0.12),
        labelTextStyle: WidgetStatePropertyAll(text.labelMedium),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.primary.withValues(alpha: 0.12),
        labelType: NavigationRailLabelType.all,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.dialog),
        ),
      ),
    );
  }
}
