import 'package:flutter/material.dart';

import '../../core/models/onboarding.dart' hide OnboardingProgress;
import '../../core/theme/app_theme.dart';
import '../../widgets/primary_button.dart';
import 'widgets/onboarding_scaffold.dart';

/// What the answers add up to, right before the first lesson.
class StudyPlanScreen extends StatelessWidget {
  const StudyPlanScreen({
    super.key,
    required this.minutes,
    required this.newPerDay,
    required this.onBegin,
    this.reason,
    this.knownCount = 0,
    this.freeKanji,
  });

  final int minutes;
  final int newPerDay;
  final LearningReason? reason;

  /// Kanji already behind them, from an import or the placement test.
  final int knownCount;

  /// How many kanji they can learn for free. Null when there is no limit.
  final int? freeKanji;

  final VoidCallback onBegin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = switch (reason) {
      LearningReason.travel => 'Your plan for Japan',
      LearningReason.jlpt => 'Your JLPT plan',
      LearningReason.reading => 'Your reading plan',
      LearningReason.living => 'Your plan for life in Japan',
      LearningReason.curious || null => 'Your kanji plan',
    };

    return OnboardingScaffold(
      step: 7,
      action: PrimaryButton(label: 'Begin', onPressed: onBegin),
      content: (context, height) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OnboardingHeadline(title: title),
          SizedBox(height: (height * 0.06).clamp(24.0, 40.0)),
          _PlanLine(
            icon: Icons.schedule,
            title: '$minutes minutes a day',
            detail: 'Every lesson is planned to fit.',
          ),
          _PlanLine(
            icon: Icons.add,
            title: 'About $newPerDay new kanji a day',
            detail: 'To start. It adjusts as your reviews grow.',
          ),
          if (knownCount > 0)
            _PlanLine(
              icon: Icons.check,
              title: '$knownCount kanji you already know',
              detail: 'They come back for review when they need it.',
            ),
          const SizedBox(height: 12),
          Text(
            freeKanji == null
                ? 'You can change your daily time in Settings.'
                : 'Your first $freeKanji new kanji are free, and so are all '
                      'your reviews. No account needed.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.mutedText,
              fontSize: 15,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanLine extends StatelessWidget {
  const _PlanLine({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: theme.accentWash.withValues(alpha: 0.55),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 21, color: theme.colorScheme.primary),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 19,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.mutedText,
                      fontSize: 15,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
