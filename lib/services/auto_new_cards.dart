import 'dart:math' as math;

import '../core/models/card_schedule.dart';
import '../core/models/progress.dart';
import '../core/models/start_of_day.dart';
import 'card_time_estimator.dart';
import 'new_card_target.dart';
import 'review_load_forecast.dart';

/// Values behind the automatic new-kanji count.
///
/// Change them here to retune the app. The Auto New Kanji debugger edits a
/// copy in memory and never writes these.
class AutoNewCardConfig {
  const AutoNewCardConfig({
    this.horizonDays = 60,
    this.settleDays = 7,
    this.toleratedBacklogRatio = 0.5,
    this.pauseBacklogRatio = 2.0,
    this.maxNewShare = 0.6,
    this.minNewShare = 0.35,
    this.priorReviews = 40,
  });

  static const production = AutoNewCardConfig();

  /// Study days the forecast looks ahead.
  final int horizonDays;

  /// First days left out of the projected backlog, so one busy day now does
  /// not stop new kanji.
  final int settleDays;

  /// Backlog that is fine to carry, as a share of the daily goal. The
  /// session planner already picks the most useful reviews, and the learner
  /// is offered the rest afterward.
  final double toleratedBacklogRatio;

  /// Overdue work, as a share of the daily goal, that stops new kanji.
  final double pauseBacklogRatio;

  /// Most of the daily goal that new kanji may take today.
  final double maxNewShare;

  /// Part of the daily goal kept for new kanji when today has room for them,
  /// even if the forecast would rather add none. About 2 kanji in 5 minutes.
  final double minNewShare;

  /// Imaginary average reviews mixed into the learner's measured pass rate.
  final double priorReviews;

