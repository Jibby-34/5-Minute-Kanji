import 'dart:math' as math;

import 'package:fsrs/fsrs.dart' as fsrs;

import '../core/models/card_schedule.dart';
import '../core/models/review.dart';

/// Memory state of one card, read from FSRS fields or seeded from the
/// interval-and-ease fields older versions of the app stored.
class FsrsMemoryState {
  const FsrsMemoryState({
    required this.stability,
    required this.difficulty,
    required this.lastReview,
    required this.seeded,
  });

  /// Days until recall probability falls to 90%.
  final double stability;

  /// 1 (easy) to 10 (hard).
  final double difficulty;

  /// Start of the elapsed-time clock. The real last review when the app has
  /// one; otherwise the moment the current interval began.
  final DateTime? lastReview;

  /// True when [stability] and [difficulty] were derived from legacy fields
  /// rather than stored by FSRS.
  final bool seeded;
}

/// FSRS configuration and the bridge between [CardSchedule] and the
/// `fsrs` package (open-spaced-repetition/dart-fsrs, FSRS-6).
///
/// FSRS owns memory state, retrievability and intervals. The session planner
/// still decides which eligible cards fit into today's sitting.
class FsrsMemory {
  const FsrsMemory._();

  /// FSRS-6 default weights shipped with the package.
  static const List<double> parameters = fsrs.defaultParameters;

  static const double desiredRetention = 0.9;
  static const int maximumIntervalDays = 36500;

  /// Same-sitting retry, then the next-day follow-up.
  ///
  /// The 1-minute step keeps the existing Again re-queue inside a sitting.
  /// The 1-day step keeps the app's "see it again next sitting" guarantee
  /// for a just-learned kanji; FSRS treats that review as a long-term one
  /// because a day has passed.
  static const List<Duration> learningSteps = [sameSittingStep, nextDayStep];

  /// Step 0: retried later in the same sitting after Again.
  static const Duration sameSittingStep = Duration(minutes: 1);

  /// Step 1: shown again the next study day after a first Good.
  static const Duration nextDayStep = Duration(days: 1);

  /// A lapse gets the same two protected steps as a new kanji.
  static const List<Duration> relearningSteps = [sameSittingStep, nextDayStep];

  /// Fuzzing is off so identical inputs always produce identical schedules.
  static final fsrs.Scheduler scheduler = fsrs.Scheduler(
    parameters: parameters,
    desiredRetention: desiredRetention,
    learningSteps: learningSteps,
    relearningSteps: relearningSteps,
    maximumInterval: maximumIntervalDays,
    enableFuzzing: false,
  );

  static double get _decay => -parameters[20];
  static double get _factor => math.pow(0.9, 1 / _decay).toDouble() - 1;

  /// FSRS initial difficulty for a first answer of [rating].
  static double initialDifficulty(fsrs.Rating rating) {
    final value = parameters[4] - math.exp(parameters[5] * (rating.value - 1));
    return (value + 1).clamp(fsrs.minDifficulty, fsrs.maxDifficulty);
  }

  /// FSRS initial stability for a first answer of [rating].
  static double initialStability(fsrs.Rating rating) {
    return math.max(parameters[rating.value - 1], fsrs.stabilityMin);
  }

  /// The app's three answers. Easy is not offered in the review flow.
  static fsrs.Rating ratingFor(ReviewResult result) {
    return switch (result) {
      ReviewResult.again => fsrs.Rating.again,
      ReviewResult.hard => fsrs.Rating.hard,
      ReviewResult.good => fsrs.Rating.good,
    };
  }

  /// Retrievability after [elapsed], using fractional days.
  ///
  /// The package's own helper rounds elapsed time down to whole days, which
  /// is too coarse for ranking cards inside one study day. This is the same
  /// FSRS-6 forgetting curve with the same weights.
  static double retrievability({
    required double stability,
    required Duration elapsed,
  }) {
    if (stability <= 0) return 0;
    final days = elapsed.isNegative
        ? 0.0
        : elapsed.inMicroseconds / Duration.microsecondsPerDay;
    return math.pow(1 + _factor * days / stability, _decay).toDouble();
  }

  /// Retrievability of [schedule] at [now], or null when the card has never
  /// been answered and holds no interval to seed from.
  static double? retrievabilityOf(CardSchedule schedule, DateTime now) {
    final memory = memoryOf(schedule);
    if (memory == null) return null;
    final anchor = memory.lastReview;
    final elapsed = anchor == null ? Duration.zero : now.difference(anchor);
    return retrievability(stability: memory.stability, elapsed: elapsed);
  }

