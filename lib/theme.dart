import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class CircleRollColors {
  static const Color background = Color(0xFFFAF7F2);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFF3EFE7);
  static const Color primaryText = Color(0xFF2B2623);
  static const Color secondaryText = Color(0xFF7A7067);
  static const Color accent = Color(0xFFB85D3B);
  static const Color border = Color(0xFFE6DFD3);
}

ThemeData buildCircleRollTheme() {
  final buttonRadius = BorderRadius.circular(12);
  final cardRadius = BorderRadius.circular(14);
  final baseTextTheme = GoogleFonts.loraTextTheme();

  return ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: CircleRollColors.background,
    colorScheme: const ColorScheme.light(
      surface: CircleRollColors.surface,
      primary: CircleRollColors.accent,
      onPrimary: Colors.white,
      onSurface: CircleRollColors.primaryText,
      secondary: CircleRollColors.accent,
      outline: CircleRollColors.border,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: CircleRollColors.background,
      foregroundColor: CircleRollColors.primaryText,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: GoogleFonts.libreBaskerville(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: CircleRollColors.primaryText,
        letterSpacing: 0.2,
      ),
    ),
    cardTheme: CardThemeData(
      color: CircleRollColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: cardRadius,
        side: const BorderSide(color: CircleRollColors.border, width: 1),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: CircleRollColors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: cardRadius,
        side: const BorderSide(color: CircleRollColors.border, width: 1),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: CircleRollColors.primaryText,
      contentTextStyle: GoogleFonts.lora(
        color: CircleRollColors.background,
        fontSize: 14,
      ),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: buttonRadius),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: CircleRollColors.accent,
        foregroundColor: Colors.white,
        elevation: 0,
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: buttonRadius),
        textStyle: GoogleFonts.lora(
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: CircleRollColors.surface,
        foregroundColor: CircleRollColors.primaryText,
        side: const BorderSide(color: CircleRollColors.border, width: 1),
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: buttonRadius),
        textStyle: GoogleFonts.lora(
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: CircleRollColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      labelStyle: GoogleFonts.lora(color: CircleRollColors.secondaryText),
      hintStyle: GoogleFonts.lora(color: CircleRollColors.secondaryText),
      border: OutlineInputBorder(
        borderRadius: buttonRadius,
        borderSide: const BorderSide(color: CircleRollColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: buttonRadius,
        borderSide: const BorderSide(color: CircleRollColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: buttonRadius,
        borderSide: const BorderSide(color: CircleRollColors.accent, width: 1.4),
      ),
    ),
    textTheme: baseTextTheme.copyWith(
      headlineMedium: GoogleFonts.libreBaskerville(
        fontSize: 28,
        fontWeight: FontWeight.w600,
        color: CircleRollColors.primaryText,
      ),
      titleLarge: GoogleFonts.libreBaskerville(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: CircleRollColors.primaryText,
      ),
      titleMedium: GoogleFonts.lora(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: CircleRollColors.primaryText,
      ),
      bodyLarge: GoogleFonts.lora(
        fontSize: 16,
        color: CircleRollColors.primaryText,
      ),
      bodyMedium: GoogleFonts.lora(
        fontSize: 14,
        color: CircleRollColors.secondaryText,
      ),
    ),
  );
}
