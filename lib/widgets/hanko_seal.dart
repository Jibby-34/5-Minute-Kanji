import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';

/// A small vermilion stamp, like the seal pressed on a finished page.
/// Marks days studied. Slightly off-square, as a real impression would be.
class HankoSeal extends StatelessWidget {
  const HankoSeal({super.key, this.glyph = '日', this.size = 26});

  final String glyph;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Transform.rotate(
        angle: -0.05,
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.shu,
            borderRadius: BorderRadius.circular(size * 0.14),
          ),
          child: Text(
            glyph,
            style: AppTypography.kanji(
              color: AppColors.paper,
              size: size * 0.7,
            ).copyWith(fontWeight: FontWeight.w700, height: 1),
          ),
        ),
      ),
    );
  }
}
