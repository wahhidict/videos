import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

abstract final class WaselTheme {
  static const terracotta = Color(0xFFF25C2A);
  static const pine = Color(0xFF0E4D3B);
  static const cream = Color(0xFFFAF8F5);
  static const line = Color(0xFFEEE5DC);
  static const ink = Color(0xFF1F1C18);

  static ThemeData get light => ThemeData(
    useMaterial3: true,
    fontFamily: GoogleFonts.ibmPlexSansArabic().fontFamily,
    colorScheme: ColorScheme.fromSeed(
      seedColor: terracotta,
      primary: terracotta,
      secondary: pine,
      surface: cream,
    ),
    scaffoldBackgroundColor: cream,
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: line),
      ),
    ),
    dividerTheme: const DividerThemeData(color: line, thickness: 1),
    listTileTheme: const ListTileThemeData(
      iconColor: pine,
      contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 3),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFFFFF9F3),
      foregroundColor: ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: terracotta,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 48),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFE9E1D8)),
      ),
    ),
  );
}
