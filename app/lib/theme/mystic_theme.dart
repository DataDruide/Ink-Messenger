import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class MatrixPalette {
  static const abyss = Color(0xFF070503);
  static const obsidian = Color(0xFF120B06);
  static const slateNight = Color(0xFF1C1109);
  static const arcaneIndigo = Color(0xFF2B1406);
  static const emberGold = Color(0xFFFF7A00);
  static const astralCyan = Color(0xFFFF9A2E);
  static const parchment = Color(0xFFFFF3E6);
  static const mist = Color(0xFFFF9A2E);
  static const crimsonRune = Color(0xFFFF3B5C);
}

const Color _kTalkOrange = Color(0xFFFF7A00);
const Color _kTalkOrangeInk = Color(0xFF160A00);

class MysticPalette {
  static const abyss = MatrixPalette.abyss;
  static const obsidian = MatrixPalette.obsidian;
  static const slateNight = MatrixPalette.slateNight;
  static const arcaneIndigo = MatrixPalette.arcaneIndigo;
  static const emberGold = MatrixPalette.emberGold;
  static const astralCyan = MatrixPalette.astralCyan;
  static const parchment = MatrixPalette.parchment;
  static const mist = MatrixPalette.emberGold;
  static const crimsonRune = MatrixPalette.crimsonRune;
}

ThemeData buildMatrixDarkTheme() {
  const colorScheme = ColorScheme.dark(
    primary: MatrixPalette.emberGold,
    onPrimary: _kTalkOrangeInk,
    secondary: MatrixPalette.astralCyan,
    onSecondary: _kTalkOrangeInk,
    tertiary: MatrixPalette.arcaneIndigo,
    onTertiary: MatrixPalette.parchment,
    surface: MatrixPalette.obsidian,
    onSurface: MatrixPalette.parchment,
    error: MatrixPalette.crimsonRune,
    onError: MatrixPalette.parchment,
  );
  final isApplePlatform = defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;
  final titleSize = isApplePlatform ? 17.0 : 20.0;
  final bodySize = isApplePlatform ? 17.0 : 16.0;
  final textTheme = TextTheme(
    displayLarge: TextStyle(
      fontSize: 34,
      fontWeight: FontWeight.w700,
      color: MatrixPalette.parchment,
      letterSpacing: isApplePlatform ? 0.37 : 0,
    ),
    headlineSmall: TextStyle(
      fontSize: isApplePlatform ? 22 : 24,
      fontWeight: FontWeight.w700,
      color: MatrixPalette.parchment,
    ),
    titleLarge: TextStyle(
      fontSize: titleSize,
      fontWeight: FontWeight.w700,
      color: MatrixPalette.parchment,
    ),
    titleMedium: TextStyle(
      fontSize: isApplePlatform ? 17 : 16,
      fontWeight: FontWeight.w600,
      color: MatrixPalette.parchment,
    ),
    bodyLarge: TextStyle(
      fontSize: bodySize,
      height: 1.35,
      color: MatrixPalette.parchment,
    ),
    bodyMedium: TextStyle(
      fontSize: isApplePlatform ? 15 : 14,
      height: 1.35,
      color: MatrixPalette.parchment,
    ),
    bodySmall: TextStyle(
      fontSize: isApplePlatform ? 13 : 12,
      height: 1.25,
      color: MatrixPalette.emberGold,
    ),
    labelLarge: TextStyle(
      fontSize: isApplePlatform ? 17 : 14,
      fontWeight: FontWeight.w600,
      color: MatrixPalette.parchment,
    ),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: colorScheme,
    textTheme: textTheme,
    primaryTextTheme: textTheme,
    scaffoldBackgroundColor: MatrixPalette.abyss,
    appBarTheme: AppBarTheme(
      backgroundColor: MatrixPalette.abyss,
      foregroundColor: MatrixPalette.emberGold,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: MatrixPalette.emberGold,
        fontSize: titleSize,
        fontWeight: FontWeight.w700,
        letterSpacing: isApplePlatform ? -0.2 : 0,
      ),
    ),
    cardTheme: CardThemeData(
      color: MatrixPalette.obsidian,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: MatrixPalette.emberGold.withValues(alpha: 0.32)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: MatrixPalette.slateNight,
      labelStyle: const TextStyle(
        color: MatrixPalette.emberGold,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: MatrixPalette.emberGold.withValues(alpha: 0.35)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: MatrixPalette.emberGold.withValues(alpha: 0.28)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: MatrixPalette.emberGold, width: 1.6),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: _kTalkOrange,
        foregroundColor: _kTalkOrangeInk,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: _kTalkOrange,
        foregroundColor: _kTalkOrangeInk,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: _kTalkOrange,
        side: const BorderSide(color: _kTalkOrange),
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: _kTalkOrange,
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: isApplePlatform ? 78 : 72,
      backgroundColor: MatrixPalette.abyss,
      indicatorColor: MatrixPalette.emberGold.withValues(alpha: 0.16),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: isApplePlatform ? 11 : 12,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: MatrixPalette.emberGold,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: isApplePlatform ? 23 : 24,
          color: MatrixPalette.emberGold,
        ),
      ),
    ),
  );
}

ThemeData buildMysticDarkTheme() => buildMatrixDarkTheme();