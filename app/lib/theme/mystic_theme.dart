import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Pitch-Palette für ShadowSpeak: kaltes Dunkelgrün, Graphit & ruhige Akzente.
class MatrixPalette {
  // Tiefschwarze Hintergründe mit minimalem Tannen-/Graphitstich
  static const abyss = Color(0xFF060D0A); // App-Grund / Vault-Hintergrund
  static const obsidian = Color(0xFF0C1713); // Cards, Bubbles, Dialoge
  static const slateNight = Color(0xFF13221C); // Input-Felder, PIN-Tasten
  static const arcaneIndigo = Color(0xFF172922); // Erhöhte Flächen / Hover

  // Akzentfarben: Smaragd-/Tannengrün + gedämpftes Salbei-Grau
  static const emberGold = Color(0xFF2E8B63); // Hauptakzent (Buttons / Active)
  static const astralCyan = Color(0xFF7EC8A6); // Sekundärakzent (Labels / Links)
  static const parchment = Color(0xFFD6E0DA); // Haupttext
  static const mist = Color(0xFF7E9188); // Sekundärtext / Inaktive Icons
  static const crimsonRune = Color(0xFFD96B52); // Warnung / Fehler (gedämpft)

  // Zusätzliche Status-Töne
  static const toxicGreen = Color(0xFF4AD696); // Verschlüsselt / Aktiv
  static const boneWhite = Color(0xFFF0F5F2); // Kontrastreicher Text
  static const ghostViolet = Color(0xFF4B7A67); // Tertiärer Sicherheits-Ton
  static const wipeAmber = Color(0xFFB58938); // Panic-Wipe / Hinweis-Kachel
}

class MysticPalette {
  static const abyss = MatrixPalette.abyss;
  static const obsidian = MatrixPalette.obsidian;
  static const slateNight = MatrixPalette.slateNight;
  static const arcaneIndigo = MatrixPalette.arcaneIndigo;
  static const emberGold = MatrixPalette.emberGold;
  static const astralCyan = MatrixPalette.astralCyan;
  static const parchment = MatrixPalette.parchment;
  static const mist = MatrixPalette.mist;
  static const crimsonRune = MatrixPalette.crimsonRune;
  static const toxicGreen = MatrixPalette.toxicGreen;
  static const boneWhite = MatrixPalette.boneWhite;
  static const ghostViolet = MatrixPalette.ghostViolet;
  static const wipeAmber = MatrixPalette.wipeAmber;
}

const Color _kPitchEmerald = Color(0xFF1E5640);
const Color _kPitchSage = Color(0xFF8EB8A4);