  /// Stored FSRS memory state, or one seeded from legacy fields.
  ///
  /// Returns null only for new cards and for learning cards that have not
  /// been answered yet; FSRS initialises those from their first rating.
  static FsrsMemoryState? memoryOf(CardSchedule schedule) {
    if (schedule.state == CardLearningState.newCard) return null;
    final anchor = _anchor(schedule);
    final stability = schedule.stability;
    final difficulty = schedule.difficulty;
    if (stability != null && difficulty != null) {
      return FsrsMemoryState(
        stability: stability,
        difficulty: difficulty,
        lastReview: anchor,
        seeded: false,
      );
    }

    if (schedule.state == CardLearningState.learning) {
      // Answered in an older version and sent back to learning: it was
      // missed or rated Hard, so start from FSRS's post-miss stability.
      if (schedule.lastReviewedAt == null) return null;
      return FsrsMemoryState(
        stability: stability ?? initialStability(fsrs.Rating.again),
        difficulty: difficulty ?? seedDifficulty(schedule.ease),
        lastReview: anchor,
        seeded: true,
      );
    }

    return FsrsMemoryState(
      stability: stability ?? seedStability(schedule),
      difficulty: difficulty ?? seedDifficulty(schedule.ease),
      lastReview: anchor,
      seeded: true,
    );
  }

  /// A legacy review interval read as FSRS stability.
  ///
  /// At 90% desired retention FSRS schedules a card one stability ahead, so
  /// the interval the old scheduler (or Mark as Known, or an import) chose is
  /// the stability that would have produced the same due date.
  static double seedStability(CardSchedule schedule) {
    var days = schedule.interval.inSeconds / Duration.secondsPerDay;
    if (days <= 0) {
      final reviewed = schedule.lastReviewedAt;
      if (reviewed != null) {
        days =
            schedule.dueAt.difference(reviewed).inSeconds /
            Duration.secondsPerDay;
      }
    }
    if (days <= 0) return initialStability(fsrs.Rating.good);
    return days.clamp(fsrs.stabilityMin, maximumIntervalDays.toDouble());
  }

  /// Legacy ease (2.5 default, lowered by misses, floor 1.3) mapped onto FSRS
  /// difficulty: an untouched card starts where a first Good would, and the
  /// ease floor lands near the hard end of the scale.
  static double seedDifficulty(double ease) {
    final start = initialDifficulty(fsrs.Rating.good);
    const hardest = 9.0;
    final clamped = ease.clamp(1.3, 2.5);
    final drop = (2.5 - clamped) / (2.5 - 1.3);
    return (start + drop * (hardest - start)).clamp(
      fsrs.minDifficulty,
      fsrs.maxDifficulty,
    );
  }

  /// The package card for [schedule]. Times are converted to UTC.
  static fsrs.Card toCard(CardSchedule schedule) {
    final memory = memoryOf(schedule);
    final anchor = memory?.lastReview;
    final fsrs.State state;
    int? step;
    switch (schedule.state) {
      case CardLearningState.review:
        state = fsrs.State.review;
        step = null;
      case CardLearningState.learning:
        state = schedule.relearning
            ? fsrs.State.relearning
            : fsrs.State.learning;
        step = schedule.learningStep ?? 0;
      case CardLearningState.newCard:
        state = fsrs.State.learning;
        step = 0;
    }
    return fsrs.Card(
      cardId: 0,
      state: state,
      step: step,
      stability: memory?.stability,
      difficulty: memory?.difficulty,
      due: schedule.dueAt.toUtc(),
      lastReview: anchor?.toUtc(),
    );
  }

  /// Runs one FSRS review. [now] is the real answer time; elapsed time is
  /// measured from the stored last-review timestamp, not from the due date.
  static fsrs.Card review(
    CardSchedule schedule,
    ReviewResult result,
    DateTime now,
  ) {
    return scheduler
        .reviewCard(
          toCard(schedule),
          ratingFor(result),
          reviewDateTime: now.toUtc(),
        )
        .card;
  }

  static DateTime? _anchor(CardSchedule schedule) {
    final reviewed = schedule.lastReviewedAt;
    if (reviewed != null) return reviewed;
    if (schedule.state != CardLearningState.review) return null;
    // Mark as Known, placement and imports start a review interval without a
    // review. The interval began one interval before the due date.
    if (schedule.interval > Duration.zero) {
      return schedule.dueAt.subtract(schedule.interval);
    }
    final days = schedule.stability ?? seedStability(schedule);
    return schedule.dueAt.subtract(
      Duration(seconds: (days * Duration.secondsPerDay).round()),
    );
  }
}
