import 'package:flutter_test/flutter_test.dart';
import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/daily_session_plan.dart';
import 'package:fiveminutekanji/core/models/progress.dart';
import 'package:fiveminutekanji/core/models/review.dart';
import 'package:fiveminutekanji/core/models/study_phase.dart';
import 'package:fiveminutekanji/features/review/review_controller.dart';
import 'package:fiveminutekanji/services/daily_workload.dart';
import 'package:fiveminutekanji/services/due_card_selector.dart';
import 'package:fiveminutekanji/services/srs_engine.dart';

import 'support/fakes.dart';

void main() {
  final now = DateTime(2026, 9, 2, 8);
  const config = ReviewSessionConfig(
    duration: Duration(minutes: 5),
    maxCards: 3,
  );

  CardSchedule dueReview(String id) {
    return CardSchedule(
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
    );
  }

  Future<ReviewController> controllerFor({
    required MemoryProgressRepository progress,
    required List<String> ids,
    bool practice = false,
    bool alreadyReviewed = false,
    DateTime Function()? clock,
  }) async {
    final cards = ids.map(testCard).toList();
    await progress.seedIfNeeded(ids, now: now);
    if (alreadyReviewed) {
      for (final id in ids) {
        await progress.saveSchedule(dueReview(id));
      }
    }
    return ReviewController(
      progressRepository: progress,
      srsEngine: const SrsEngine(),
      cards: cards,
      config: config,
      isPractice: practice,
      startTime: now,
      clock: clock ?? () => now,
      schedules: Map<String, CardSchedule>.from(progress.schedules),
    );
  }

  test(
    'Good updates SRS state and ends the session on the last card',
    () async {
      final progress = MemoryProgressRepository();
      final controller = await controllerFor(
        progress: progress,
        ids: ['a'],
        alreadyReviewed: true,
      );

      expect(controller.current?.id, 'a');
      expect(controller.phase, StudyPhase.recall);
      controller.submit();
      final summary = await controller.rate(ReviewResult.good);

      expect(summary, isNotNull);
      expect(summary!.reviewedCount, 1);
      expect(summary.successfulCount, 1);
      expect(controller.isComplete, isTrue);

      final schedule = await progress.getSchedule('a');
      expect(schedule!.state, CardLearningState.review);
      // Reviewed again the same moment it was last reviewed: FSRS gives a
      // same-day review only a short-term stability bump, so the interval
      // stays at one day instead of multiplying.
      expect(schedule.interval, const Duration(days: 1));
      expect(schedule.stability, greaterThan(1));
      expect(schedule.dueAt, now.add(schedule.interval));
      expect(schedule.reviewCount, 2);
      expect(schedule.correctCount, 2);
      expect(schedule.incorrectCount, 0);
      expect(schedule.lastReviewedAt, now);
      expect(progress.history.single.rating, ReviewResult.good);
      expect(progress.streak.current, 1);
    },
  );

  test('Again keeps the card in-session and schedules a soon review', () async {
    final progress = MemoryProgressRepository();
    final controller = await controllerFor(
      progress: progress,
      ids: ['a', 'b'],
      alreadyReviewed: true,
    );

    expect(controller.phase, StudyPhase.recall);
    controller.submit();
    expect(await controller.rate(ReviewResult.again), isNull);
    expect(controller.isComplete, isFalse);
    expect(controller.current?.id, 'b');

    final schedule = await progress.getSchedule('a');
    expect(schedule!.state, CardLearningState.learning);
    expect(schedule.dueAt, now.add(SrsEngine.againInterval));
    expect(schedule.incorrectCount, 1);
    expect(schedule.correctCount, 1);
    expect(schedule.lastReviewedAt, now);
    expect(progress.streak.current, 1);
  });

  test('a missed day adds one study day and does not reset', () async {
    final progress = MemoryProgressRepository();
    progress.streak = StreakInfo(
      current: 8,
      lastStudyDate: DateTime(2026, 8, 30),
    );
    final controller = await controllerFor(
      progress: progress,
      ids: ['a', 'b'],
      alreadyReviewed: true,
    );

    controller.submit();
    expect(await controller.rate(ReviewResult.good), isNull);
    expect(progress.streak.current, 9);
    expect(progress.streak.lastStudyDate, DateTime(2026, 9, 2));

    controller.submit();
    final summary = await controller.rate(ReviewResult.good);
    expect(summary, isNotNull);
    expect(progress.streak.current, 9);
  });

  test('marking a kanji known does not change days studied', () async {
    final progress = MemoryProgressRepository();
    progress.streak = StreakInfo(
      current: 4,
      lastStudyDate: DateTime(2026, 8, 1),
    );
    final controller = await controllerFor(progress: progress, ids: ['a']);

    expect(controller.phase, StudyPhase.learn);
    await controller.markCurrentAsKnown();
    expect(progress.streak.current, 4);
    expect(progress.streak.lastStudyDate, DateTime(2026, 8, 1));
  });

  test(
    'Again then Good on the same card writes the final Good schedule',
    () async {
      final progress = MemoryProgressRepository();
      final controller = await controllerFor(
        progress: progress,
        ids: ['a'],
        alreadyReviewed: true,
      );

      controller.submit();
      await controller.rate(ReviewResult.again);
      expect(controller.current?.id, 'a');
      expect(controller.submitted, isFalse);
      expect(controller.phase, StudyPhase.recall);

      controller.submit();
      final summary = await controller.rate(ReviewResult.good);

      expect(summary, isNotNull);
      final schedule = await progress.getSchedule('a');
      // The miss sent the review card to FSRS relearning. The same-sitting
      // Good moves it to the next-day relearning step.
      expect(schedule!.state, CardLearningState.learning);
      expect(schedule.isRelearning, isTrue);
      expect(schedule.learningStep, 1);
      expect(schedule.lapses, 1);
      expect(schedule.isLearningProtected, isTrue);
      expect(schedule.dueAt, now.add(SrsEngine.graduatingInterval));
      expect(schedule.reviewCount, 3);
      expect(schedule.incorrectCount, 1);
      expect(schedule.correctCount, 2);
      expect(progress.history.map((entry) => entry.rating), [
        ReviewResult.again,
        ReviewResult.good,
      ]);
    },
  );

  test('practice does not change stored schedules', () async {
    final progress = MemoryProgressRepository();
    final controller = await controllerFor(
      progress: progress,
      ids: ['a'],
      practice: true,
    );

    expect(controller.phase, StudyPhase.learn);
    controller.beginPractice();
    expect(controller.phase, StudyPhase.practice);
    await controller.completePractice();
    expect(controller.phase, StudyPhase.recall);
    controller.submit();
    await controller.rate(ReviewResult.good);

    final schedule = await progress.getSchedule('a');
    expect(schedule!.state, CardLearningState.newCard);
    expect(schedule.reviewCount, 0);
    expect(progress.history.single.isPractice, isTrue);
  });

  test(
    'finishing learn keeps the SRS interval and moves to another card',
    () async {
      final progress = MemoryProgressRepository();
      final controller = await controllerFor(
        progress: progress,
        ids: ['a', 'b'],
      );

      expect(controller.current?.id, 'a');
      expect(controller.phase, StudyPhase.learn);
      controller.beginPractice();
      expect(await controller.completePractice(), isNull);

      expect(controller.current?.id, 'b');
      expect(controller.phase, StudyPhase.learn);

      final schedule = await progress.getSchedule('a');
      expect(schedule!.state, CardLearningState.learning);
      expect(schedule.dueAt, now.add(SrsEngine.newLearnInterval));
      expect(schedule.interval, SrsEngine.newLearnInterval);
      expect(schedule.isDueAt(now), isFalse);
      expect(progress.history, isEmpty);
    },
  );

  test('remainingToDraw counts learns and their later retrievals', () async {
    final progress = MemoryProgressRepository();
    final controller = await controllerFor(progress: progress, ids: ['a', 'b']);

    expect(controller.remainingToDraw, 4);
    controller.beginPractice();
    expect(controller.remainingToDraw, 4);
    expect(await controller.completePractice(), isNull);
    expect(controller.remainingToDraw, 3);

    controller.beginPractice();
    await controller.completePractice();
    expect(controller.remainingToDraw, 2);
    expect(controller.phase, StudyPhase.recall);

    controller.submit();
    expect(controller.remainingToDraw, 1);
    expect(await controller.rate(ReviewResult.good), isNull);
    expect(controller.remainingToDraw, 1);
  });

  test('remainingToDraw counts previous-day reviews once each', () async {
    final progress = MemoryProgressRepository();
    final controller = await controllerFor(
      progress: progress,
      ids: ['a', 'b'],
      alreadyReviewed: true,
    );

    expect(controller.remainingToDraw, 2);
    controller.submit();
    expect(controller.remainingToDraw, 1);
    expect(await controller.rate(ReviewResult.good), isNull);
    expect(controller.remainingToDraw, 1);
  });

  test('a newly learned card is retrieved later in the same sitting', () async {
    final progress = MemoryProgressRepository();
    final controller = await controllerFor(progress: progress, ids: ['a', 'b']);

    controller.beginPractice();
    await controller.completePractice();
    expect(controller.current?.id, 'b');
    expect(controller.phase, StudyPhase.learn);

    controller.beginPractice();
    await controller.completePractice();
    expect(controller.current?.id, 'a');
    expect(controller.phase, StudyPhase.recall);
    controller.submit();
    expect(await controller.rate(ReviewResult.good), isNull);

    expect(controller.current?.id, 'b');
    expect(controller.phase, StudyPhase.recall);
  });

  test('after learn the next card stays mixed, not the same kanji', () async {
    final progress = MemoryProgressRepository();
    await progress.seedIfNeeded(const ['r', 'n', 's'], now: now);
    await progress.saveSchedule(dueReview('r'));
    await progress.saveSchedule(dueReview('s'));
    final controller = ReviewController(
      progressRepository: progress,
      srsEngine: const SrsEngine(),
      cards: [testCard('r'), testCard('n'), testCard('s')],
      config: config,
      startTime: now,
      clock: () => now,
      schedules: Map<String, CardSchedule>.from(progress.schedules),
    );

    // Learned first, so both reviews separate it from its second pass.
    expect(controller.current?.id, 'n');
    expect(controller.phase, StudyPhase.learn);
    controller.beginPractice();
    await controller.completePractice();

    for (final id in ['r', 's']) {
      expect(controller.current?.id, id);
      expect(controller.phase, StudyPhase.recall);
      controller.submit();
      await controller.rate(ReviewResult.good);
    }

    expect(controller.current?.id, 'n');
    expect(controller.phase, StudyPhase.recall);
  });

  test(
    'the only new card is retrieved after learn before the sitting ends',
    () async {
      final progress = MemoryProgressRepository();
      final controller = await controllerFor(progress: progress, ids: ['a']);

      controller.beginPractice();
      expect(await controller.completePractice(), isNull);
      expect(controller.isComplete, isFalse);
      expect(controller.current?.id, 'a');
      expect(controller.phase, StudyPhase.recall);

      final learned = await progress.getSchedule('a');
      expect(learned!.state, CardLearningState.learning);
      expect(learned.isDueAt(now), isFalse);
      expect(progress.streak.current, 1);

      controller.submit();
      final summary = await controller.rate(ReviewResult.good);
      expect(summary, isNotNull);
      expect(controller.isComplete, isTrue);
      expect(progress.streak.current, 1);
    },
  );

  test(
    'later-today cards can be finished in one sitting without waiting',
    () async {
      final afternoon = DateTime(2026, 9, 2, 13);
      final evening = DateTime(2026, 9, 2, 18);
      final noon = DateTime(2026, 9, 2, 12);
      final tomorrow = DateTime(2026, 9, 3, 8);
      final progress = MemoryProgressRepository(
        schedules: {
          'now': CardSchedule(
            cardId: 'now',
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
          'afternoon': CardSchedule(
            cardId: 'afternoon',
            state: CardLearningState.review,
            reviewCount: 1,
            correctCount: 1,
            incorrectCount: 0,
            dueAt: afternoon,
            interval: SrsEngine.graduatingInterval,
            ease: 2.5,
            lastReviewedAt: now,
            consecutiveGoodCount: 1,
          ),
          'evening': CardSchedule(
            cardId: 'evening',
            state: CardLearningState.review,
            reviewCount: 1,
            correctCount: 1,
            incorrectCount: 0,
            dueAt: evening,
            interval: SrsEngine.graduatingInterval,
            ease: 2.5,
            lastReviewedAt: now,
            consecutiveGoodCount: 1,
          ),
          'short': CardSchedule(
            cardId: 'short',
            state: CardLearningState.review,
            reviewCount: 1,
            correctCount: 1,
            incorrectCount: 0,
            dueAt: noon,
            interval: const Duration(hours: 4),
            ease: 2.5,
            lastReviewedAt: now.subtract(const Duration(hours: 4)),
            consecutiveGoodCount: 1,
          ),
          'tomorrow': CardSchedule(
            cardId: 'tomorrow',
            state: CardLearningState.review,
            reviewCount: 1,
            correctCount: 1,
            incorrectCount: 0,
            dueAt: tomorrow,
            interval: const Duration(days: 1),
            ease: 2.5,
            lastReviewedAt: now,
            consecutiveGoodCount: 1,
          ),
        },
      );
      const selector = DueCardSelector();
      final all = [
        testCard('now'),
        testCard('afternoon'),
        testCard('evening'),
        testCard('short'),
        testCard('tomorrow'),
      ];
      final selected = selector.select(
        cards: all,
        schedules: progress.schedules,
        now: now,
        limit: 25,
        maxNewCards: 0,
      );
      expect(selected.map((card) => card.id).toSet(), {
        'now',
        'afternoon',
        'evening',
        'short',
      });
      expect(selected.map((card) => card.id), isNot(contains('tomorrow')));

      final controller = ReviewController(
        progressRepository: progress,
        srsEngine: const SrsEngine(),
        cards: selected,
        config: const ReviewSessionConfig(
          duration: Duration(minutes: 5),
          maxCards: 25,
        ),
        startTime: now,
        clock: () => now,
        schedules: Map<String, CardSchedule>.from(progress.schedules),
      );

      while (!controller.isComplete) {
        expect(controller.current?.id, isNot('tomorrow'));
        controller.submit();
        await controller.rate(ReviewResult.good);
      }

      expect(controller.summary, isNotNull);
      expect(progress.schedules['tomorrow']!.dueAt, tomorrow);
      for (final id in ['now', 'afternoon', 'evening', 'short']) {
        final schedule = progress.schedules[id]!;
        expect(schedule.isDueAt(now), isFalse);
        expect(selector.isAvailableToday(schedule, now), isFalse);
        expect(schedule.dueAt.isBefore(DateTime(2026, 9, 3)), isFalse);
      }
    },
  );

  test(
    '0 reviews and 5 new do not complete until every new kanji is learned',
    () async {
      final progress = MemoryProgressRepository();
      final ids = ['n1', 'n2', 'n3', 'n4', 'n5'];
      final controller = ReviewController(
        progressRepository: progress,
        srsEngine: const SrsEngine(),
        cards: ids.map(testCard).toList(),
        config: const ReviewSessionConfig(
          duration: Duration(minutes: 5),
          maxCards: 25,
        ),
        startTime: now,
        clock: () => now,
        schedules: {for (final id in ids) id: CardSchedule.fresh(id, now)},
      );

      var learned = 0;
      SessionSummary? summary;
      while (!controller.isComplete) {
        expect(summary, isNull);
        if (controller.phase == StudyPhase.learn) {
          controller.beginPractice();
          summary = await controller.completePractice();
          learned++;
          if (learned < 5) {
            expect(summary, isNull);
            expect(controller.isComplete, isFalse);
          }
        } else {
          expect(controller.phase, StudyPhase.recall);
          controller.submit();
          summary = await controller.rate(ReviewResult.good);
        }
      }

      expect(learned, 5);
      expect(summary, isNotNull);
      expect(progress.dailyNewKanji.count, 5);
      for (final id in ids) {
        expect(progress.schedules[id]!.state, isNot(CardLearningState.newCard));
      }
    },
  );

  test(
    '1 review and 5 new learn every new kanji before the last review',
    () async {
      final progress = MemoryProgressRepository();
      final newIds = ['n1', 'n2', 'n3', 'n4', 'n5'];
      await progress.seedIfNeeded(['r1', ...newIds], now: now);
      await progress.saveSchedule(dueReview('r1'));
      const selector = DueCardSelector();
      final selected = selector.select(
        cards: [testCard('r1'), ...newIds.map(testCard)],
        schedules: progress.schedules,
        now: now,
        limit: 25,
        maxNewCards: 5,
      );
      expect(selected.last.id, 'r1');

      final controller = ReviewController(
        progressRepository: progress,
        srsEngine: const SrsEngine(),
        cards: selected,
        config: const ReviewSessionConfig(
          duration: Duration(minutes: 5),
          maxCards: 25,
        ),
        startTime: now,
        clock: () => now,
        schedules: Map<String, CardSchedule>.from(progress.schedules),
      );

      var learned = 0;
      final events = <String>[];
      while (!controller.isComplete) {
        final id = controller.current!.id;
        if (controller.phase == StudyPhase.learn) {
          controller.beginPractice();
          expect(await controller.completePractice(), isNull);
          learned++;
          events.add('learn:$id');
        } else {
          controller.submit();
          await controller.rate(ReviewResult.good);
          events.add('review:$id');
        }
      }

      expect(learned, 5);
      expect(events.where((event) => event.startsWith('learn:')).length, 5);
      final lastReview = events.lastIndexWhere((event) => event == 'review:r1');
      final lastLearn = events.lastIndexWhere(
        (event) => event.startsWith('learn:'),
      );
      expect(lastLearn, lessThan(lastReview));
      expect(controller.summary, isNotNull);
    },
  );

  test('introduced SRS state survives a new controller instance', () async {
    final progress = MemoryProgressRepository();
    final first = await controllerFor(progress: progress, ids: ['a', 'b']);
    first.beginPractice();
    await first.completePractice();

    final later = now.add(SrsEngine.newLearnInterval);
    final restarted = ReviewController(
      progressRepository: progress,
      srsEngine: const SrsEngine(),
      cards: [testCard('a')],
      config: config,
      startTime: later,
      clock: () => later,
      schedules: Map<String, CardSchedule>.from(progress.schedules),
    );

    expect(restarted.phase, StudyPhase.recall);
    expect(restarted.current?.id, 'a');
    final schedule = await progress.getSchedule('a');
    expect(schedule!.state, CardLearningState.learning);
    expect(schedule.dueAt, now.add(SrsEngine.newLearnInterval));
  });

  test(
    'a sitting open across the study-day boundary stays on that day',
    () async {
      final progress = MemoryProgressRepository();
      final started = DateTime(2026, 9, 2, 3, 50);
      var current = started;
      final tomorrowCard = testCard('c');
      await progress.saveSchedule(
        CardSchedule(
          cardId: 'a',
          state: CardLearningState.learning,
          reviewCount: 0,
          correctCount: 0,
          incorrectCount: 0,
          dueAt: started,
          interval: SrsEngine.newLearnInterval,
          ease: 2.5,
        ),
      );
      await progress.saveSchedule(
        CardSchedule(
          cardId: 'b',
          state: CardLearningState.learning,
          reviewCount: 0,
          correctCount: 0,
          incorrectCount: 0,
          dueAt: started,
          interval: SrsEngine.newLearnInterval,
          ease: 2.5,
        ),
      );
      await progress.saveSchedule(
        CardSchedule(
          cardId: 'c',
          state: CardLearningState.review,
          reviewCount: 2,
          correctCount: 2,
          incorrectCount: 0,
          dueAt: DateTime(2026, 9, 2, 4, 5),
          interval: const Duration(days: 1),
          ease: 2.5,
          lastReviewedAt: started.subtract(const Duration(days: 1)),
          consecutiveGoodCount: 2,
        ),
      );
      await progress.saveDailyReviewTime(
        DailyReviewTime(
          date: DateTime(2026, 9, 1),
          duration: const Duration(minutes: 4),
        ),
      );
      await progress.saveDailySessionPlan(
        DailySessionPlan(
          studyDate: DateTime(2026, 9, 1),
          budgetMinutes: 5,
          newKanjiPerDay: 5,
          cardIds: const ['a', 'b'],
        ),
      );
      final workload = DailyWorkloadService(
        kanjiRepository: FakeKanjiRepository([
          testCard('a'),
          testCard('b'),
          tomorrowCard,
        ]),
        progressRepository: progress,
      );
      final controller = ReviewController(
        progressRepository: progress,
        srsEngine: const SrsEngine(),
        cards: [testCard('a'), testCard('b')],
        config: config,
        startTime: started,
        clock: () => current,
        schedules: Map<String, CardSchedule>.from(progress.schedules),
        workloadService: workload,
      );
      await controller.hydrate();

      controller.submit();
      expect(await controller.rate(ReviewResult.good), isNull);
      expect(controller.current?.id, 'b');

      current = DateTime(2026, 9, 2, 4, 10);
      final during = await workload.read(now: current);
      expect(during.sessionCards.map((card) => card.id), ['b']);
      expect(
        (await progress.getDailySessionPlan()).studyDate,
        DateTime(2026, 9, 1),
      );

      controller.submit();
      final summary = await controller.rate(ReviewResult.good);
      expect(summary, isNotNull);
      expect(controller.isComplete, isTrue);
      expect(
        controller.session.queued.map((card) => card.id),
        isNot(contains('a')),
      );
      expect(
        controller.session.queued.map((card) => card.id),
        isNot(contains('c')),
      );

      expect(progress.streak.lastStudyDate, DateTime(2026, 9, 1));
      expect(progress.streak.current, 1);
      final savedTime = await progress.getDailyReviewTime();
      expect(savedTime.date, DateTime(2026, 9, 1));
      expect(savedTime.duration, greaterThan(const Duration(minutes: 4)));
      final finished = await progress.getDailySessionPlan();
      expect(finished.studyDate, DateTime(2026, 9, 1));
      expect(finished.completed, isTrue);
      expect((await progress.getSchedule('b'))!.lastReviewedAt, current);

      controller.dispose();
      await workload.read(now: current);
      final nextDay = await progress.getDailySessionPlan();
      expect(nextDay.studyDate, DateTime(2026, 9, 2));
      expect(nextDay.completed, isFalse);
    },
  );

  test('leaving an unfinished sitting lets the next day start', () async {
    final progress = MemoryProgressRepository();
    final started = DateTime(2026, 9, 2, 3, 40);
    var current = started;
    await progress.saveSchedule(
      CardSchedule(
        cardId: 'a',
        state: CardLearningState.review,
        reviewCount: 1,
        correctCount: 1,
        incorrectCount: 0,
        dueAt: started,
        interval: const Duration(days: 1),
        ease: 2.5,
        lastReviewedAt: started.subtract(const Duration(days: 2)),
        consecutiveGoodCount: 1,
      ),
    );
    await progress.saveSchedule(
      CardSchedule(
        cardId: 'b',
        state: CardLearningState.review,
        reviewCount: 1,
        correctCount: 1,
        incorrectCount: 0,
        dueAt: started,
        interval: const Duration(days: 1),
        ease: 2.5,
        lastReviewedAt: started.subtract(const Duration(days: 2)),
        consecutiveGoodCount: 1,
      ),
    );
    await progress.saveDailySessionPlan(
      DailySessionPlan(
        studyDate: DateTime(2026, 9, 1),
        budgetMinutes: 5,
        newKanjiPerDay: 5,
        cardIds: const ['a', 'b'],
      ),
    );
    final workload = DailyWorkloadService(
      kanjiRepository: FakeKanjiRepository([testCard('a'), testCard('b')]),
      progressRepository: progress,
    );
    final controller = ReviewController(
      progressRepository: progress,
      srsEngine: const SrsEngine(),
      cards: [testCard('a'), testCard('b')],
      config: config,
      startTime: started,
      clock: () => current,
      schedules: Map<String, CardSchedule>.from(progress.schedules),
    );
    await controller.hydrate();
    current = DateTime(2026, 9, 2, 4, 15);
    controller.submit();
    expect(await controller.rate(ReviewResult.good), isNull);
    expect(controller.current?.id, 'b');
    expect(progress.streak.lastStudyDate, DateTime(2026, 9, 1));

    await workload.read(now: current);
    expect(
      (await progress.getDailySessionPlan()).studyDate,
      DateTime(2026, 9, 1),
    );
    expect((await progress.getDailySessionPlan()).completed, isFalse);

    controller.dispose();
    await workload.read(now: current);
    final nextDay = await progress.getDailySessionPlan();
    expect(nextDay.studyDate, DateTime(2026, 9, 2));
    expect(nextDay.completed, isFalse);
  });

  test(
    'a kanji learned after the boundary still counts for that sitting',
    () async {
      final progress = MemoryProgressRepository();
      final started = DateTime(2026, 9, 2, 3, 50);
      final controller = ReviewController(
        progressRepository: progress,
        srsEngine: const SrsEngine(),
        cards: [testCard('a')],
        config: config,
        startTime: started,
        clock: () => DateTime(2026, 9, 2, 4, 12),
        schedules: Map<String, CardSchedule>.from(progress.schedules),
      );

      expect(controller.phase, StudyPhase.learn);
      controller.beginPractice();
      expect(await controller.completePractice(), isNull);
      expect(controller.isComplete, isFalse);
      expect(controller.current?.id, 'a');
      expect(controller.phase, StudyPhase.recall);
      expect(progress.dailyNewKanji.date, DateTime(2026, 9, 1));
      expect(progress.dailyNewKanji.count, 1);
      expect(progress.streak.lastStudyDate, DateTime(2026, 9, 1));
    },
  );
}
