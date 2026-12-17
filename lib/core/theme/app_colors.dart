import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  static const Color paper = Color(0xFFF4EFE6);
  static const Color charcoal = Color(0xFF1C1917);
  static const Color indigo = Color(0xFF2F3A63);

  /// Secondary ink. A darker step of the old warm gray, about 4.8:1 on [paper],
  /// so helper text stays quieter than [charcoal] and still readable.
  static const Color muted = Color(0xFF6E685C);
  static const Color hairline = Color(0xFFD9D2C5);
  static const Color paperDeep = Color(0xFFE8E1D4);

  /// Faint indigo tint for selected rows and the halo behind a hero kanji.
  static const Color indigoWash = Color(0xFFE4E4EE);
  static const Color learningWash = Color(0xFFD8DCE8);
  static const Color masteredWash = Color(0xFFD6E0D4);
  static const Color trickyWash = Color(0xFFE8DCB0);

  /// Quiet result tones. Sage for a review that landed, warm brown for one to revisit.
  static const Color sage = Color(0xFF4F624C);
  static const Color warmBrown = Color(0xFF6E5340);
  static const Color warmBrownWash = Color(0xFFE2CDB6);

  /// Vermilion of a hanko seal. Used only for the stamp, never for UI chrome.
  static const Color shu = Color(0xFFB8432F);

  /// A step lighter than [paper]; the surface of a slip laid on the page.
  static const Color slip = Color(0xFFFBF9F5);

  /// Plan bar tones: soft indigo for new kanji, ochre for returning.
  static const Color newKanji = Color(0xFF8E96C4);
  static const Color returningKanji = Color(0xFFCCAD5C);

  static const Color darkScaffold = Color(0xFF1A1916);
  static const Color darkSurface = Color(0xFF22211D);
  static const Color darkText = Color(0xFFEDE8DF);
  static const Color darkMuted = Color(0xFF9C968A);
  static const Color darkHairline = Color(0xFF3A3832);
  static const Color darkIndigo = Color(0xFF6B78A8);
  static const Color darkIndigoWash = Color(0xFF2B3047);
  static const Color darkLearningWash = Color(0xFF2A3148);
  static const Color darkMasteredWash = Color(0xFF2A332C);
  static const Color darkTrickyWash = Color(0xFF3A3420);
  static const Color darkSage = Color(0xFFC3D2BE);
  static const Color darkWarmBrown = Color(0xFFD7C2A8);
  static const Color darkWarmBrownWash = Color(0xFF3C332C);
}
