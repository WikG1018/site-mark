import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sitemark/design_tokens.dart';
import 'package:sitemark/shared/theme/accent_swatches.dart'
    show kDefaultSeedColorArgb;

/// Builds a light [ColorScheme] from [seedColor], optionally preferring a
/// platform-supplied [dynamicColor] palette.
ColorScheme _buildLightScheme(Color seedColor, {ColorScheme? dynamicColor}) {
  return dynamicColor ??
      ColorScheme.fromSeed(seedColor: seedColor, brightness: Brightness.light);
}

/// Builds a dark [ColorScheme] from [seedColor], optionally preferring a
/// platform-supplied [dynamicColor] palette.
ColorScheme _buildDarkScheme(Color seedColor, {ColorScheme? dynamicColor}) {
  return dynamicColor ??
      ColorScheme.fromSeed(seedColor: seedColor, brightness: Brightness.dark);
}

/// Keep user accents separate from the neutral working surface. If the OS
/// supplies a paired Material You palette, use the entire palette unchanged.
ColorScheme _fieldPalette(ColorScheme source, Color seed) {
  final d = source.brightness == Brightness.dark;
  Color tone(int light, int dark) => Color(d ? dark : light);
  final plane = tone(0xfff2f4f6, 0xff101317);
  final tile = tone(0xffffffff, 0xff1d2126);
  final edge = tone(0xffdfe4e9, 0xff353b43);
  final ink = tone(0xff131c25, 0xfff4f6fa);
  final quiet = tone(0xff52606c, 0xffb4bfcb);
  final brand = seed.toARGB32() == kDefaultSeedColorArgb;
  final well = tone(0xffe9edf1, 0xff292e36);
  return source.copyWith(
    primary: brand ? tone(0xff006b57, 0xff6be1bd) : source.primary,
    onPrimary: brand ? tone(0xffffffff, 0xff00392f) : source.onPrimary,
    primaryContainer: brand
        ? tone(0xffd8f3ea, 0xff17483f)
        : source.primaryContainer,
    onPrimaryContainer: brand
        ? tone(0xff055444, 0xff9ef1dc)
        : source.onPrimaryContainer,
    onSecondaryContainer: brand
        ? tone(0xff005343, 0xffa0f9da)
        : source.onSecondaryContainer,
    secondaryContainer: brand
        ? tone(0xffd8efe9, 0xff18443b)
        : source.secondaryContainer,
    outline: tone(0xff78828d, 0xff93a0ad),
    outlineVariant: edge,
    surface: tile,
    onSurface: ink,
    onSurfaceVariant: quiet,
    surfaceContainerLowest: plane,
    surfaceContainerLow: tile,
    surfaceContainer: tile,
    surfaceContainerHigh: well,
    surfaceContainerHighest: well,
    surfaceTint: Colors.transparent,
  );
}

