import 'package:flutter_test/flutter_test.dart';
import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/review.dart';
import 'package:fiveminutekanji/services/fsrs_memory.dart';
import 'package:fiveminutekanji/services/initial_known_card_schedule.dart';
import 'package:fiveminutekanji/services/srs_engine.dart';

void main() {
  const engine = SrsEngine();
  final now = DateTime(2026, 9, 2, 8);

  CardSchedule fresh() => CardSchedule.fresh('rtk_001', now);

  test('introduce puts a new card into learning with a future due time', () {
    final next = engine.introduce(current: fresh(), now: now);

    expect(next.state, CardLearningState.learning);
    expect(next.interval, SrsEngine.newLearnInterval);
    expect(next.dueAt, now.add(SrsEngine.newLearnInterval));
    expect(next.reviewCount, 0);
    expect(next.correctCount, 0);
    expect(next.lastReviewedAt, isNull);
    expect(next.isDueAt(now), isFalse);
    expect(next.isDueAt(now.add(SrsEngine.newLearnInterval)), isTrue);
  });

  test('markAsKnown puts a new card into review ~30 days out', () {
    final next = engine.markAsKnown(current: fresh(), now: now);
    final expected = calculateInitialKnownCardSchedule('rtk_001');

    expect(next.state, CardLearningState.review);
    expect(next.interval, expected);
    expect(next.dueAt, now.add(expected));
    expect(next.interval.inDays, inInclusiveRange(15, 45));
    expect(next.reviewCount, 0);
    expect(next.correctCount, 0);
    expect(next.consecutiveGoodCount, 0);
    expect(next.isDueAt(now), isFalse);
    expect(
      next.isDueAt(now.add(expected).subtract(const Duration(seconds: 1))),
      isFalse,
    );
    expect(next.isDueAt(now.add(expected)), isTrue);
  });

  test('markAsKnown does not change cards that are already in SRS', () {
    final learning = engine.introduce(current: fresh(), now: now);
    final again = engine.markAsKnown(current: learning, now: now);
    expect(again.state, learning.state);
    expect(again.dueAt, learning.dueAt);
    expect(again.interval, learning.interval);
  });

  test('markAsKnown accepts a custom initial interval', () {
    const custom = Duration(days: 90);
    final next = engine.markAsKnown(
      current: fresh(),
      now: now,
      interval: custom,
    );
    expect(next.interval, custom);
    expect(next.dueAt, now.add(custom));
  });

  test('introduce does not change cards that are already in SRS', () {
    final learning = engine.introduce(current: fresh(), now: now);
    final again = engine.introduce(current: learning, now: now);
    expect(again.state, learning.state);
    expect(again.dueAt, learning.dueAt);
    expect(again.interval, learning.interval);
  });

  test('Again keeps the card in learning and due in about a minute', () {
    final next = engine.schedule(
      current: fresh(),
      result: ReviewResult.again,
      now: now,
    );

    expect(next.state, CardLearningState.learning);
    expect(next.interval, SrsEngine.againInterval);
    expect(next.dueAt, now.add(SrsEngine.againInterval));
    expect(next.incorrectCount, 1);
    expect(next.learningStep, 0);
    expect(next.isRelearning, isFalse);
    expect(next.stability, closeTo(FsrsMemory.parameters[0], 1e-9));
  });

  test('Hard on a new card repeats the first learning step', () {
    final next = engine.schedule(
      current: fresh(),
      result: ReviewResult.hard,
      now: now,
    );

    // FSRS: Hard on step 0 waits halfway between the first two steps.
    final halfway =
        (SrsEngine.againInterval + SrsEngine.graduatingInterval) ~/ 2;
    expect(next.state, CardLearningState.learning);
    expect(next.learningStep, 0);
    expect(next.interval, halfway);
    expect(next.dueAt, now.add(halfway));
    expect(next.correctCount, 1);
  });

  test('Good on a new card moves to the next-day learning step', () {
    final next = engine.schedule(
      current: fresh(),
      result: ReviewResult.good,
      now: now,
    );

    expect(next.state, CardLearningState.learning);
    expect(next.learningStep, 1);
    expect(next.interval, SrsEngine.graduatingInterval);
    expect(next.dueAt, now.add(SrsEngine.graduatingInterval));
    expect(next.correctCount, 1);
    expect(next.stability, closeTo(FsrsMemory.parameters[2], 1e-9));
  });

  test('a just-learned card is a young follow-up until its second review', () {
    final introduced = engine.introduce(current: fresh(), now: now);
    expect(introduced.isYoungLearnFollowUp, isTrue);

    final retrieved = engine.schedule(
      current: introduced,
      result: ReviewResult.good,
      now: now,
    );
    expect(retrieved.reviewCount, 1);
    expect(retrieved.isYoungLearnFollowUp, isTrue);

    final second = engine.schedule(
      current: retrieved,
      result: ReviewResult.good,
      now: now.add(const Duration(days: 1)),
    );
    expect(second.reviewCount, 2);
    expect(second.isYoungLearnFollowUp, isFalse);

    final known = engine.markAsKnown(current: fresh(), now: now);
    expect(known.isYoungLearnFollowUp, isFalse);
  });

  test('Good on a review card grows the interval from FSRS stability', () {
    final current = CardSchedule(
      cardId: 'rtk_001',
      state: CardLearningState.review,
      reviewCount: 1,
      correctCount: 1,
      incorrectCount: 0,
      dueAt: now,
      interval: const Duration(days: 1),
      ease: 2.5,
    );

    final next = engine.schedule(
      current: current,
      result: ReviewResult.good,
      now: now,
    );

    // Seeded stability 1 day, recalled on time (R = 0.9): FSRS grows it.
    expect(next.state, CardLearningState.review);
    expect(next.stability, greaterThan(1));
    expect(next.interval, greaterThan(const Duration(days: 1)));
    expect(next.interval.inSeconds % Duration.secondsPerDay, 0);
    expect(next.dueAt, now.add(next.interval));
  });

  test('FSRS leaves the legacy ease alone and keeps difficulty in range', () {
    final current = fresh().copyWith(ease: 1.35);
    var next = current;
    for (var i = 0; i < 6; i++) {
      next = engine.schedule(
        current: next,
        result: ReviewResult.again,
        now: now,
      );
    }
    expect(next.ease, 1.35);
    expect(next.difficulty, inInclusiveRange(1.0, 10.0));
  });

  test('Again on a review card lapses it into learning', () {
    final current = CardSchedule(
      cardId: 'rtk_001',
      state: CardLearningState.review,
      reviewCount: 4,
      correctCount: 4,
      incorrectCount: 0,
      dueAt: now,
      interval: const Duration(days: 6),
      ease: 2.5,
    );

    final next = engine.schedule(
      current: current,
      result: ReviewResult.again,
      now: now,
    );

    expect(next.state, CardLearningState.learning);
    expect(next.isRelearning, isTrue);
    expect(next.learningStep, 0);
    expect(next.lapses, 1);
    expect(next.interval, SrsEngine.againInterval);
    expect(next.dueAt, now.add(SrsEngine.againInterval));
    expect(next.incorrectCount, 1);
    expect(next.reviewCount, 5);
    expect(next.lastReviewedAt, now);
  });

  test('same inputs always produce the same schedule', () {
    final current = fresh();
    final first = engine.schedule(
      current: current,
      result: ReviewResult.good,
      now: now,
    );
    final second = engine.schedule(
      current: current,
      result: ReviewResult.good,
      now: now,
    );

    expect(first.state, second.state);
    expect(first.dueAt, second.dueAt);
    expect(first.interval, second.interval);
    expect(first.reviewCount, second.reviewCount);
    expect(first.correctCount, second.correctCount);
    expect(first.ease, second.ease);
    expect(first.stability, second.stability);
    expect(first.difficulty, second.difficulty);
    expect(first.learningStep, second.learningStep);
    expect(first.lastReviewedAt, second.lastReviewedAt);
    expect(first.consecutiveGoodCount, second.consecutiveGoodCount);
  });

  test('Good increments consecutiveGoodCount', () {
    final next = engine.schedule(
      current: fresh(),
      result: ReviewResult.good,
      now: now,
    );
    expect(next.consecutiveGoodCount, 1);
  });

  test('Again resets consecutiveGoodCount', () {
    final current = fresh().copyWith(
      state: CardLearningState.review,
      reviewCount: 3,
      correctCount: 3,
      consecutiveGoodCount: 3,
    );
    final next = engine.schedule(
      current: current,
      result: ReviewResult.again,
      now: now,
    );
    expect(next.consecutiveGoodCount, 0);
  });

  test('Hard resets consecutiveGoodCount', () {
    final current = fresh().copyWith(
      state: CardLearningState.review,
      reviewCount: 2,
      correctCount: 2,
      consecutiveGoodCount: 2,
    );
    final next = engine.schedule(
      current: current,
      result: ReviewResult.hard,
      now: now,
    );
    expect(next.consecutiveGoodCount, 0);
  });

  test('three Goods then Again clears the consecutive streak', () {
    var schedule = fresh();
    for (var i = 0; i < 3; i++) {
      schedule = engine.schedule(
        current: schedule,
        result: ReviewResult.good,
        now: now,
      );
    }
    expect(schedule.consecutiveGoodCount, 3);

    schedule = engine.schedule(
      current: schedule,
      result: ReviewResult.again,
      now: now,
    );
    expect(schedule.consecutiveGoodCount, 0);
  });
}
