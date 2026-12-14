import '../core/models/card_schedule.dart';
import '../core/models/kanji_card.dart';
import '../core/models/start_of_day.dart';
import 'card_time_estimator.dart';
import 'due_card_selector.dart';

/// Backlog limits for [NewCardTargetPolicy].
///
/// Both are the estimated time needed for overdue reviews as a share of the
/// daily study goal. With a 10-minute goal, 0.25 is 2.5 minutes of overdue
/// reviews and 1.5 is 15 minutes.
class NewCardTargetConfig {
  const NewCardTargetConfig({
    this.healthyBacklogRatio = 0.25,
    this.severeBacklogRatio = 1.5,
  }) : assert(severeBacklogRatio > healthyBacklogRatio);

  /// At or below this, the full base target is used.
  final double healthyBacklogRatio;

  /// At or above this, no new kanji are introduced.
  final double severeBacklogRatio;
}

/// Lowers today's new-kanji target while overdue reviews are piling up.
///
/// Only the number of new kanji changes. Intervals, due dates and the cards
/// that are protected in a sitting are untouched.
///
/// Overdue means a review that was already due before today's study day
/// began. Reviews that fall due today do not count, however many there are,
/// so one busy day does not shrink the target.
///
/// Between the two ratios in [config] the target falls in a straight line
/// from the base to zero, rounded to the nearest whole kanji.
class NewCardTargetPolicy {
  const NewCardTargetPolicy({this.config = const NewCardTargetConfig()});

  final NewCardTargetConfig config;

  /// Estimated time to get through every overdue review once.
  Duration overdueReviewTime({
    required List<KanjiCard> cards,
    required Map<String, CardSchedule> schedules,
    required DateTime now,
    required StartOfDay startOfDay,
    required CardTimeEstimator estimator,
    DueCardSelector selector = const DueCardSelector(),
  }) {
    final todayStart = startOfDay.startOfStudyDate(startOfDay.studyDate(now));
    var total = Duration.zero;
    for (final card in cards) {
      final schedule = schedules[card.id];
      if (selector.isPaused(schedule) || selector.isNew(schedule)) continue;
      if (!schedule!.dueAt.isBefore(todayStart)) continue;
      total += estimator.estimate(schedule, isNew: false);
    }
    return total;
  }

  /// [base] reduced for [overdue] work against [dailyGoal].
  int target({
    required int base,
    required Duration overdue,
    required Duration dailyGoal,
  }) {
    if (base <= 0) return 0;
    if (overdue <= Duration.zero || dailyGoal <= Duration.zero) return base;
    final ratio = overdue.inSeconds / dailyGoal.inSeconds;
    final share =
        (config.severeBacklogRatio - ratio) /
        (config.severeBacklogRatio - config.healthyBacklogRatio);
    return (base * share.clamp(0.0, 1.0)).round();
  }
}
