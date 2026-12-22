import 'dart:math' as math;

import 'package:fsrs/fsrs.dart' as fsrs;

import '../core/models/card_schedule.dart';
import '../core/models/progress.dart';
import '../core/models/review.dart';
import '../core/models/start_of_day.dart';
import 'card_time_estimator.dart';
import 'due_card_selector.dart';
import 'fsrs_memory.dart';

/// How this learner tends to answer, read from their own reviews.
class AnswerProfile {
  const AnswerProfile({
    this.passRate = expectedPassRate,
    this.hardShare = expectedHardShare,
    this.sampleCount = 0,
  });

  /// FSRS schedules each review for the day recall falls to this.
  static const double expectedPassRate = FsrsMemory.desiredRetention;

  /// Share of passed reviews rated Hard before any have been recorded.
  static const double expectedHardShare = 0.1;

  /// Newest reviews read from history.
  static const int maxSamples = 200;

  /// Chance of passing a review on the day it falls due.
  final double passRate;

  /// Share of passed reviews that are rated Hard rather than Good.
  final double hardShare;

  /// Reviews the two rates were measured on.
  final int sampleCount;

  /// Turns an FSRS recall probability into this learner's pass chance. A
  /// learner who matches FSRS exactly gets the same number back.
  double passChance(double retrievability) {
    final exponent = math.log(passRate) / math.log(expectedPassRate);
    return math.pow(retrievability.clamp(0.01, 0.999), exponent).toDouble();
  }

  /// Measures the newest [maxSamples] real reviews in [history].
  ///
  /// Practice is left out, and so is an answer less than a day after the
  /// card's previous one: retries in the same sitting say little about
  /// memory. [priorWeight] imaginary reviews at the expected rates are mixed
  /// in, so a few early misses do not swing the forecast.
  static AnswerProfile fromHistory(
    List<ReviewHistoryEntry> history, {
    double priorWeight = 40,
  }) {
    final last = <String, DateTime>{};
    final spaced = <ReviewResult>[];
    for (final entry in history) {
      if (entry.isPractice) continue;
      final previous = last[entry.cardId];
      last[entry.cardId] = entry.timestamp;
      if (previous == null) continue;
      if (entry.timestamp.difference(previous) < const Duration(hours: 12)) {
        continue;
      }
      spaced.add(entry.rating);
    }
    final recent = spaced.length > maxSamples
        ? spaced.sublist(spaced.length - maxSamples)
        : spaced;
    final passed = recent.where((rating) => rating != ReviewResult.again);
    final hard = passed.where((rating) => rating == ReviewResult.hard);
    final weight = math.max(priorWeight, 1);
    return AnswerProfile(
      passRate:
          ((passed.length + weight * expectedPassRate) /
                  (recent.length + weight))
              .clamp(0.6, 0.98),
      hardShare:
          (hard.length + weight * expectedHardShare) / (passed.length + weight),
      sampleCount: recent.length,
    );
  }
}

/// Expected work per study day. Index 0 is today.
class ReviewLoad {
  ReviewLoad(int days)
    : seconds = List<double>.filled(days, 0),
      reviews = List<double>.filled(days, 0);

  final List<double> seconds;

  /// Expected showings, which include a retry after a miss.
  final List<double> reviews;

  int get days => seconds.length;

  void _add(int day, double count, double secondsEach) {
    reviews[day] += count;
    seconds[day] += count * secondsEach;
  }
}

/// Predicts future reviews by running the app's own FSRS scheduler forward.
///
/// This is the projection the FSRS simulator in Anki makes: every review is
/// passed with its predicted recall, and the new stability decides when the
/// card returns. That simulator rolls dice for each card. Here the
/// probability itself is moved forward over a grid of stability and
/// difficulty, so the result is the expected value, the same inputs always
/// give the same answer, and the cost barely grows with the deck.
///
/// Reviews are assumed to happen on the day they fall due.
class ReviewLoadForecaster {
  ReviewLoadForecaster({
    required this.days,
    required this.estimator,
    this.profile = const AnswerProfile(),
  }) : assert(days > 0);

  final int days;
  final CardTimeEstimator estimator;
  final AnswerProfile profile;

