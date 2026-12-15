import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/review.dart';
import 'package:fiveminutekanji/core/models/start_of_day.dart';
import 'package:fiveminutekanji/services/due_card_selector.dart';
import 'package:fiveminutekanji/services/fsrs_memory.dart';
import 'package:fiveminutekanji/services/recall_estimator.dart';
import 'package:fiveminutekanji/services/srs_engine.dart';

void main() {
  const engine = SrsEngine();
  final now = DateTime(2026, 9, 2, 9);

  /// A review card FSRS already manages: stability [stability] days, last
  /// reviewed [daysAgo] days before [now].
  CardSchedule reviewed({
    required double stability,
    required int daysAgo,
    double difficulty = 5,
    String id = 'k',
  }) {
    final last = now.subtract(Duration(days: daysAgo));
    final interval = Duration(days: stability.round());
    return CardSchedule(
      cardId: id,
      state: CardLearningState.review,
      reviewCount: 5,
      correctCount: 5,
      incorrectCount: 0,
      dueAt: last.add(interval),
      interval: interval,
      ease: 2.5,
      lastReviewedAt: last,
      consecutiveGoodCount: 3,
      stability: stability,
      difficulty: difficulty,
    );
  }

  group('ratings', () {
    test('the three review answers map to FSRS Again, Hard and Good', () {
      expect(FsrsMemory.ratingFor(ReviewResult.again), fsrs.Rating.again);
      expect(FsrsMemory.ratingFor(ReviewResult.hard), fsrs.Rating.hard);
      expect(FsrsMemory.ratingFor(ReviewResult.good), fsrs.Rating.good);
    });

    test('Hard grows stability less than Good on the same card', () {
      final card = reviewed(stability: 7, daysAgo: 7);
      final hard = engine.schedule(
        current: card,
        result: ReviewResult.hard,
        now: now,
      );
      final good = engine.schedule(
        current: card,
        result: ReviewResult.good,
        now: now,
      );
      expect(hard.state, CardLearningState.review);
      expect(hard.stability!, lessThan(good.stability!));
      expect(hard.difficulty!, greaterThan(good.difficulty!));
    });
  });

  group('successful reviews', () {
    test('an on-time Good updates the FSRS state', () {
      final card = reviewed(stability: 7, daysAgo: 7);
      final next = engine.schedule(
        current: card,
        result: ReviewResult.good,
        now: now,
      );

      expect(next.state, CardLearningState.review);
      expect(next.learningStep, isNull);
      expect(next.stability!, greaterThan(7));
      expect(next.difficulty, inInclusiveRange(1.0, 10.0));
      expect(next.lastReviewedAt, now);
      expect(next.reviewCount, card.reviewCount + 1);
      expect(next.correctCount, card.correctCount + 1);
      expect(next.lapses, 0);
      expect(next.dueAt, now.add(next.interval));
      // At 90% desired retention FSRS schedules one stability ahead.
      expect(next.interval.inDays, next.stability!.round());
    });

    test('an overdue Good uses the real elapsed time, not the due date', () {
      // Scheduled 7 days out, actually reviewed after 12.
      final late = reviewed(stability: 7, daysAgo: 12);
      expect(late.dueAt, now.subtract(const Duration(days: 5)));

      final next = engine.schedule(
        current: late,
        result: ReviewResult.good,
        now: now,
      );

      // The same review run straight through the package with a 12-day gap.
      final direct = FsrsMemory.scheduler
          .reviewCard(
            fsrs.Card(
              cardId: 1,
              state: fsrs.State.review,
              stability: 7,
              difficulty: 5,
              due: late.dueAt.toUtc(),
              lastReview: now.subtract(const Duration(days: 12)).toUtc(),
            ),
            fsrs.Rating.good,
            reviewDateTime: now.toUtc(),
          )
          .card;
      expect(next.stability, direct.stability);
      expect(next.difficulty, direct.difficulty);

      // The next interval starts from the real review, not from the old due
      // date, and is not the 7-day schedule replayed.
      expect(next.dueAt, now.add(next.interval));
      expect(next.dueAt.isAfter(late.dueAt.add(late.interval)), isTrue);
    });

    test('recalling a card late earns more stability than on time', () {
      final onTime = engine.schedule(
        current: reviewed(stability: 7, daysAgo: 7),
        result: ReviewResult.good,
        now: now,
      );
      final late = engine.schedule(
        current: reviewed(stability: 7, daysAgo: 12),
        result: ReviewResult.good,
        now: now,
      );

      expect(late.stability!, greaterThan(onTime.stability!));
      expect(late.interval, greaterThan(onTime.interval));
    });
  });

  group('failed reviews', () {
    test('an on-time Again sends the card to relearning', () {
      final card = reviewed(stability: 7, daysAgo: 7);
      final next = engine.schedule(
        current: card,
        result: ReviewResult.again,
        now: now,
      );

      expect(next.state, CardLearningState.learning);
      expect(next.isRelearning, isTrue);
      expect(next.learningStep, 0);
      expect(next.lapses, 1);
      expect(next.incorrectCount, 1);
      expect(next.consecutiveGoodCount, 0);
      expect(next.stability!, lessThan(7));
      expect(next.interval, SrsEngine.againInterval);
      expect(next.dueAt, now.add(SrsEngine.againInterval));
      expect(next.isLearningProtected, isTrue);
    });

    test('a late Again keeps more stability than an on-time Again', () {
      final onTime = engine.schedule(
        current: reviewed(stability: 7, daysAgo: 7),
        result: ReviewResult.again,
        now: now,
      );
      final late = engine.schedule(
        current: reviewed(stability: 7, daysAgo: 17),
        result: ReviewResult.again,
        now: now,
      );

      // The card survived ten extra days before it was forgotten.
      expect(late.stability!, greaterThan(onTime.stability!));
      // No extra overdue penalty: both relearn on the same first step.
      expect(late.interval, onTime.interval);
      expect(late.learningStep, onTime.learningStep);
      expect(late.difficulty, onTime.difficulty);
    });

    test('relearning returns to review once both steps pass', () {
      var card = engine.schedule(
        current: reviewed(stability: 7, daysAgo: 7),
        result: ReviewResult.again,
        now: now,
      );
      final retry = now.add(const Duration(minutes: 2));
      card = engine.schedule(
        current: card,
        result: ReviewResult.good,
        now: retry,
      );
      expect(card.isRelearning, isTrue);
      expect(card.learningStep, 1);
      expect(card.dueAt, retry.add(SrsEngine.graduatingInterval));
      expect(card.isLearningProtected, isTrue);

      final nextDay = retry.add(const Duration(days: 1));
      card = engine.schedule(
        current: card,
        result: ReviewResult.good,
        now: nextDay,
      );
      expect(card.state, CardLearningState.review);
      expect(card.isRelearning, isFalse);
      expect(card.learningStep, isNull);
      expect(card.lapses, 1);
      expect(card.isLearningProtected, isFalse);
      expect(card.interval, greaterThanOrEqualTo(const Duration(days: 1)));
    });

    test('repeated failures keep lowering stability and stay relearning', () {
      var card = reviewed(stability: 20, daysAgo: 20);
      final stabilities = <double>[];
      var at = now;
      for (var day = 0; day < 3; day++) {
        card = engine.schedule(
          current: card,
          result: ReviewResult.again,
          now: at,
        );
        expect(card.isRelearning, isTrue);
        expect(card.learningStep, 0);
        stabilities.add(card.stability!);
        // Relearn in the sitting, then fail again after it graduates.
        card = engine.schedule(
          current: card,
          result: ReviewResult.good,
          now: at.add(const Duration(minutes: 2)),
        );
        at = at.add(const Duration(days: 1, minutes: 5));
        card = engine.schedule(
          current: card,
          result: ReviewResult.good,
          now: at,
        );
        at = card.dueAt;
      }
      expect(card.lapses, 3);
      expect(stabilities[1], lessThan(20));
      expect(stabilities[2], lessThan(20));
      expect(card.incorrectCount, 3);
    });

    test('the last allowed miss rests the kanji as tricky', () {
      var card = reviewed(stability: 3, daysAgo: 3);
      for (var i = 0; i < SrsEngine.incorrectsToBecomeTricky; i++) {
        card = engine.schedule(
          current: card,
          result: ReviewResult.again,
          now: now.add(Duration(minutes: i * 2)),
          studyDays: 10,
        );
      }
      expect(card.isTricky, isTrue);
      expect(card.trickyAtStudyDay, 10);
      expect(card.isLearningProtected, isFalse);
    });
  });

  group('on time versus overdue', () {
    test('elapsed time changes stability after Good and after Again', () {
      for (final result in [ReviewResult.good, ReviewResult.again]) {
        final onTime = engine.schedule(
          current: reviewed(stability: 10, daysAgo: 10),
          result: result,
          now: now,
        );
        final overdue = engine.schedule(
          current: reviewed(stability: 10, daysAgo: 30),
          result: result,
          now: now,
        );
        expect(
          overdue.stability,
          isNot(onTime.stability),
          reason: '$result should see the 20 extra days',
        );
      }
    });
  });

  group('determinism', () {
    test('identical inputs give identical FSRS output', () {
      final card = reviewed(stability: 9.5, daysAgo: 11, difficulty: 6.2);
      final a = engine.schedule(
        current: card,
        result: ReviewResult.good,
        now: now,
      );
      final b = engine.schedule(
        current: card,
        result: ReviewResult.good,
        now: now,
      );
      expect(jsonEncode(a.toJson()), jsonEncode(b.toJson()));
    });
  });

  group('time zones and the study-day boundary', () {
    test('the same instant in UTC or local time schedules the same', () {
      final card = reviewed(stability: 7, daysAgo: 9);
      final local = engine.schedule(
        current: card,
        result: ReviewResult.good,
        now: now,
      );
      final utc = engine.schedule(
        current: card,
        result: ReviewResult.good,
        now: now.toUtc(),
      );

      expect(utc.dueAt.isUtc, isTrue);
      expect(local.dueAt.isUtc, isFalse);
      expect(utc.dueAt.isAtSameMomentAs(local.dueAt), isTrue);
      expect(utc.stability, local.stability);
      expect(utc.interval, local.interval);
    });

    test('stored timestamps round-trip with their instant intact', () {
      final card = engine.schedule(
        current: reviewed(stability: 7, daysAgo: 7),
        result: ReviewResult.good,
        now: now.toUtc(),
      );
      final loaded = CardSchedule.fromJson(
        jsonDecode(jsonEncode(card.toJson())) as Map<String, dynamic>,
      )!;
      expect(loaded.dueAt.isAtSameMomentAs(card.dueAt), isTrue);
      expect(loaded.lastReviewedAt!.isAtSameMomentAs(now), isTrue);
      expect(loaded.stability, card.stability);
    });

    test('elapsed time is measured from timestamps, not 4 AM study days', () {
      // 03:30 and 04:30 the next morning are two study days apart under the
      // 4 AM boundary but only 25 hours apart in real time.
      final first = DateTime(2026, 9, 2, 3, 30);
      final second = DateTime(2026, 9, 3, 4, 30);
      const boundary = StartOfDay.defaults;
      expect(
        boundary.studyDate(second).difference(boundary.studyDate(first)).inDays,
        2,
      );

      var card = engine.introduce(
        current: CardSchedule.fresh('k', first),
        now: first,
      );
      card = engine.schedule(
        current: card,
        result: ReviewResult.good,
        now: first,
      );
      expect(card.dueAt, first.add(const Duration(days: 1)));
      expect(
        const DueCardSelector().isAvailableToday(
          card,
          second,
          startOfDay: boundary,
        ),
        isTrue,
      );

      final next = engine.schedule(
        current: card,
        result: ReviewResult.good,
        now: second,
      );
      final direct = FsrsMemory.scheduler
          .reviewCard(
            FsrsMemory.toCard(card),
            fsrs.Rating.good,
            reviewDateTime: second.toUtc(),
          )
          .card;
      expect(next.stability, direct.stability);
      expect(next.lastReviewedAt, second);
      expect(next.dueAt, second.add(next.interval));
    });
  });

  group('migration of saved progress', () {
    Map<String, dynamic> legacyJson({
      String state = 'review',
      int intervalDays = 20,
      double ease = 2.1,
      String? lastReviewedAt,
      String? dueAt,
    }) {
      return {
        'cardId': 'old',
        'state': state,
        'reviewCount': 6,
        'correctCount': 5,
        'incorrectCount': 1,
        'dueAt': dueAt ?? now.toIso8601String(),
        'intervalSeconds': intervalDays * Duration.secondsPerDay,
        'ease': ease,
        'lastReviewedAt':
            lastReviewedAt ??
            now.subtract(Duration(days: intervalDays)).toIso8601String(),
        'consecutiveGoodCount': 2,
      };
    }

    test('a pre-FSRS review card keeps its progress and due date', () {
      final old = CardSchedule.fromJson(legacyJson())!;

      expect(old.state, CardLearningState.review);
      expect(old.reviewCount, 6);
      expect(old.dueAt, now);
      expect(old.stability, isNull);
      expect(old.isLearningProtected, isFalse);

      final memory = FsrsMemory.memoryOf(old)!;
      expect(memory.seeded, isTrue);
      expect(memory.stability, closeTo(20, 1e-9));
      expect(memory.difficulty, greaterThan(FsrsMemory.seedDifficulty(2.5)));
      expect(memory.difficulty, lessThan(10));
      // Due exactly at its old interval: FSRS reads 90% recall there.
      expect(
        const RecallEstimator().probability(
          schedule: old,
          now: now,
          isNew: false,
        ),
        closeTo(0.9, 1e-6),
      );

      final next = engine.schedule(
        current: old,
        result: ReviewResult.good,
        now: now,
      );
      expect(next.reviewCount, 7);
      expect(next.stability!, greaterThan(20));
      expect(next.interval, greaterThan(const Duration(days: 20)));
      expect(CardSchedule.fromJson(next.toJson())!.stability, next.stability);
    });

    test('a Mark-as-Known card without a review starts its clock at the '
        'start of its interval', () {
      final known = CardSchedule.fromJson({
        ...legacyJson(intervalDays: 30),
        'reviewCount': 0,
        'correctCount': 0,
        'incorrectCount': 0,
        'lastReviewedAt': null,
        'introducedAsKnown': true,
      })!;
      expect(known.awaitsFirstKnownReview, isTrue);
      final memory = FsrsMemory.memoryOf(known)!;
      expect(memory.lastReview, now.subtract(const Duration(days: 30)));
      expect(memory.stability, closeTo(30, 1e-9));

      final next = engine.schedule(
        current: known,
        result: ReviewResult.good,
        now: now,
      );
      expect(next.awaitsFirstKnownReview, isFalse);
      expect(next.interval, greaterThan(const Duration(days: 30)));
    });

    test('an old in-app learning card stays protected and keeps its due', () {
      final learning = CardSchedule.fromJson({
        ...legacyJson(state: 'learning'),
        'intervalSeconds': 60,
        'lastReviewedAt': now
            .subtract(const Duration(minutes: 1))
            .toIso8601String(),
      })!;
      expect(learning.learningStep, isNull);
      expect(learning.isLearningProtected, isTrue);
      expect(learning.dueAt, now);

      final next = engine.schedule(
        current: learning,
        result: ReviewResult.good,
        now: now,
      );
      expect(next.learningStep, 1);
      expect(next.stability, isNotNull);
    });

    test('incomplete or damaged data is seeded safely', () {
      final bare = CardSchedule.fromJson({
        'cardId': 'bare',
        'state': 'review',
        'dueAt': now.toIso8601String(),
      })!;
      final memory = FsrsMemory.memoryOf(bare)!;
      expect(memory.stability, FsrsMemory.initialStability(fsrs.Rating.good));
      expect(memory.lastReview, isNotNull);
      expect(
        () =>
            engine.schedule(current: bare, result: ReviewResult.good, now: now),
        returnsNormally,
      );

      final damaged = CardSchedule.fromJson({
        ...legacyJson(),
        'stability': -3,
        'difficulty': 'x',
      })!;
      expect(damaged.stability, isNull);
      expect(damaged.difficulty, isNull);
      expect(FsrsMemory.memoryOf(damaged)!.stability, closeTo(20, 1e-9));
    });

    test('FSRS fields round-trip and older readers can ignore them', () {
      final card = engine.schedule(
        current: reviewed(stability: 7, daysAgo: 7),
        result: ReviewResult.again,
        now: now,
      );
      final json = card.toJson();
      expect(json['stability'], card.stability);
      expect(json['difficulty'], card.difficulty);
      expect(json['learningStep'], 0);
      expect(json['relearning'], isTrue);
      expect(json['lapses'], 1);
      // Every pre-FSRS key is still written.
      for (final key in ['state', 'dueAt', 'intervalSeconds', 'ease']) {
        expect(json.containsKey(key), isTrue);
      }

      final loaded = CardSchedule.fromJson(json)!;
      expect(loaded.stability, card.stability);
      expect(loaded.difficulty, card.difficulty);
      expect(loaded.learningStep, 0);
      expect(loaded.isRelearning, isTrue);
      expect(loaded.lapses, 1);
      expect(loaded.withCardId('moved').stability, card.stability);
    });
  });

  group('recall estimate', () {
    test('reads FSRS retrievability with fractional days', () {
      final card = reviewed(stability: 4, daysAgo: 4);
      const estimator = RecallEstimator();
      final atDue = estimator.probability(
        schedule: card,
        now: now,
        isNew: false,
      );
      final halfDayLater = estimator.probability(
        schedule: card,
        now: now.add(const Duration(hours: 12)),
        isNew: false,
      );
      expect(atDue, closeTo(0.9, 1e-6));
      expect(halfDayLater, lessThan(atDue));
      expect(estimator.probability(schedule: null, now: now, isNew: true), 0);
    });
  });
}
