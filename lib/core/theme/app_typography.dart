import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppTypography {
  AppTypography._();

  /// Source Sans for reading, Shippori Mincho for headings and numerals.
  /// The Mincho has the calm, brush-cut look of a printed notebook cover.
  static TextTheme uiTextTheme(TextTheme base, Color color) {
    final sans = GoogleFonts.sourceSans3TextTheme(base);
    TextStyle? mincho(TextStyle? s) => s == null
        ? null
        : GoogleFonts.shipporiMincho(
            textStyle: s,
            fontWeight: FontWeight.w600,
            letterSpacing: 0,
          );
    return sans
        .copyWith(
          displayLarge: mincho(sans.displayLarge),
          displayMedium: mincho(sans.displayMedium),
          displaySmall: mincho(sans.displaySmall),
          headlineLarge: mincho(sans.headlineLarge),
          headlineMedium: mincho(sans.headlineMedium),
          headlineSmall: mincho(sans.headlineSmall),
        )
        .apply(bodyColor: color, displayColor: color);
  }

  static TextStyle display({
    required Color color,
    double size = 28,
    FontWeight weight = FontWeight.w600,
  }) {
    return GoogleFonts.shipporiMincho(
      fontSize: size,
      fontWeight: weight,
      height: 1.2,
      color: color,
    );
  }

  static TextStyle kanji({required Color color, double size = 112}) {
    return GoogleFonts.notoSerifJp(
      fontSize: size,
      fontWeight: FontWeight.w500,
      height: 1.05,
      color: color,
    );
  }

  static TextStyle keyword({required Color color}) {
    return GoogleFonts.sourceSans3(
      fontSize: 22,
      fontWeight: FontWeight.w600,
      letterSpacing: 1.6,
      color: color,
    );
  }
}
