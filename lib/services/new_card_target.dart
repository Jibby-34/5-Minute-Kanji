import 'dart:math' as math;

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

/// The slowest new kanji may ever arrive, whatever the review load.
///
/// Reviews that already fill the goal, an overdue pile or a very slow pace
/// can each push the wanted count under one a day, and rounding that to zero
/// every day would stop new kanji for months. The wanted rate is carried over
/// the days since the last new kanji instead, and never falls below this.
class NewCardGuarantee {
  const NewCardGuarantee({this.goalShare = 0.1, this.longestWaitDays = 5});

  static const standard = NewCardGuarantee();

  /// Share of the daily goal that always goes to new kanji on average.
  final double goalShare;

  /// Days after which one is due even if [goalShare] would take longer.
  final int longestWaitDays;

  /// New kanji owed today.
  ///
  /// [secondsEach] is the time one takes today. [wanted] is the daily rate
  /// the load alone would allow. [daysSinceNew] counts calendar days since
  /// one was last introduced; null means that is not known, and owes nothing.
  int owed({
    required double goalSeconds,
    required double secondsEach,
    required int? daysSinceNew,
    double wanted = 0,
  }) {
    if (daysSinceNew == null || daysSinceNew <= 0) return 0;
    if (goalSeconds <= 0 || secondsEach <= 0) return 0;
    final rate = math.max(
      math.max(goalSeconds * goalShare / secondsEach, 1 / longestWaitDays),
      wanted,
    );
    if (rate >= 1) return rate.floor();
    // The margin keeps 5 × 0.2 from falling short of one.
    return rate * daysSinceNew + 1e-9 >= 1 ? 1 : 0;
  }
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
