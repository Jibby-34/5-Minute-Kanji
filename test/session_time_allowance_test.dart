import 'dart:math' as math;

import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/daily_session_plan.dart';
import 'package:fiveminutekanji/core/models/progress.dart';
import 'package:fiveminutekanji/core/models/review.dart';
import 'package:fiveminutekanji/core/models/review_duration.dart';
import 'package:fiveminutekanji/core/models/study_phase.dart';
import 'package:fiveminutekanji/features/review/review_controller.dart';
import 'package:fiveminutekanji/services/card_time_estimator.dart';
import 'package:fiveminutekanji/services/daily_workload.dart';
import 'package:fiveminutekanji/services/srs_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  final start = DateTime(2026, 9, 2, 8);
  const goal = 300;

  /// Plans a five-minute day with plenty of reviews and studies all of it.
  ///
  /// [pace] scales how long each card takes against its default estimate.
  /// With [reopenAfter], the sitting is left and reopened after that many
  /// cards.
  Future<({int planned, int studied})> study({
    required int news,
    required double pace,
    int? reopenAfter,
  }) async {
    final reviews = [for (var i = 0; i < 60; i++) 'r$i'];
    final fresh = [for (var i = 0; i < news; i++) 'n$i'];
    final progress = MemoryProgressRepository(
      settings: AppSettings(dailyStudyMinutes: 5, newKanjiPerDay: news),
      schedules: {
        for (final id in reviews)
          id: CardSchedule(
            cardId: id,
            state: CardLearningState.review,
            reviewCount: 4,
            correctCount: 4,
            incorrectCount: 0,
            dueAt: start,
            interval: const Duration(days: 7),
            ease: 2.5,
            lastReviewedAt: start.subtract(const Duration(days: 7)),
            consecutiveGoodCount: 4,
          ),
      },
    );
    final workload = DailyWorkloadService(
      kanjiRepository: FakeKanjiRepository(
        [...reviews, ...fresh].map(testCard).toList(),
      ),
      progressRepository: progress,
    );
    var now = start;
    final plan = await workload.read(now: now);
    var cards = plan.sessionCards;
    var studied = 0;

    for (final stopAfter in [?reopenAfter, null]) {
      final controller = ReviewController(
        progressRepository: progress,
        srsEngine: const SrsEngine(),
        cards: cards,
        config: const ReviewSessionConfig(duration: Duration(minutes: 5)),
        startTime: now,
        clock: () => now,
        workloadService: workload,
      );
      await controller.hydrate();
      for (var n = 0; !controller.isComplete && n != stopAfter; n++) {
        final learning = controller.phase == StudyPhase.learn;
        final seconds =
            const CardTimeEstimator()
                .estimate(
                  progress.schedules[controller.current!.id],
                  isNew: learning,
                )
                .inSeconds *
            pace;
        now = now.add(Duration(seconds: seconds.round()));
        studied += seconds.round();
        if (learning) {
          controller.beginPractice();
          await controller.completePractice();
        } else {
          controller.submit();
          await controller.rate(ReviewResult.good);
        }
      }
      if (!controller.isComplete) {
        await controller.checkpointReviewTime();
        controller.dispose();
        cards = (await workload.read(now: now)).sessionCards;
      }
    }
    return (planned: plan.allocation.totalSeconds, studied: studied);
  }

  for (final news in [1, 2, 4]) {
    for (final pace in [0.7, 0.9, 1.0, 1.1]) {
      test('$news new at pace $pace keeps the time the plan allowed', () async {
        final result = await study(news: news, pace: pace);
        expect(result.planned, greaterThan(goal));
        // Within about one card of the plan, and never past its limit by more.
        expect(result.studied, greaterThan(result.planned - 30));
        expect(result.studied, lessThanOrEqualTo(goal + 45 + 18));
      });
    }
  }

  test('reviews alone still aim for the goal itself', () async {
    for (final pace in [0.7, 1.0]) {
      final result = await study(news: 0, pace: pace);
      expect(result.planned, lessThanOrEqualTo(goal));
      expect(result.studied, lessThanOrEqualTo(goal + 18));
    }
  });

  test('reopening after the new kanji are learned keeps the time', () async {
    final whole = await study(news: 1, pace: 0.8);
    final reopened = await study(news: 1, pace: 0.8, reopenAfter: 13);
    expect((whole.studied - reopened.studied).abs(), lessThanOrEqualTo(30));
    expect(reopened.studied, greaterThan(goal));
  });

  /// Studies a sitting of many short cards: 2 new kanji, plenty of due
  /// reviews, and a learner whose saved pace is [savedPace] seconds a review.
  /// Card times vary, so the queue is trimmed and refilled again and again.
  Future<int> studyShortCards(
    int seed, {
    int minutes = 5,
    int savedPace = 8,
  }) async {
    final random = math.Random(seed);
    PaceStats pace(int seconds) => PaceStats(ewmaMs: seconds * 1000, count: 50);
    final reviews = [for (var i = 0; i < 30 * minutes; i++) 'r$i'];
    final progress = MemoryProgressRepository(
      settings: AppSettings(dailyStudyMinutes: minutes, newKanjiPerDay: 2),
      reviewDurations: ReviewDurationModel(
        global: pace(savedPace),
        newCards: pace(savedPace * 3 ~/ 2),
        young: pace(savedPace),
        mature: pace(savedPace),
      ),
      schedules: {
        for (final (i, id) in reviews.indexed)
          id: CardSchedule(
            cardId: id,
            state: CardLearningState.review,
            reviewCount: 4,
            correctCount: 4,
            incorrectCount: 0,
            dueAt: start,
            interval: Duration(days: 5 + i % 40),
            ease: 2.5,
            lastReviewedAt: start.subtract(Duration(days: 5 + i % 40)),
            consecutiveGoodCount: 4,
          ),
      },
    );
    final workload = DailyWorkloadService(
      kanjiRepository: FakeKanjiRepository(
        [...reviews, 'n0', 'n1'].map(testCard).toList(),
      ),
      progressRepository: progress,
    );
    var now = start;
    final controller = ReviewController(
      progressRepository: progress,
      srsEngine: const SrsEngine(),
      cards: (await workload.read(now: now)).sessionCards,
      config: ReviewSessionConfig(duration: Duration(minutes: minutes)),
      startTime: now,
      clock: () => now,
      workloadService: workload,
    );
    await controller.hydrate();
    while (!controller.isComplete) {
      final learning = controller.phase == StudyPhase.learn;
      // 5 to 19 seconds a review, 12 on average.
      final seconds = 5 + random.nextInt(15) + (learning ? 5 : 0);
      now = now.add(Duration(seconds: seconds));
      if (learning) {
        controller.beginPractice();
        await controller.completePractice();
      } else {
        controller.submit();
        await controller.rate(ReviewResult.good);
      }
    }
    return now.difference(start).inSeconds;
  }

  test('many short cards do not run the sitting past its limit', () async {
    for (var seed = 0; seed < 8; seed++) {
      // The goal, the allowance for new kanji, and one card.
      expect(
        await studyShortCards(seed),
        lessThanOrEqualTo(goal + 45 + 19),
        reason: 'seed $seed',
      );
    }
  });

  for (final savedPace in [8, 12, 16]) {
    test('a 15-minute sitting is studied to its goal when the saved pace is '
        '$savedPace seconds', () async {
      const longGoal = 15 * 60;
      for (var seed = 0; seed < 2; seed++) {
        final studied = await studyShortCards(
          seed,
          minutes: 15,
          savedPace: savedPace,
        );
        expect(studied, greaterThanOrEqualTo(longGoal - 30));
        expect(studied, lessThanOrEqualTo(longGoal + 45 + 19));
      }
    });
  }

  test('the allowance is saved with the plan', () {
    final plan = DailySessionPlan(studyDate: start, extensionSeconds: 45);
    expect(DailySessionPlan.fromJson(plan.toJson()).extensionSeconds, 45);
    expect(plan.copyWith(completed: true).extensionSeconds, 45);
    expect(DailySessionPlan.fromJson(const {}).extensionSeconds, isNull);
  });
}
