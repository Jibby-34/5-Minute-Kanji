import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppTypography {
  AppTypography._();

  /// Nunito throughout: soft rounded terminals, even strokes and simple
  /// single-storey letter shapes. Weights are nudged up a step so text reads
  /// a little fuller than the default.
  static TextTheme uiTextTheme(TextTheme base, Color color) {
    TextStyle? soft(TextStyle? s, {FontWeight? weight}) => s == null
        ? null
        : GoogleFonts.nunito(
            textStyle: s,
            fontWeight: weight ?? _bump(s.fontWeight),
            letterSpacing: 0,
          );
    const head = FontWeight.w700;
    return base
        .copyWith(
          displayLarge: soft(base.displayLarge, weight: head),
          displayMedium: soft(base.displayMedium, weight: head),
          displaySmall: soft(base.displaySmall, weight: head),
          headlineLarge: soft(base.headlineLarge, weight: head),
          headlineMedium: soft(base.headlineMedium, weight: head),
          headlineSmall: soft(base.headlineSmall, weight: head),
          titleLarge: soft(base.titleLarge),
          titleMedium: soft(base.titleMedium),
          titleSmall: soft(base.titleSmall),
          bodyLarge: soft(base.bodyLarge),
          bodyMedium: soft(base.bodyMedium),
          bodySmall: soft(base.bodySmall),
          labelLarge: soft(base.labelLarge),
          labelMedium: soft(base.labelMedium),
          labelSmall: soft(base.labelSmall),
        )
        .apply(bodyColor: color, displayColor: color);
  }

  static FontWeight _bump(FontWeight? w) {
    final v = ((w ?? FontWeight.w400).value ~/ 100 + 1).clamp(1, 9);
    return FontWeight.values[v - 1];
  }

  static TextStyle display({
    required Color color,
    double size = 28,
    FontWeight weight = FontWeight.w700,
  }) {
    return GoogleFonts.nunito(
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
    return GoogleFonts.nunito(
      fontSize: 22,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.6,
      color: color,
    );
  }
}
