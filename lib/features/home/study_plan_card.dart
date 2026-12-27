import 'package:flutter/material.dart';

import '../../core/models/study_allocation.dart';
import '../../core/models/study_day_type.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/time_format.dart';

const _ink = Color(0xFF1C1A17);
const _muted = Color(0xFF5C574E);
const _line = Color(0xFFD9D2C3);

/// A step lighter than the page, matching the welcome plan card.
const _planFill = AppColors.slip;

/// New-kanji share of the plan bar. The same indigo as the welcome example.
const _newKanji = AppColors.newKanji;

/// Returning-kanji share. A soft ochre as muted as the indigo beside it.
const _returningKanji = AppColors.returningKanji;

/// Today's sitting: total time, the split between reviews and new kanji,
/// and the count and estimate for each.
///
/// Home and the Reinforcement Day debugger both build this widget. A preview
/// passes its own [allocation] and [dayType]; it does not replace the plan
/// Home is showing.
class StudyPlanCard extends StatelessWidget {
  const StudyPlanCard({
    super.key,
    required this.allocation,
    required this.dayType,
    this.trial,
    this.onTrialTap,
  });

  final StudyAllocation allocation;
  final StudyDayType dayType;
  final String? trial;

  /// Opens the paywall from the free-kanji row.
  final VoidCallback? onTrialTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plan = allocation;
    final total = plan.totalKnown
        ? formatPlanDuration(
            roundPlanSeconds(plan.reviewSeconds) +
                roundPlanSeconds(plan.newSeconds) +
                roundPlanSeconds(plan.returningSeconds),
          )
        : _unavailableTime;

    return _PlanShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: _DayTypeHeader(dayType: dayType),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(Icons.schedule, size: 24, color: AppColors.indigo),
              const SizedBox(width: 12),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(total, style: _totalStyle(theme)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _PlanBar(allocation: plan),
          const SizedBox(height: 24),
          _PlanCategory(
            color: AppColors.indigo,
            label: 'Reviews',
            count: _cardsLabel(plan.reviewCards),
            time: _categoryTime(
              plan.reviewSeconds,
              known: plan.reviewTimeKnown,
            ),
          ),
          const SizedBox(height: 12),
          _PlanCategory(
            color: _newKanji,
            label: 'New kanji',
            count: _cardsLabel(plan.newCards),
            time: _categoryTime(plan.newSeconds, known: plan.newTimeKnown),
          ),
          if (plan.returningCards > 0) ...[
            const SizedBox(height: 12),
            _PlanCategory(
              color: _returningKanji,
              label: 'Returning',
              count: _cardsLabel(plan.returningCards),
              time: _categoryTime(
                plan.returningSeconds,
                known: plan.returningTimeKnown,
              ),
            ),
          ],
          if (trial != null) ...[
            const SizedBox(height: 20),
            const Divider(height: 1, thickness: 1, color: _line),
            const SizedBox(height: 6),
            _TrialProgress(label: trial!, onTap: onTrialTap),
          ],
        ],
      ),
    );
  }
}

class _PlanShell extends StatelessWidget {
  const _PlanShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(22, 28, 22, 28),
      decoration: BoxDecoration(
        color: _planFill,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: _line.withValues(alpha: 0.6)),
        boxShadow: [
          BoxShadow(
            color: AppColors.indigo.withValues(alpha: 0.07),
            offset: const Offset(0, 6),
            blurRadius: 20,
          ),
        ],
      ),
      child: child,
    );
  }
}

/// A quiet "Today" on a Normal Day. Only a Reinforcement Day is named, since
/// it is the exception that explains the missing new kanji.
class _DayTypeHeader extends StatelessWidget {
  const _DayTypeHeader({required this.dayType});

  final StudyDayType dayType;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return switch (dayType) {
      StudyDayType.normal => Text('Today', style: _dayTypeStyle(theme, _muted)),
      StudyDayType.reinforcement => DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.indigo.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: Text(
            dayType.label,
            style: _dayTypeStyle(theme, AppColors.indigo),
          ),
        ),
      ),
    };
  }
}

TextStyle _dayTypeStyle(ThemeData theme, Color color) {
  return (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
    color: color,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 1.2,
  );
}

TextStyle _totalStyle(ThemeData theme) {
  return (theme.textTheme.titleLarge ?? const TextStyle()).copyWith(
    color: AppColors.indigo,
    fontSize: 24,
    fontWeight: FontWeight.w700,
    height: 1,
  );
}

TextStyle _trialStyle(ThemeData theme) {
  return (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
    color: _muted,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    height: 1.3,
  );
}