  AutoNewCardConfig copyWith({
    int? horizonDays,
    int? settleDays,
    double? toleratedBacklogRatio,
    double? pauseBacklogRatio,
    double? maxNewShare,
    double? minNewShare,
    double? priorReviews,
  }) {
    return AutoNewCardConfig(
      horizonDays: horizonDays ?? this.horizonDays,
      settleDays: settleDays ?? this.settleDays,
      toleratedBacklogRatio:
          toleratedBacklogRatio ?? this.toleratedBacklogRatio,
      pauseBacklogRatio: pauseBacklogRatio ?? this.pauseBacklogRatio,
      maxNewShare: maxNewShare ?? this.maxNewShare,
      minNewShare: minNewShare ?? this.minNewShare,
      priorReviews: priorReviews ?? this.priorReviews,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AutoNewCardConfig &&
      horizonDays == other.horizonDays &&
      settleDays == other.settleDays &&
      toleratedBacklogRatio == other.toleratedBacklogRatio &&
      pauseBacklogRatio == other.pauseBacklogRatio &&
      maxNewShare == other.maxNewShare &&
      minNewShare == other.minNewShare &&
      priorReviews == other.priorReviews;

  @override
  int get hashCode => Object.hash(
    horizonDays,
    settleDays,
    toleratedBacklogRatio,
    pauseBacklogRatio,
    maxNewShare,
    minNewShare,
    priorReviews,
  );
}

/// Everything the automatic count is worked out from.
class AutoNewCardInputs {
  const AutoNewCardInputs({
    required this.schedules,
    required this.now,
    required this.startOfDay,
    required this.dailyGoal,
    required this.estimator,
    this.history = const [],
    this.daysSinceNewKanji,
  });

  final List<CardSchedule> schedules;
  final DateTime now;
  final StartOfDay startOfDay;
  final Duration dailyGoal;

  /// Carries the learner's own pace.
  final CardTimeEstimator estimator;
  final List<ReviewHistoryEntry> history;

  /// Calendar days since a new kanji was last introduced. Null leaves
  /// [NewCardGuarantee] out of the count.
  final int? daysSinceNewKanji;
}

/// What held the count where it is.
enum AutoNewCardLimit {
  forecast,
  newShare,
  minimum,
  backlog,
  guarantee,
  paused;

  String get label => switch (this) {
    AutoNewCardLimit.forecast => 'Forecast: more would build a backlog.',
    AutoNewCardLimit.newShare => 'New-kanji share of today\'s goal.',
    AutoNewCardLimit.minimum =>
      'Raised to the minimum: today has room for new kanji.',
    AutoNewCardLimit.backlog => 'Lowered while overdue reviews clear.',
    AutoNewCardLimit.guarantee =>
      'Reviews fill the goal: only the guaranteed new kanji.',
    AutoNewCardLimit.paused => 'Paused until overdue reviews clear.',
  };
}

/// The chosen count and every number that led to it.
class AutoNewCardPlan {
  const AutoNewCardPlan({
    required this.target,
    required this.sustainable,
    required this.shareLimit,
    required this.minimum,
    required this.backlogFactor,
    required this.limit,
    required this.goalSeconds,
    required this.toleratedSeconds,
    required this.overdueSeconds,
    required this.overdueCount,
    required this.dueTodayCount,
    required this.profile,
    required this.deck,
    required this.newCard,
    required this.settleDays,
  });

  /// New kanji for today.
  final int target;

  /// New kanji a day the forecast can carry, before the other two limits.
  final double sustainable;

  /// Most new kanji that fit in the new-kanji share of today's goal.
  final double shareLimit;

  /// Fewest new kanji for today, before overdue work lowers it. Zero when
  /// reviews already fill the goal.
  final double minimum;

  /// 1 with a tolerable backlog, falling to 0 where new kanji pause.
  final double backlogFactor;
  final AutoNewCardLimit limit;
  final double goalSeconds;
  final double toleratedSeconds;
  final double overdueSeconds;
  final int overdueCount;
  final int dueTodayCount;
  final AnswerProfile profile;

  /// Expected reviews of kanji already learned.
  final ReviewLoad deck;

  /// Expected work from one new kanji, from the day it is introduced.
  final ReviewLoad newCard;
  final int settleDays;

  int get days => deck.days;

  /// Expected seconds on each day with [perDay] new kanji every day.
  List<double> secondsWith(double perDay) =>
      _combine(deck.seconds, newCard.seconds, perDay);

  /// Expected showings on each day with [perDay] new kanji every day.
  List<double> reviewsWith(double perDay) =>
      _combine(deck.reviews, newCard.reviews, perDay);

  /// Unfinished seconds left at the end of each day with [perDay] new kanji.
  ///
  /// Spare time on a quiet day clears backlog but is never saved up.
  List<double> backlogWith(double perDay) {
    var left = overdueSeconds;
    return [
      for (final seconds in secondsWith(perDay))
        left = math.max(0, left + seconds - goalSeconds),
    ];
  }

  /// Average backlog over the forecast, after the first [settleDays].
  double averageBacklogWith(double perDay) {
    final backlog = backlogWith(perDay);
    final from = math.min(settleDays, backlog.length - 1);
    var total = 0.0;
    for (var day = from; day < backlog.length; day++) {
      total += backlog[day];
    }
    return total / (backlog.length - from);
  }

  static List<double> _combine(
    List<double> deck,
    List<double> newCard,
    double perDay,
  ) {
    // Day d holds the kanji added today at age d, tomorrow's at age d - 1...
    var perKanji = 0.0;
    return [
      for (var day = 0; day < deck.length; day++)
        deck[day] + perDay * (perKanji += newCard[day]),
    ];
  }
}

/// Chooses how many new kanji today's plan should introduce.
///
/// 1. [ReviewLoadForecaster] predicts the reviews already on the way, and
///    those that each new kanji would add.
/// 2. The count is the most new kanji a day that keeps the average projected
///    backlog within [AutoNewCardConfig.toleratedBacklogRatio].
/// 3. New kanji may take only part of today's goal.
/// 4. When today's reviews leave room, at least
///    [AutoNewCardConfig.minNewShare] of the goal goes to new kanji. Reviews
///    that are weeks away, such as after a large placement, may lower the
///    count but must not leave today with nothing to study.
/// 5. Overdue work past the tolerated backlog lowers the count in a straight
///    line, to zero at [AutoNewCardConfig.pauseBacklogRatio].
/// 6. [NewCardGuarantee] still brings one every few days, so neither a long
///    backlog nor a count that rounds to zero can stop new kanji for good.
///
/// It runs again every study day, so missed days, a slower pace or more
/// misses than expected are corrected as they show up.
class AutoNewCardPolicy {
  const AutoNewCardPolicy({
    this.config = AutoNewCardConfig.production,
    this.guarantee = NewCardGuarantee.standard,
  });

  final AutoNewCardConfig config;
  final NewCardGuarantee guarantee;

  AutoNewCardPlan plan(AutoNewCardInputs inputs) {
    final profile = AnswerProfile.fromHistory(
      inputs.history,
      priorWeight: config.priorReviews,
    );
    final forecaster = ReviewLoadForecaster(
      days: config.horizonDays,
      estimator: inputs.estimator,
      profile: profile,
    );
    final deck = forecaster.deck(
      schedules: inputs.schedules,
      now: inputs.now,
      startOfDay: inputs.startOfDay,
    );
    final newCard = forecaster.newCard();
    final goal = inputs.dailyGoal.inSeconds.toDouble();
    final overdue = deck.overdue.seconds.first;
    final shareLimit = goal * config.maxNewShare / newCard.seconds.first;
    final factor = _backlogFactor(goal <= 0 ? 0 : overdue / goal);
    final minimum = _minimum(
      goal: goal,
      room: goal - overdue - deck.load.seconds.first,
      secondsEach: newCard.seconds.first,
      shareLimit: shareLimit,
    );

    AutoNewCardPlan build({
      int target = 0,
      double sustainable = 0,
      AutoNewCardLimit limit = AutoNewCardLimit.forecast,
    }) {
      return AutoNewCardPlan(
        target: target,
        sustainable: sustainable,
        shareLimit: shareLimit,
        minimum: minimum,
        backlogFactor: factor,
        limit: limit,
        goalSeconds: goal,
        toleratedSeconds: goal * config.toleratedBacklogRatio,
        overdueSeconds: overdue,
        overdueCount: deck.overdue.reviews.first.round(),
        dueTodayCount: _dueToday(inputs),
        profile: profile,
        deck: deck.load,
        newCard: newCard,
        settleDays: config.settleDays,
      );
    }

    final sustainable = _sustainable(build());
    final allowed = math.min(sustainable, shareLimit);
    final count = math.max(allowed, minimum) * factor;
    final owed = guarantee.owed(
      goalSeconds: goal,
      secondsEach: newCard.seconds.first,
      daysSinceNew: inputs.daysSinceNewKanji,
      wanted: count,
    );
    return build(
      target: math
          .max(count.round(), owed)
          .clamp(0, AppSettings.maxNewKanjiPerDay),
      sustainable: sustainable,
      limit: owed > count.round()
          ? AutoNewCardLimit.guarantee
          : factor <= 0
          ? AutoNewCardLimit.paused
          : factor < 1
          ? AutoNewCardLimit.backlog
          : minimum > allowed
          ? AutoNewCardLimit.minimum
          : shareLimit < sustainable
          ? AutoNewCardLimit.newShare
          : AutoNewCardLimit.forecast,
    );
  }

  /// New kanji that [room], the seconds today's reviews leave free, should
  /// hold whatever the forecast says. At least one whenever one fits.
  double _minimum({
    required double goal,
    required double room,
    required double secondsEach,
    required double shareLimit,
  }) {
    final fits = room / secondsEach;
    if (fits < 1) return 0;
    final share = math.max(1.0, goal * config.minNewShare / secondsEach);
    return math.min(math.min(share, fits), shareLimit);
  }

  /// Largest daily count whose average backlog stays tolerable. The backlog
  /// only grows with the count, so halving the range finds it.
  double _sustainable(AutoNewCardPlan draft) {
    bool fits(double perDay) =>
        draft.averageBacklogWith(perDay) <= draft.toleratedSeconds;
    if (!fits(0)) return 0;
    var low = 0.0;
    var high = AppSettings.maxNewKanjiPerDay.toDouble();
    if (fits(high)) return high;
    for (var step = 0; step < 14; step++) {
      final middle = (low + high) / 2;
      if (fits(middle)) {
        low = middle;
      } else {
        high = middle;
      }
    }
    return low;
  }

  double _backlogFactor(double ratio) {
    if (ratio <= config.toleratedBacklogRatio) return 1;
    if (ratio >= config.pauseBacklogRatio) return 0;
    return (config.pauseBacklogRatio - ratio) /
        (config.pauseBacklogRatio - config.toleratedBacklogRatio);
  }

  int _dueToday(AutoNewCardInputs inputs) {
    final start = inputs.startOfDay.startOfStudyDate(
      inputs.startOfDay.studyDate(inputs.now),
    );
    final end = inputs.startOfDay.startOfNextStudyDay(inputs.now);
    return inputs.schedules
        .where(
          (schedule) =>
              !schedule.isTricky &&
              schedule.state != CardLearningState.newCard &&
              !schedule.dueAt.isBefore(start) &&
              schedule.dueAt.isBefore(end),
        )
        .length;
  }

  /// The count a learner with nothing learned yet would start on.
  int startingTarget(int minutes) {
    return plan(
      AutoNewCardInputs(
        schedules: const [],
        now: DateTime(2000, 1, 1, 12),
        startOfDay: StartOfDay.defaults,
        dailyGoal: Duration(minutes: minutes),
        estimator: const CardTimeEstimator(),
      ),
    ).target;
  }
}
