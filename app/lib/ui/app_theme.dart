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
  static const lime = Color(0xFFB4FA16);
  static const ink = Color(0xFF0A100D);
  static const _lightPrimary = Color(0xFF385D00);
  static const _darkPrimary = lime;

  static final ThemeData light = _build(Brightness.light);
  static final ThemeData dark = _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(seedColor: lime, brightness: brightness)
        .copyWith(
          primary: dark ? _darkPrimary : _lightPrimary,
          primaryContainer: lime,
          onPrimaryContainer: ink,
          secondaryContainer: lime,
          onSecondaryContainer: ink,
          outlineVariant: dark
              ? const Color(0xff374039)
              : const Color(0xffDDE3DD),
          onPrimary: dark ? const Color(0xFF0A100D) : Colors.white,
          secondary: dark ? const Color(0xFFC5EE86) : const Color(0xFF416300),
          onSecondary: dark ? const Color(0xFF101810) : Colors.white,
          surface: dark ? const Color(0xFF171D19) : Colors.white,
          onSurface: dark ? const Color(0xFFFAFCF9) : const Color(0xFF0A100D),
          onSurfaceVariant: dark
              ? const Color(0xFFC5CEC7)
              : const Color(0xFF475149),
          outline: dark ? const Color(0xFF68756C) : const Color(0xFFA8B3AA),
          error: dark ? const Color(0xFFFFB4BE) : const Color(0xFFB73548),
          onError: dark ? const Color(0xFF690018) : Colors.white,
        );
    final canvas = dark ? const Color(0xFF0A100D) : const Color(0xFFF6F8F5);
    final font = defaultTargetPlatform == TargetPlatform.windows
        ? 'Segoe UI'
        : 'Roboto';
    final text = Typography.material2021().black
        .apply(fontFamily: font)
        .copyWith(
          headlineMedium: TextStyle(
            fontFamily: font,
            fontSize: 32,
            letterSpacing: -1,
            height: 1.18,
            fontWeight: FontWeight.w800,
          ),
          titleLarge: TextStyle(
            fontFamily: font,
            fontSize: 22,
            letterSpacing: -.5,
            height: 1.25,
            fontWeight: FontWeight.w800,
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
          backgroundColor: lime,
          foregroundColor: ink,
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
        indicatorColor: lime,
        labelTextStyle: WidgetStatePropertyAll(text.labelMedium),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: lime,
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

/// A shared preference keeps the current page and its navigation state alive.
class ThemePreference extends InheritedNotifier<ValueNotifier<ThemeMode>> {
  const ThemePreference({
    super.key,
    required super.notifier,
    required super.child,
  });
  static ValueNotifier<ThemeMode>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ThemePreference>()?.notifier;
}