const _unavailableTime = '\u2014';

String _cardsLabel(int count) {
  final cards = count < 0 ? 0 : count;
  return cards == 1 ? '1 card' : '$cards cards';
}

String _categoryTime(int seconds, {required bool known}) {
  if (!known) return _unavailableTime;
  return formatPlanDuration(seconds < 0 ? 0 : seconds);
}

class _PlanCategory extends StatelessWidget {
  const _PlanCategory({
    required this.color,
    required this.label,
    required this.count,
    required this.time,
  });

  final Color color;
  final String label;
  final String count;
  final String time;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = theme.textTheme.bodyLarge?.copyWith(
      color: _ink,
      fontSize: 16,
      fontWeight: FontWeight.w600,
      height: 1.2,
    );
    final countStyle = theme.textTheme.bodyLarge?.copyWith(
      color: _ink,
      fontSize: 16,
      fontWeight: FontWeight.w700,
      height: 1.2,
    );
    final timeStyle = theme.textTheme.bodyMedium?.copyWith(
      color: _muted,
      fontSize: 13,
      fontWeight: FontWeight.w400,
      height: 1.2,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: _PlanDot(color: color),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Text(label, style: name),
          ),
        ),
        const SizedBox(width: 8),
        // Shrinks only when very large text would push it off the row.
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.45,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(count, style: countStyle),
                const SizedBox(height: 3),
                Text(time, style: timeStyle),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The stored trial line is `0 / 40 free kanji learned`. The plan shows the
/// words and the fraction on one row. An unexpected string stays intact.
class _TrialProgress extends StatelessWidget {
  const _TrialProgress({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  static final _count = RegExp(r'^(\d+ / \d+) free kanji learned$');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final match = _count.firstMatch(label);
    final style = _trialStyle(theme);
    if (match == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(label, style: style),
      );
    }

    return Semantics(
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              Icon(Icons.emoji_events_outlined, size: 22, color: _ink),
              const SizedBox(width: 12),
              Expanded(child: Text('Free kanji', style: style)),
              const SizedBox(width: 8),
              Text(match.group(1)!, maxLines: 1, softWrap: false, style: style),
              if (onTap != null) ...[
                const SizedBox(width: 2),
                const Icon(Icons.chevron_right, size: 20, color: _muted),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PlanDot extends StatelessWidget {
  const _PlanDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      excludeSemantics: true,
      child: SizedBox(
        width: 10,
        height: 10,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    );
  }
}

/// Time split for the sitting. Segments follow estimated seconds, and a
/// category with no time is left out so the bar does not invent a share.
class _PlanBar extends StatelessWidget {
  const _PlanBar({required this.allocation});

  final StudyAllocation allocation;

  static const gap = 3.0;
  static const minimum = 8.0;
  static const height = 8.0;

  @override
  Widget build(BuildContext context) {
    final plan = allocation;
    final described = !plan.totalKnown || plan.totalSeconds <= 0
        ? 'Estimated time split unavailable'
        : 'Estimated time split. '
              'Reviews ${formatPlanDurationSpoken(plan.reviewSeconds)}. '
              'New kanji ${formatPlanDurationSpoken(plan.newSeconds)}.'
              '${plan.returningCards > 0 ? ' Returning ${formatPlanDurationSpoken(plan.returningSeconds)}.' : ''}';

    return Semantics(
      label: described,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: plan.totalKnown && plan.totalSeconds > 0
            ? LayoutBuilder(
                builder: (context, constraints) {
                  final widths = plan.segmentWidths(
                    width: constraints.maxWidth,
                    gap: gap,
                    minimum: minimum,
                  );
                  final segments = [
                    if (widths.reviews > 0)
                      _BarSegment(
                        width: widths.reviews,
                        color: AppColors.indigo,
                      ),
                    if (widths.fresh > 0)
                      _BarSegment(width: widths.fresh, color: _newKanji),
                    if (widths.returning > 0)
                      _BarSegment(
                        width: widths.returning,
                        color: _returningKanji,
                      ),
                  ];
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (index, segment) in segments.indexed) ...[
                        if (index > 0) const SizedBox(width: gap),
                        segment,
                      ],
                    ],
                  );
                },
              )
            : const DecoratedBox(
                decoration: BoxDecoration(
                  color: _line,
                  borderRadius: BorderRadius.all(Radius.circular(6)),
                ),
              ),
      ),
    );
  }
}

class _BarSegment extends StatelessWidget {
  const _BarSegment({required this.width, required this.color});

  final double width;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }
}