ThemeData buildMatrixDarkTheme() {
  const colorScheme = ColorScheme.dark(
    primary: MatrixPalette.emberGold,
    onPrimary: MatrixPalette.boneWhite,
    secondary: MatrixPalette.astralCyan,
    onSecondary: Color(0xFF05140E),
    tertiary: MatrixPalette.ghostViolet,
    onTertiary: MatrixPalette.boneWhite,
    surface: MatrixPalette.obsidian,
    onSurface: MatrixPalette.parchment,
    error: MatrixPalette.crimsonRune,
    onError: MatrixPalette.boneWhite,
  );

  final isApplePlatform = defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;
  final titleSize = isApplePlatform ? 18.0 : 21.0;
  final bodySize = isApplePlatform ? 16.5 : 15.5;

  final textTheme = TextTheme(
    displayLarge: const TextStyle(
      fontSize: 38,
      fontWeight: FontWeight.w800,
      color: MatrixPalette.boneWhite,
      letterSpacing: 1.8,
    ),
    headlineSmall: TextStyle(
      fontSize: isApplePlatform ? 22 : 24,
      fontWeight: FontWeight.w700,
      color: MatrixPalette.boneWhite,
      letterSpacing: 0.5,
    ),
    titleLarge: TextStyle(
      fontSize: titleSize,
      fontWeight: FontWeight.w700,
      color: MatrixPalette.boneWhite,
      letterSpacing: 0.4,
    ),
    titleMedium: TextStyle(
      fontSize: isApplePlatform ? 17 : 16,
      fontWeight: FontWeight.w600,
      color: MatrixPalette.parchment,
      letterSpacing: 0.2,
    ),
    bodyLarge: TextStyle(
      fontSize: bodySize,
      height: 1.4,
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
      color: MatrixPalette.mist,
      letterSpacing: 0.2,
    ),
    labelLarge: TextStyle(
      fontSize: isApplePlatform ? 16 : 14,
      fontWeight: FontWeight.w700,
      color: MatrixPalette.boneWhite,
      letterSpacing: 0.6,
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
      foregroundColor: MatrixPalette.boneWhite,
      elevation: 0,
      centerTitle: false,
      shape: Border(
        bottom: BorderSide(
          color: MatrixPalette.toxicGreen.withValues(alpha: 0.16),
          width: 1,
        ),
      ),
      titleTextStyle: TextStyle(
        color: MatrixPalette.boneWhite,
        fontSize: titleSize,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
      ),
    ),

    cardTheme: CardThemeData(
      color: MatrixPalette.obsidian,
      elevation: 0,
      shadowColor: Colors.black,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: MatrixPalette.mist.withValues(alpha: 0.22),
        ),
      ),
    ),

    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: MatrixPalette.slateNight,
      labelStyle: const TextStyle(
        color: MatrixPalette.astralCyan,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.3,
      ),
      hintStyle: TextStyle(
        color: MatrixPalette.mist.withValues(alpha: 0.65),
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(
          color: MatrixPalette.mist.withValues(alpha: 0.25),
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(
          color: MatrixPalette.mist.withValues(alpha: 0.20),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: MatrixPalette.toxicGreen,
          width: 1.5,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(
          color: MatrixPalette.crimsonRune.withValues(alpha: 0.8),
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: MatrixPalette.crimsonRune,
          width: 1.6,
        ),
      ),
    ),

    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: _kPitchEmerald,
        foregroundColor: MatrixPalette.boneWhite,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
        elevation: 0,
      ),
    ),

    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: _kPitchEmerald,
        foregroundColor: MatrixPalette.boneWhite,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
    ),

    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: MatrixPalette.astralCyan,
        side: BorderSide(
          color: MatrixPalette.mist.withValues(alpha: 0.45),
          width: 1.2,
        ),
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
        ),
      ),
    ),

    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: _kPitchSage,
        textStyle: const TextStyle(
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
        ),
      ),
    ),

    navigationBarTheme: NavigationBarThemeData(
      height: isApplePlatform ? 78 : 72,
      backgroundColor: MatrixPalette.abyss,
      indicatorColor: MatrixPalette.toxicGreen.withValues(alpha: 0.16),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: isApplePlatform ? 11 : 12,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          letterSpacing: 0.3,
          color: states.contains(WidgetState.selected)
              ? MatrixPalette.boneWhite
              : MatrixPalette.mist,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: isApplePlatform ? 23 : 24,
          color: states.contains(WidgetState.selected)
              ? MatrixPalette.toxicGreen
              : MatrixPalette.mist,
        ),
      ),
    ),

    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: MatrixPalette.toxicGreen,
    ),

    snackBarTheme: SnackBarThemeData(
      backgroundColor: MatrixPalette.obsidian,
      contentTextStyle: const TextStyle(
        color: MatrixPalette.boneWhite,
        fontWeight: FontWeight.w600,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: MatrixPalette.toxicGreen.withValues(alpha: 0.32),
        ),
      ),
    ),

    dialogTheme: DialogThemeData(
      backgroundColor: MatrixPalette.obsidian,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: MatrixPalette.mist.withValues(alpha: 0.28),
        ),
      ),
    ),

    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? MatrixPalette.toxicGreen
            : MatrixPalette.mist,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? MatrixPalette.toxicGreen.withValues(alpha: 0.35)
            : MatrixPalette.slateNight,
      ),
    ),

    dividerTheme: DividerThemeData(
      color: MatrixPalette.mist.withValues(alpha: 0.18),
      thickness: 1,
    ),

    iconTheme: const IconThemeData(
      color: MatrixPalette.parchment,
    ),
  );
}

ThemeData buildMysticDarkTheme() => buildMatrixDarkTheme();