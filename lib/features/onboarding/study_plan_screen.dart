import 'package:flutter/material.dart';

import '../../core/models/onboarding.dart' hide OnboardingProgress;
import '../../core/theme/app_theme.dart';
import '../../widgets/primary_button.dart';
import 'widgets/onboarding_card.dart';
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
          SizedBox(height: (height * 0.07).clamp(24.0, 48.0)),
          _PlanCard(
            rowPadding: (height * 0.028).clamp(12.0, 18.0),
            lines: [
              (Icons.schedule, '$minutes minutes a day', 'Reviews included'),
              (
                Icons.add,
                'About $newPerDay new kanji a day',
                'Adjusts as reviews grow',
              ),
              if (knownCount > 0)
                (
                  Icons.check,
                  '$knownCount kanji you know',
                  'Back when they need review',
                ),
            ],
          ),
          if (freeKanji != null) ...[
            SizedBox(height: (height * 0.045).clamp(16.0, 32.0)),
            Text(
              'Your first $freeKanji new kanji are free, and so are all your '
              'reviews. No account needed.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.mutedText,
                fontSize: 15,
                height: 1.45,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The plan's lines, one per row, with a hairline between them.
class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.lines, required this.rowPadding});

  final List<(IconData, String, String)> lines;

  /// Space above and below each row.
  final double rowPadding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Narrow phones give the space around the icon to the text.
    final narrow = MediaQuery.sizeOf(context).width < 390;

    return OnboardingCard(
      padding: EdgeInsets.symmetric(horizontal: narrow ? 16 : 20, vertical: 6),
      child: Column(
        children: [
          for (final (index, (icon, title, detail)) in lines.indexed) ...[
            if (index > 0)
              Divider(height: 1, thickness: 1, color: theme.hairline),
            MergeSemantics(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: rowPadding),
                child: Row(
                  children: [
                    Container(
                      width: narrow ? 38 : 44,
                      height: narrow ? 38 : 44,
                      decoration: BoxDecoration(
                        color: theme.accentWash.withValues(alpha: 0.55),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        icon,
                        size: narrow ? 20 : 22,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    SizedBox(width: narrow ? 12 : 16),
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
                          const SizedBox(height: 5),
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
            ),
          ],
        ],
      ),
    );
  }
}