ThemeData _buildThemeData(ColorScheme colorScheme) {
  final isDark = colorScheme.brightness == Brightness.dark;
  final plane = colorScheme.surfaceContainerLowest;
  final tile = colorScheme.surface;
  final edge = colorScheme.outlineVariant;
  final ink = colorScheme.onSurface;
  final quiet = colorScheme.onSurfaceVariant;
  final active = colorScheme.primary;
  final base = ThemeData(
    colorScheme: colorScheme,
    useMaterial3: true,
    // MiSans (Xiaomi HyperOS) as the UI face; missing glyphs (rare hanzi,
    // emoji) fall through to the platform sans stack.
    fontFamily: 'MiSans',
    fontFamilyFallback: const <String>[
      'PingFang SC',
      'Microsoft YaHei',
      'Noto Sans SC',
      'Roboto',
      'sans-serif',
    ],
    // Cupertino buttons dim on press; ink splashes are not part of the iOS
    // press vocabulary. Android keeps the M3 InkSparkle.
    splashFactory: defaultTargetPlatform == TargetPlatform.iOS
        ? NoSplash.splashFactory
        : InkSparkle.splashFactory,
    scaffoldBackgroundColor: plane,
    appBarTheme: AppBarThemeData(
      backgroundColor: plane,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        fontFamily: 'MiSans',
        fontSize: 22,
        fontWeight: FontWeight.w600,
        letterSpacing: -.22,
        color: ink,
        height: 1.27,
      ),
    ),
    dividerTheme: DividerThemeData(thickness: .6, color: edge),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(AppRadius.sm),
      ),
      backgroundColor: tile,
      selectedColor: colorScheme.primaryContainer,
      checkmarkColor: active,
      side: BorderSide(color: edge, width: .78),
      labelStyle: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        fontFamily: 'MiSans',
        color: ink,
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: quiet,
      textColor: ink,
      subtitleTextStyle: TextStyle(
        fontFamily: 'MiSans',
        fontSize: 14,
        color: quiet,
        height: 1.43,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: tile,
      modalBackgroundColor: tile,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppRadius.xl),
      ),
    ),
    iconTheme: IconThemeData(color: ink),
    checkboxTheme: const CheckboxThemeData(shape: CircleBorder()),
    switchTheme: SwitchThemeData(
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled) ? null : Colors.white,
      ),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return null;
        if (!states.contains(WidgetState.selected)) {
          return isDark ? const Color(0xff525b65) : const Color(0xffbdc6ce);
        }
        return isDark ? Color.lerp(active, Colors.black, .38) : active;
      }),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: active,
      inactiveTrackColor: edge,
      thumbColor: isDark ? const Color(0xfff0f6f8) : tile,
      trackHeight: 5,
      thumbShape: const RoundSliderThumbShape(
        enabledThumbRadius: 12,
        elevation: 3,
        pressedElevation: 5,
      ),
      overlayColor: active.withValues(alpha: .09),
    ),
    splashColor: active.withValues(alpha: .048),
    highlightColor: active.withValues(alpha: .055),
    cardTheme: CardThemeData(
      color: colorScheme.surface,
      elevation: .8,
      shadowColor: Colors.black.withValues(alpha: isDark ? .34 : .13),
      shape: RoundedRectangleBorder(
        side: BorderSide(color: edge.withValues(alpha: .80), width: .65),
        borderRadius: BorderRadius.all(AppRadius.lg),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: tile,
      border: const OutlineInputBorder(
        borderRadius: BorderRadius.all(AppRadius.md),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(AppRadius.md),
        borderSide: BorderSide(color: colorScheme.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(AppRadius.md),
        borderSide: BorderSide(color: colorScheme.primary, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(AppRadius.md),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: tile,
        side: BorderSide(color: edge, width: 1),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(AppRadius.md),
        ),
      ),
    ),
  );
  final type = base.textTheme;
  return base.copyWith(
    textTheme: type.copyWith(
      titleMedium: type.titleMedium?.copyWith(
        color: ink,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      titleLarge: type.titleLarge?.copyWith(
        color: ink,
        fontWeight: FontWeight.w600,
      ),
      bodySmall: type.bodySmall?.copyWith(color: quiet, letterSpacing: .08),
      bodyMedium: type.bodyMedium?.copyWith(color: ink, letterSpacing: .02),
      labelMedium: type.labelMedium?.copyWith(color: quiet, letterSpacing: .18),
    ),
  );
}

/// Builds the light theme for the app.
///
/// [seedColor] is the brand seed colour. Pass a [dynamicColor] from
/// [DynamicColorBuilder] to use the platform palette instead.
ThemeData buildLightTheme({
  required Color seedColor,
  ColorScheme? dynamicColor,
}) {
  final scheme = _buildLightScheme(seedColor, dynamicColor: dynamicColor);
  return _buildThemeData(dynamicColor ?? _fieldPalette(scheme, seedColor));
}

/// Builds the dark theme for the app.
///
/// [seedColor] is the brand seed colour. Pass a [dynamicColor] from
/// [DynamicColorBuilder] to use the platform palette instead.
ThemeData buildDarkTheme({
  required Color seedColor,
  ColorScheme? dynamicColor,
}) {
  final scheme = _buildDarkScheme(seedColor, dynamicColor: dynamicColor);
  return _buildThemeData(dynamicColor ?? _fieldPalette(scheme, seedColor));
}

/// Bridges the resolved Material [Theme] into the Cupertino theme.
///
/// Used as the app-level `MaterialApp.builder`. Without this, Cupertino
/// surfaces resolve their colors against the platform brightness only — a
/// user-picked dark theme on a light device would keep light Cupertino
/// chrome (large-title nav bars) over dark content.
Widget bridgeCupertinoTheme(BuildContext context, Widget? child) {
  return CupertinoTheme(
    data: CupertinoThemeData(
      brightness: Theme.of(context).brightness,
      primaryColor: Theme.of(context).colorScheme.primary,
      textTheme: CupertinoTheme.of(context).textTheme,
    ),
    child: child!,
  );
}
