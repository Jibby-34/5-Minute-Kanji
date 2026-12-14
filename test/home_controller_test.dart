import 'package:flutter_test/flutter_test.dart';
import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/progress.dart';
import 'package:fiveminutekanji/core/models/review.dart';
import 'package:fiveminutekanji/core/models/start_of_day.dart';
import 'package:fiveminutekanji/core/models/study_phase.dart';
import 'package:fiveminutekanji/features/home/home_controller.dart';
import 'package:fiveminutekanji/services/card_time_estimator.dart';
import 'package:fiveminutekanji/features/review/review_controller.dart';
import 'package:fiveminutekanji/services/srs_engine.dart';

import 'support/fakes.dart';

void main() {
  var now = DateTime(2026, 9, 2, 8);
  final cards = [testCard('a', keyword: 'one'), testCard('b', keyword: 'two')];

  HomeController home(MemoryProgressRepository progress) {
    return HomeController(
      kanjiRepository: FakeKanjiRepository(cards),
      progressRepository: progress,
      config: const ReviewSessionConfig(
        duration: Duration(minutes: 5),
        maxCards: 25,
        averageSecondsPerCard: 12,
      ),
      clock: () => now,
    );
  }

  test('first launch counts new kanji separately from due reviews', () async {
    final progress = MemoryProgressRepository();
    await progress.seedIfNeeded(const ['a', 'b'], now: now);
    final controller = home(progress);

    await controller.load();

    expect(controller.dueCount, 0);
    expect(controller.newRemainingToday, 2);
    expect(controller.remainingToday, 2);
    expect(controller.estimatedMinutes, 2);
    expect(controller.isCaughtUp, isFalse);
    expect(controller.streak, 0);

    const estimator = CardTimeEstimator();
    final reserved = estimator.estimate(null, isNew: true).inSeconds * 2;
    expect(controller.studyAllocation.reviewCards, 0);
    expect(controller.studyAllocation.newCards, 2);
    expect(controller.studyAllocation.reviewSeconds, 0);
    expect(controller.studyAllocation.newSeconds, reserved * 2);
    expect(
      controller.studyAllocation.totalSeconds,
      controller.studyAllocation.reviewSeconds +
          controller.studyAllocation.newSeconds,
    );
  });

  test(
    'learning a kanji decreases remaining before the first retrieval',
    () async {
      final progress = MemoryProgressRepository();
      await progress.seedIfNeeded(const ['a', 'b'], now: now);
      final review = ReviewController(
        progressRepository: progress,
        srsEngine: const SrsEngine(),
        cards: [cards.first],
        config: const ReviewSessionConfig(
          duration: Duration(minutes: 5),
          maxCards: 1,
        ),
        startTime: now,
        clock: () => now,
        schedules: Map<String, CardSchedule>.from(progress.schedules),
      );
      expect(review.phase, StudyPhase.learn);
      review.beginPractice();
      await review.completePractice();

      final controller = home(progress);
      await controller.load();
      expect(controller.newRemainingToday, 1);
      expect(controller.remainingToday, 1);
      expect(controller.dueCount, 1);
      expect(controller.isCaughtUp, isFalse);
    },
  );

  test('Good removes a card from due until its interval elapses', () async {
    final progress = MemoryProgressRepository();
    await progress.seedIfNeeded(const ['a', 'b'], now: now);
    await progress.saveSchedule(
      CardSchedule(
        cardId: 'a',
        state: CardLearningState.review,
        reviewCount: 1,
        correctCount: 1,
        incorrectCount: 0,
        dueAt: now,
        interval: SrsEngine.graduatingInterval,
        ease: 2.5,
        lastReviewedAt: now,
        consecutiveGoodCount: 1,
      ),
    );
    final review = ReviewController(
      progressRepository: progress,
      srsEngine: const SrsEngine(),
      cards: [cards.first],
      config: const ReviewSessionConfig(
        duration: Duration(minutes: 5),
        maxCards: 1,
      ),
      startTime: now,
      clock: () => now,
      schedules: Map<String, CardSchedule>.from(progress.schedules),
    );
    expect(review.phase, StudyPhase.recall);
    review.submit();
    await review.rate(ReviewResult.good);

    final controller = home(progress);
    await controller.load();
    expect(controller.dueCount, 0);
    expect(controller.newRemainingToday, 1);
    expect((await controller.cardsForSession()).single.id, 'b');

    review.dispose();
    final reviewed = await progress.getSchedule('a');
    now = reviewed!.dueAt;
    await controller.load();
    expect(controller.dueCount, 1);
    expect(controller.newRemainingToday, 1);
  });

  test('cards due later today count as today\'s workload', () async {
    final today = DateTime(2026, 9, 2, 8);
    final laterToday = DateTime(2026, 9, 2, 18);
    final tomorrow = DateTime(2026, 9, 3, 8);
    final progress = MemoryProgressRepository(
      schedules: {
        'a': CardSchedule(
          cardId: 'a',
          state: CardLearningState.review,
          reviewCount: 1,
          correctCount: 1,
          incorrectCount: 0,
          dueAt: laterToday,
          interval: const Duration(hours: 6),
          ease: 2.5,
          lastReviewedAt: today,
        ),
        'b': CardSchedule(
          cardId: 'b',
          state: CardLearningState.review,
          reviewCount: 1,
          correctCount: 1,
          incorrectCount: 0,
          dueAt: tomorrow,
          interval: const Duration(days: 1),
          ease: 2.5,
          lastReviewedAt: today,
        ),
      },
    );
    final controller = HomeController(
      kanjiRepository: FakeKanjiRepository(cards),
      progressRepository: progress,
      config: const ReviewSessionConfig(
        duration: Duration(minutes: 5),
        maxCards: 25,
        averageSecondsPerCard: 12,
      ),
      clock: () => today,
    );
    await controller.load();

    expect(controller.dueCount, 1);
    expect(controller.newRemainingToday, 0);
    expect(controller.isCaughtUp, isFalse);
    expect((await controller.cardsForSession()).single.id, 'a');
    expect(controller.nextReviewAt, today);
  });

  test('caught-up home does not start a review session', () async {
    final later = now.add(const Duration(days: 3));
    final progress = MemoryProgressRepository(
      schedules: {
        'a': CardSchedule(
          cardId: 'a',
          state: CardLearningState.review,
          reviewCount: 1,
          correctCount: 1,
          incorrectCount: 0,
          dueAt: later,
          interval: const Duration(days: 3),
          ease: 2.5,
          lastReviewedAt: now,
        ),
        'b': CardSchedule(
          cardId: 'b',
          state: CardLearningState.review,
          reviewCount: 1,
          correctCount: 1,
          incorrectCount: 0,
          dueAt: later,
          interval: const Duration(days: 3),
          ease: 2.5,
          lastReviewedAt: now,
        ),
      },
    );
    final controller = home(progress);
    await controller.load();

    expect(controller.isCaughtUp, isTrue);
    expect(controller.dueCount, 0);
    expect(controller.newRemainingToday, 0);
    expect(controller.nextReviewAt, later);
    expect(await controller.cardsForSession(), isEmpty);
  });

  test('last sitting includes every remaining new kanji', () async {
    final mixCards = [
      testCard('r1'),
      testCard('r2'),
      testCard('r3'),
      testCard('r4'),
      testCard('r5'),
      testCard('n1'),
      testCard('n2'),
      testCard('n3'),
      testCard('n4'),
    ];
    final progress = MemoryProgressRepository(
      settings: const AppSettings(newKanjiPerDay: 10),
      schedules: {
        for (final id in ['r1', 'r2', 'r3', 'r4', 'r5'])
          id: CardSchedule(
            cardId: id,
            state: CardLearningState.review,
            reviewCount: 1,
            correctCount: 1,
            incorrectCount: 0,
            dueAt: now,
            interval: SrsEngine.graduatingInterval,
            ease: 2.5,
            lastReviewedAt: now,
            consecutiveGoodCount: 1,
          ),
        for (final id in ['n1', 'n2', 'n3', 'n4'])
          id: CardSchedule.fresh(id, now),
      },
    );
    final controller = HomeController(
      kanjiRepository: FakeKanjiRepository(mixCards),
      progressRepository: progress,
      config: const ReviewSessionConfig(
        duration: Duration(minutes: 5),
        maxCards: 25,
        averageSecondsPerCard: 12,
      ),
      clock: () => now,
    );
    await controller.load();
    final session = await controller.cardsForSession();

    expect(controller.dueCount, 5);
    expect(controller.newRemainingToday, 4);
    expect(session.where((card) => card.id.startsWith('n')).length, 4);
    expect(session.where((card) => card.id.startsWith('r')).length, 5);
    expect(session.first.id.startsWith('n'), isFalse);
    expect(session.last.id.startsWith('r'), isTrue);
  });

  test('0 reviews still queues all 5 new kanji', () async {
    final newCards = [
      testCard('n1'),
      testCard('n2'),
      testCard('n3'),
      testCard('n4'),
      testCard('n5'),
    ];
    final progress = MemoryProgressRepository(
      settings: const AppSettings(newKanjiPerDay: 5),
      schedules: {
        for (final card in newCards) card.id: CardSchedule.fresh(card.id, now),
      },
    );
    final controller = HomeController(
      kanjiRepository: FakeKanjiRepository(newCards),
      progressRepository: progress,
      config: const ReviewSessionConfig(
        duration: Duration(minutes: 5),
        maxCards: 25,
        averageSecondsPerCard: 12,
      ),
      clock: () => now,
    );
    await controller.load();
    final session = await controller.cardsForSession();

    expect(controller.dueCount, 0);
    expect(controller.newRemainingToday, 5);
    expect(controller.isCaughtUp, isFalse);
    expect(session.map((card) => card.id), ['n1', 'n2', 'n3', 'n4', 'n5']);
    expect(controller.studyItemCount, 10);
    expect(controller.studyAllocation.reviewCards, 0);
    expect(controller.studyAllocation.newCards, 5);
    expect(controller.studyAllocation.reviewSeconds, 0);
    expect(controller.studyAllocation.newSeconds, greaterThan(0));
    expect(
      controller.estimatedMinutes,
      estimatedMinutesFor(
        Duration(seconds: controller.studyAllocation.totalSeconds),
      ),
    );
  });

  test('1 review and 5 new still queues every new kanji', () async {
    final cards = [
      testCard('r1'),
      testCard('n1'),
      testCard('n2'),
      testCard('n3'),
      testCard('n4'),
      testCard('n5'),
    ];
    final progress = MemoryProgressRepository(
      settings: const AppSettings(newKanjiPerDay: 5),
      schedules: {
        'r1': CardSchedule(
          cardId: 'r1',
          state: CardLearningState.review,
          reviewCount: 1,
          correctCount: 1,
          incorrectCount: 0,
          dueAt: now,
          interval: SrsEngine.graduatingInterval,
          ease: 2.5,
          lastReviewedAt: now,
          consecutiveGoodCount: 1,
        ),
        for (final id in ['n1', 'n2', 'n3', 'n4', 'n5'])
          id: CardSchedule.fresh(id, now),
      },
    );
    final controller = HomeController(
      kanjiRepository: FakeKanjiRepository(cards),
      progressRepository: progress,
      config: const ReviewSessionConfig(
        duration: Duration(minutes: 5),
        maxCards: 25,
        averageSecondsPerCard: 12,
      ),
      clock: () => now,
    );
    await controller.load();
    final session = await controller.cardsForSession();

    expect(controller.dueCount, 1);
    expect(controller.newRemainingToday, 5);
    expect(session.where((card) => card.id.startsWith('n')).length, 5);
    expect(session.where((card) => card.id == 'r1').length, 1);
    expect(session.last.id, 'r1');
    expect(controller.studyItemCount, 11);
    expect(controller.studyAllocation.reviewCards, 1);
    expect(controller.studyAllocation.newCards, 5);
    expect(
      controller.studyAllocation.totalSeconds,
      controller.studyAllocation.reviewSeconds +
          controller.studyAllocation.newSeconds,
    );
    expect(controller.studyAllocation.reviewSeconds, greaterThan(0));
    expect(
      controller.studyAllocation.newSeconds,
      greaterThan(controller.studyAllocation.reviewSeconds),
    );
  });

  test(
    'home is not caught up until 0-review new kanji are all learned',
    () async {
      final newCards = [
        testCard('n1'),
        testCard('n2'),
        testCard('n3'),
        testCard('n4'),
        testCard('n5'),
      ];
      final progress = MemoryProgressRepository(
        settings: const AppSettings(newKanjiPerDay: 5),
        schedules: {
          for (final card in newCards)
            card.id: CardSchedule.fresh(card.id, now),
        },
      );
      final home = HomeController(
        kanjiRepository: FakeKanjiRepository(newCards),
        progressRepository: progress,
        config: const ReviewSessionConfig(
          duration: Duration(minutes: 5),
          maxCards: 25,
          averageSecondsPerCard: 12,
        ),
        clock: () => now,
      );
      await home.load();
      final sessionCards = await home.cardsForSession();
      expect(sessionCards.length, 5);
      expect(home.isCaughtUp, isFalse);

      final review = ReviewController(
        progressRepository: progress,
        srsEngine: const SrsEngine(),
        cards: sessionCards,
        config: const ReviewSessionConfig(
          duration: Duration(minutes: 5),
          maxCards: 25,
        ),
        startTime: now,
        clock: () => now,
        schedules: Map<String, CardSchedule>.from(progress.schedules),
      );

      var learned = 0;
      while (!review.isComplete) {
        if (review.phase == StudyPhase.learn) {
          review.beginPractice();
          await review.completePractice();
          learned++;
          await home.load();
          if (learned < 5) {
            expect(home.isCaughtUp, isFalse);
            expect(home.newRemainingToday, 5 - learned);
          }
        } else {
          review.submit();
          await review.rate(ReviewResult.good);
        }
      }

      expect(learned, 5);
      await home.load();
      expect(home.newRemainingToday, 0);
      expect(home.isCaughtUp, isTrue);
    },
  );

  test('cards due before 4:00 AM count as today\'s workload', () async {
    final morning = DateTime(2026, 9, 2, 8);
    final beforeBoundary = DateTime(2026, 9, 3, 3, 59);
    final atBoundary = DateTime(2026, 9, 3, 4);
    final progress = MemoryProgressRepository(
      schedules: {
        'a': CardSchedule(
          cardId: 'a',
          state: CardLearningState.review,
          reviewCount: 1,
          correctCount: 1,
          incorrectCount: 0,
          dueAt: beforeBoundary,
          interval: const Duration(hours: 6),
          ease: 2.5,
          lastReviewedAt: morning,
        ),
        'b': CardSchedule(
          cardId: 'b',
          state: CardLearningState.review,
          reviewCount: 1,
          correctCount: 1,
          incorrectCount: 0,
          dueAt: atBoundary,
          interval: const Duration(days: 1),
          ease: 2.5,
          lastReviewedAt: morning,
        ),
      },
    );
    final controller = HomeController(
      kanjiRepository: FakeKanjiRepository(cards),
      progressRepository: progress,
      config: const ReviewSessionConfig(
        duration: Duration(minutes: 5),
        maxCards: 25,
        averageSecondsPerCard: 12,
      ),
      clock: () => morning,
    );
    await controller.load();

    expect(controller.dueCount, 1);
    expect((await controller.cardsForSession()).single.id, 'a');
    expect(controller.nextReviewAt, morning);
  });

  test('changing start of day immediately rewrites today\'s window', () async {
    final lateNight = DateTime(2026, 9, 9, 3);
    final progress = MemoryProgressRepository(
      settings: const AppSettings(startOfDay: StartOfDay(hour: 4)),
      dailyNewKanji: DailyNewKanjiProgress(
        date: DateTime(2026, 9, 8),
        count: 5,
      ),
      schedules: {
        'a': CardSchedule(
          cardId: 'a',
          state: CardLearningState.review,
          reviewCount: 1,
          correctCount: 1,
          incorrectCount: 0,
          dueAt: DateTime(2026, 9, 9, 2),
          interval: const Duration(hours: 6),
          ease: 2.5,
          lastReviewedAt: DateTime(2026, 9, 8, 20),
        ),
        'b': CardSchedule.fresh('b', lateNight),
      },
    );
    final controller = HomeController(
      kanjiRepository: FakeKanjiRepository(cards),
      progressRepository: progress,
      config: const ReviewSessionConfig(
        duration: Duration(minutes: 5),
        maxCards: 25,
        averageSecondsPerCard: 12,
      ),
      clock: () => lateNight,
    );

    await controller.load();
    expect(controller.dueCount, 1);
    expect(controller.newRemainingToday, 0);

    await progress.saveSettings(
      const AppSettings(startOfDay: StartOfDay(hour: 2)),
    );
    await controller.load();
    expect(controller.newRemainingToday, 1);
  });

  test(
    'an earlier start of day can move a late due card to tomorrow',
    () async {
      final evening = DateTime(2026, 9, 8, 20);
      final dueAt = DateTime(2026, 9, 9, 3, 30);
      final progress = MemoryProgressRepository(
        settings: const AppSettings(startOfDay: StartOfDay(hour: 4)),
        schedules: {
          'a': CardSchedule(
            cardId: 'a',
            state: CardLearningState.review,
            reviewCount: 1,
            correctCount: 1,
            incorrectCount: 0,
            dueAt: dueAt,
            interval: const Duration(hours: 6),
            ease: 2.5,
            lastReviewedAt: evening,
          ),
          'b': CardSchedule(
            cardId: 'b',
            state: CardLearningState.review,
            reviewCount: 1,
            correctCount: 1,
            incorrectCount: 0,
            dueAt: DateTime(2026, 9, 10, 8),
            interval: const Duration(days: 1),
            ease: 2.5,
            lastReviewedAt: evening,
          ),
        },
      );
      final controller = HomeController(
        kanjiRepository: FakeKanjiRepository(cards),
        progressRepository: progress,
        config: const ReviewSessionConfig(
          duration: Duration(minutes: 5),
          maxCards: 25,
          averageSecondsPerCard: 12,
        ),
        clock: () => evening,
      );

      await controller.load();
      expect(controller.dueCount, 1);

      await progress.saveSettings(
        const AppSettings(startOfDay: StartOfDay(hour: 3)),
      );
      await controller.load();
      expect(controller.dueCount, 0);
    },
  );
}
