import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Dungeon-/Horror-Palette: kalt, blutig, unheimlich.
class MatrixPalette {
  // Tiefschwarze Hintergründe mit Violett-/Blutstich
  static const abyss = Color(0xFF050203); // fast schwarz, rotstichig
  static const obsidian = Color(0xFF0B0608); // dunkles Blut
  static const slateNight = Color(0xFF150A0F); // dunkler Purpur
  static const arcaneIndigo = Color(0xFF1E0A16); // violett-schwarz

  // Akzentfarben: blutrot + kaltes Stahlblau
  static const emberGold = Color(0xFFB3122A); // blutrot (Hauptakzent)
  static const astralCyan = Color(0xFF7FD6FF); // kaltes Stahlblau
  static const parchment = Color(0xFFE8D9D3); // fahles Beige
  static const mist = Color(0xFF8A7A7F); // grau-violett
  static const crimsonRune = Color(0xFFFF1744); // grelles Blutrot (Gefahr)

  // Zusätzliche Horror-Töne
  static const toxicGreen = Color(0xFF3FFF9A); // giftgrün (Erfolg)
  static const boneWhite = Color(0xFFF3EDE8); // Knochenweiß
  static const ghostViolet = Color(0xFF8A4FFF); // Geisterviolett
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
}

const Color _kBlood = Color(0xFFB3122A);
const Color _kSteel = Color(0xFF7FD6FF);

ThemeData buildMatrixDarkTheme() {
  const colorScheme = ColorScheme.dark(
    primary: MatrixPalette.emberGold, // blutrot
    onPrimary: MatrixPalette.boneWhite,
    secondary: MatrixPalette.astralCyan, // stahlblau
    onSecondary: Color(0xFF001018),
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
    displayLarge: TextStyle(
      fontSize: 38,
      fontWeight: FontWeight.w900,
      color: MatrixPalette.boneWhite,
      letterSpacing: 2.5,
      shadows: [
        Shadow(
          color: MatrixPalette.emberGold.withValues(alpha: 0.55),
          blurRadius: 14,
        ),
      ],
    ),
    headlineSmall: TextStyle(
      fontSize: isApplePlatform ? 22 : 24,
      fontWeight: FontWeight.w800,
      color: MatrixPalette.boneWhite,
      letterSpacing: 0.8,
      shadows: [
        Shadow(
          color: MatrixPalette.emberGold.withValues(alpha: 0.35),
          blurRadius: 8,
        ),
      ],
    ),
    titleLarge: TextStyle(
      fontSize: titleSize,
      fontWeight: FontWeight.w800,
      color: MatrixPalette.boneWhite,
      letterSpacing: 0.6,
    ),
    titleMedium: TextStyle(
      fontSize: isApplePlatform ? 17 : 16,
      fontWeight: FontWeight.w700,
      color: MatrixPalette.parchment,
      letterSpacing: 0.3,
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
      fontWeight: FontWeight.w800,
      color: MatrixPalette.boneWhite,
      letterSpacing: 0.8,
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
          color: MatrixPalette.emberGold.withValues(alpha: 0.35),
          width: 1,
        ),
      ),
      titleTextStyle: TextStyle(
        color: MatrixPalette.boneWhite,
        fontSize: titleSize,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.6,
        shadows: [
          Shadow(
            color: MatrixPalette.emberGold.withValues(alpha: 0.4),
            blurRadius: 8,
          ),
        ],
      ),
    ),

    cardTheme: CardThemeData(
      color: MatrixPalette.obsidian,
      elevation: 0,
      shadowColor: Colors.black,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: MatrixPalette.emberGold.withValues(alpha: 0.28),
        ),
      ),
    ),

    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: MatrixPalette.slateNight,
      labelStyle: const TextStyle(
        color: MatrixPalette.astralCyan,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.4,
      ),
      hintStyle: TextStyle(
        color: MatrixPalette.mist.withValues(alpha: 0.6),
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(
          color: MatrixPalette.emberGold.withValues(alpha: 0.35),
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(
          color: MatrixPalette.emberGold.withValues(alpha: 0.28),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(
          color: MatrixPalette.emberGold,
          width: 1.8,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(
          color: MatrixPalette.crimsonRune.withValues(alpha: 0.8),
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(
          color: MatrixPalette.crimsonRune,
          width: 1.8,
        ),
      ),
    ),

    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: _kBlood,
        foregroundColor: MatrixPalette.boneWhite,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w800,
          letterSpacing: 0.8,
        ),
        elevation: 0,
        shadowColor: _kBlood,
      ),
    ),

    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: _kBlood,
        foregroundColor: MatrixPalette.boneWhite,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w800,
          letterSpacing: 0.8,
        ),
      ),
    ),

    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: _kBlood,
        side: const BorderSide(color: _kBlood, width: 1.2),
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
    ),

    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: _kSteel,
        textStyle: const TextStyle(
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    ),

    navigationBarTheme: NavigationBarThemeData(
      height: isApplePlatform ? 78 : 72,
      backgroundColor: MatrixPalette.abyss,
      indicatorColor: MatrixPalette.emberGold.withValues(alpha: 0.22),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: isApplePlatform ? 11 : 12,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w800
              : FontWeight.w500,
          letterSpacing: 0.4,
          color: states.contains(WidgetState.selected)
              ? MatrixPalette.boneWhite
              : MatrixPalette.mist,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: isApplePlatform ? 23 : 24,
          color: states.contains(WidgetState.selected)
              ? MatrixPalette.emberGold
              : MatrixPalette.mist,
        ),
      ),
    ),

    // Fortschritt/Spinner blutig
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: MatrixPalette.emberGold,
    ),

    // Snackbars düster
    snackBarTheme: SnackBarThemeData(
      backgroundColor: MatrixPalette.obsidian,
      contentTextStyle: const TextStyle(
        color: MatrixPalette.boneWhite,
        fontWeight: FontWeight.w600,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: MatrixPalette.emberGold.withValues(alpha: 0.4),
        ),
      ),
    ),

    // Dialoge dunkel
    dialogTheme: DialogThemeData(
      backgroundColor: MatrixPalette.obsidian,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: MatrixPalette.emberGold.withValues(alpha: 0.4),
        ),
      ),
    ),

    // Switch blutig
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? MatrixPalette.emberGold
            : MatrixPalette.mist,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? MatrixPalette.emberGold.withValues(alpha: 0.4)
            : MatrixPalette.slateNight,
      ),
    ),

    // Divider
    dividerTheme: DividerThemeData(
      color: MatrixPalette.emberGold.withValues(alpha: 0.18),
      thickness: 1,
    ),

    // IconTheme
    iconTheme: const IconThemeData(
      color: MatrixPalette.boneWhite,
    ),
  );
}

ThemeData buildMysticDarkTheme() => buildMatrixDarkTheme();