  /// Work from [schedules] if nothing new were ever added.
  ///
  /// Reviews due before today are returned apart as `overdue`, because they
  /// are a backlog rather than part of today's normal load. New and resting
  /// cards are skipped; a kanji returning from its rest counts as introduced
  /// today.
  ({ReviewLoad load, ReviewLoad overdue}) deck({
    required Iterable<CardSchedule> schedules,
    required DateTime now,
    required StartOfDay startOfDay,
    DueCardSelector selector = const DueCardSelector(),
  }) {
    final load = ReviewLoad(days);
    final overdue = ReviewLoad(1);
    final flow = _Flow(days);
    final today = startOfDay.studyDate(now);
    final todayStart = startOfDay.startOfStudyDate(today);

    for (final schedule in schedules) {
      if (selector.isPaused(schedule)) continue;
      if (selector.isNew(schedule)) {
        if (schedule.returningFromTricky) _introduce(flow, load);
        continue;
      }
      final memory = FsrsMemory.memoryOf(schedule);
      final late = schedule.dueAt.isBefore(todayStart);
      final day = late
          ? 0
          : math.max(
              0,
              calendarDaysBetween(today, startOfDay.studyDate(schedule.dueAt)),
            );
      if (day >= days) continue;

      if (!late && memory != null && _onSchedule(schedule, memory)) {
        flow.place(
          day,
          learning: schedule.state == CardLearningState.learning,
          stability: memory.stability,
          difficulty: memory.difficulty,
          amount: 1,
        );
        continue;
      }

      final pace = estimator
          .estimate(schedule, isNew: false)
          .inSeconds
          .toDouble();
      if (late) {
        overdue._add(0, 1, pace);
      } else {
        load._add(day, 1, pace);
      }

      if (memory == null) {
        // Introduced, but never answered.
        _firstAnswer(flow, load, day);
        continue;
      }
      final reviewAt = late || schedule.dueAt.isBefore(now)
          ? now
          : schedule.dueAt;
      final elapsed = memory.lastReview == null
          ? Duration.zero
          : reviewAt.difference(memory.lastReview!);
      _answer(
        flow,
        load,
        day: day,
        mass: 1,
        pass: profile.passChance(
          FsrsMemory.retrievability(
            stability: memory.stability,
            elapsed: elapsed,
          ),
        ),
        outcomes: _outcomesOf(FsrsMemory.toCard(schedule), reviewAt.toUtc()),
      );
    }
    _run(flow, load);
    return (load: load, overdue: overdue);
  }

  /// True when a card comes due at the gap the grid already assumes, so its
  /// review needs no calculation of its own. Most of a large deck does.
  bool _onSchedule(CardSchedule schedule, FsrsMemoryState memory) {
    final anchor = memory.lastReview;
    if (anchor == null) return false;
    final gap =
        schedule.dueAt.difference(anchor).inMinutes / Duration.minutesPerDay;
    if (schedule.state == CardLearningState.learning) {
      return schedule.learningStep == 1 && (gap - 1).abs() < 0.5;
    }
    final expected = math.max(1.0, memory.stability);
    return (gap - expected).abs() <= 1 + expected * 0.1;
  }

  /// Work one new kanji creates, counted from the day it is introduced.
  ReviewLoad newCard() {
    final load = ReviewLoad(days);
    final flow = _Flow(days);
    _introduce(flow, load);
    _run(flow, load);
    return load;
  }

  /// A sitting reserves two showings for a new kanji: Learn, then the
  /// retrieval before the sitting ends.
  void _introduce(_Flow flow, ReviewLoad load) {
    load._add(0, 2, estimator.estimate(null, isNew: true).inSeconds.toDouble());
    _firstAnswer(flow, load, 0);
  }

  void _firstAnswer(_Flow flow, ReviewLoad load, int day) {
    _answer(
      flow,
      load,
      day: day,
      mass: 1,
      pass: profile.passRate,
      outcomes: _firstOutcomes,
    );
  }

  /// Moves every expected review forward, one day at a time.
  void _run(_Flow flow, ReviewLoad load) {
    for (var day = 0; day < days; day++) {
      for (var node = 0; node < _Grid.nodeCount; node++) {
        final mass = flow.mass[day * _Grid.nodeCount + node];
        if (mass < 1e-7) continue;
        final state = _Grid.nodes[node];
        load._add(day, mass, _pace(state));
        _answer(
          flow,
          load,
          day: day,
          mass: mass,
          pass: profile.passChance(state.retrievability),
          outcomes: state.outcomes,
        );
      }
    }
  }

  void _answer(
    _Flow flow,
    ReviewLoad load, {
    required int day,
    required double mass,
    required double pass,
    required _Outcomes outcomes,
  }) {
    flow.add(day, outcomes.good, mass * pass * (1 - profile.hardShare));
    flow.add(day, outcomes.hard, mass * pass * profile.hardShare);
    final missed = mass * (1 - pass);
    // A miss is shown again before the sitting ends.
    load._add(day, missed, _learningPace);
    flow.add(day, outcomes.again, missed);
  }

  late final double _learningPace = _paceOf(
    CardLearningState.learning,
    const Duration(days: 1),
  );
  late final double _youngPace = _paceOf(
    CardLearningState.review,
    const Duration(days: 1),
  );
  late final double _maturePace = _paceOf(
    CardLearningState.review,
    estimator.matureInterval,
  );

  double _pace(_Node node) {
    if (node.learning) return _learningPace;
    return node.interval >= estimator.matureInterval.inDays
        ? _maturePace
        : _youngPace;
  }

  double _paceOf(CardLearningState state, Duration interval) {
    final schedule = CardSchedule.fresh(
      '',
      DateTime(2000),
    ).copyWith(state: state, interval: interval);
    return estimator.estimate(schedule, isNew: false).inSeconds.toDouble();
  }
}

/// Whole calendar days from [from] to [to], unaffected by clock changes.
int calendarDaysBetween(DateTime from, DateTime to) {
  return DateTime.utc(
    to.year,
    to.month,
    to.day,
  ).difference(DateTime.utc(from.year, from.month, from.day)).inDays;
}

/// Where a card goes after an answer: its memory, and days until it is due.
class _Landing {
  const _Landing(this.card, this.days);

  final fsrs.Card card;
  final int days;
}

class _Outcomes {
  const _Outcomes({
    required this.good,
    required this.hard,
    required this.again,
  });

  final _Landing good;
  final _Landing hard;

  /// After the miss and a passed retry in the same sitting.
  final _Landing again;
}

/// The app's scheduler decides every outcome, so the forecast cannot drift
/// from how cards are really scheduled.
_Outcomes _outcomesOf(fsrs.Card card, DateTime at) {
  _Landing answer(fsrs.Rating rating) {
    var next = FsrsMemory.scheduler
        .reviewCard(card, rating, reviewDateTime: at)
        .card;
    // Still on the same-sitting step: answered again before it ends.
    if (next.state != fsrs.State.review && next.step == 0) {
      next = FsrsMemory.scheduler
          .reviewCard(next, fsrs.Rating.good, reviewDateTime: at)
          .card;
    }
    return _Landing(next, math.max(1, next.due.difference(at).inDays));
  }

  return _Outcomes(
    good: answer(fsrs.Rating.good),
    hard: answer(fsrs.Rating.hard),
    again: answer(fsrs.Rating.again),
  );
}

final _epoch = DateTime.utc(2000);

final _Outcomes _firstOutcomes = _outcomesOf(
  fsrs.Card(cardId: 0, state: fsrs.State.learning, step: 0, due: _epoch),
  _epoch,
);

/// One memory state on the grid, on the day its review is due.
class _Node {
  _Node({
    required this.learning,
    required double stability,
    required double difficulty,
  }) : interval = learning ? 1 : math.max(1, stability.round()),
       _stability = stability,
       _difficulty = difficulty;

  final bool learning;
  final int interval;
  final double _stability;
  final double _difficulty;

  late final double retrievability = FsrsMemory.retrievability(
    stability: _stability,
    elapsed: Duration(days: interval),
  );

  late final _Outcomes outcomes = _outcomesOf(
    fsrs.Card(
      cardId: 0,
      state: learning ? fsrs.State.learning : fsrs.State.review,
      step: learning ? 1 : null,
      stability: _stability,
      difficulty: _difficulty,
      due: _epoch,
      lastReview: _epoch.subtract(Duration(days: interval)),
    ),
    _epoch,
  );
}

/// Stability on a log scale by difficulty, for next-day steps and reviews.
class _Grid {
  static const int stabilities = 40;
  static const int difficulties = 7;
  static const double _minStability = 0.1;
  static const double _maxStability = 730;
  static final double _logMin = math.log(_minStability);
  static final double _logStep =
      (math.log(_maxStability) - _logMin) / (stabilities - 1);

  static const int nodeCount = stabilities * difficulties * 2;

  static final List<_Node> nodes = [
    for (final learning in const [true, false])
      for (var s = 0; s < stabilities; s++)
        for (var d = 0; d < difficulties; d++)
          _Node(
            learning: learning,
            stability: math.exp(_logMin + s * _logStep),
            difficulty: 1 + 9 * d / (difficulties - 1),
          ),
  ];

  static int index(bool learning, int s, int d) =>
      ((learning ? 0 : stabilities) + s) * difficulties + d;
}

/// Expected number of cards due in each memory state on each day.
class _Flow {
  _Flow(this.days) : mass = List<double>.filled(days * _Grid.nodeCount, 0);

  final int days;
  final List<double> mass;

  /// Sends [amount] of a card answered on [day] to where it lands next.
  void add(int day, _Landing landing, double amount) {
    final due = day + landing.days;
    if (due >= days || amount <= 0) return;
    place(
      due,
      learning: landing.card.state != fsrs.State.review,
      stability: landing.card.stability!,
      difficulty: landing.card.difficulty!,
      amount: amount,
    );
  }

  /// Puts [amount] of a card due on [day], shared between the grid points
  /// around its memory state.
  void place(
    int day, {
    required bool learning,
    required double stability,
    required double difficulty,
    required double amount,
  }) {
    final s = ((math.log(stability) - _Grid._logMin) / _Grid._logStep).clamp(
      0.0,
      _Grid.stabilities - 1.0,
    );
    final d = ((difficulty - 1) / 9 * (_Grid.difficulties - 1)).clamp(
      0.0,
      _Grid.difficulties - 1.0,
    );
    final s0 = math.min(s.floor(), _Grid.stabilities - 2);
    final d0 = math.min(d.floor(), _Grid.difficulties - 2);
    final sf = s - s0;
    final df = d - d0;
    final base = day * _Grid.nodeCount;
    mass[base + _Grid.index(learning, s0, d0)] += amount * (1 - sf) * (1 - df);
    mass[base + _Grid.index(learning, s0, d0 + 1)] += amount * (1 - sf) * df;
    mass[base + _Grid.index(learning, s0 + 1, d0)] += amount * sf * (1 - df);
    mass[base + _Grid.index(learning, s0 + 1, d0 + 1)] += amount * sf * df;
  }
}
