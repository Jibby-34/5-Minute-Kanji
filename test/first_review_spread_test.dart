import 'package:flutter_test/flutter_test.dart';

import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/daily_goal.dart';
import 'package:fiveminutekanji/core/models/placement.dart';
import 'package:fiveminutekanji/core/models/progress.dart';
import 'package:fiveminutekanji/core/models/review.dart';
import 'package:fiveminutekanji/features/settings/settings_controller.dart';
import 'package:fiveminutekanji/services/first_review_spread.dart';
import 'package:fiveminutekanji/services/fsrs_memory.dart';
import 'package:fiveminutekanji/services/mark_as_known.dart';
import 'package:fiveminutekanji/services/onboarding_service.dart';
import 'package:fiveminutekanji/services/srs_engine.dart';

import 'support/fakes.dart';

void main() {
  const engine = SrsEngine();
  final now = DateTime.now();

  /// Reviews due per day after the mark.
  Map<int, int> perDay(Iterable<CardSchedule> schedules) {
    final counts = <int, int>{};
    for (final schedule in schedules) {
      final day = schedule.interval.inDays;
      counts[day] = (counts[day] ?? 0) + 1;
    }
    return counts;
  }

  /// 13 seconds is the default time for a review 21 or more days out, and 18
  /// for an earlier one.
  int seconds(int day, int count) => count * (day >= 21 ? 13 : 18);

  Future<MemoryProgressRepository> marked(int count, {int minutes = 5}) async {
    final cards = [
      for (var i = 0; i < count; i++) testCard('k$i', difficulty: 1 + i % 100),
    ];
    final progress = MemoryProgressRepository(
      settings: AppSettings(dailyStudyMinutes: minutes),
    );
    await progress.savePlacement(
      const PlacementProgress(completed: true, estimatedDifficulty: 40),
    );
    await MarkAsKnownService(
      progressRepository: progress,
      srsEngine: engine,
      kanjiRepository: FakeKanjiRepository(cards),
    ).markKanjiAsKnownAll(cards.map((card) => card.id), now: now);
    return progress;
  }

  group('FirstReviewSpread', () {
    test('keeps every preferred day while there is room', () {
      final preferred = {'a': 14, 'b': 14, 'c': 30};
      final spread = FirstReviewSpread(dailyGoal: const Duration(minutes: 5));
      expect(spread.assign(preferred), preferred);
    });

    test('a full day passes kanji on, hardest first', () {
      // 120 seconds a day holds six reviews of 18 seconds.
      final spread = FirstReviewSpread(dailyGoal: const Duration(minutes: 5));
      final days = spread.assign({
        for (var i = 0; i < 6; i++) 'hard$i': 10,
        'easy': 11,
        'late': 10,
      });
      expect(days['hard0'], 10);
      expect(days['hard5'], 10);
      expect(days['late'], 11);
      expect(days['easy'], 11);
    });

    test('reserved reviews take up room', () {
      final spread = FirstReviewSpread(dailyGoal: const Duration(minutes: 5));
      for (var i = 0; i < 6; i++) {
        spread.reserve(10);
      }
      expect(spread.assign({'a': 10}), {'a': 11});
    });

    test('more kanji than the horizon holds are still all placed', () {
      final spread = FirstReviewSpread(dailyGoal: const Duration(seconds: 1));
      final days = spread.assign({for (var i = 0; i < 1000; i++) 'k$i': 7});
      expect(days.length, 1000);
      expect(
        days.values.every((d) => d >= 7 && d <= firstReviewHorizonDays),
        isTrue,
      );
      final counts = <int, int>{};
      for (final day in days.values) {
        counts[day] = (counts[day] ?? 0) + 1;
      }
      // 1000 kanji over 359 days.
      expect(counts.values.every((count) => count <= 4), isTrue);
    });
  });

  test('a large batch never takes more than its share of any day', () async {
    for (final minutes in [5, 10, 20]) {
      final progress = await marked(900, minutes: minutes);
      expect(progress.schedules.length, 900);
      perDay(progress.schedules.values).forEach((day, count) {
        expect(
          seconds(day, count),
          lessThanOrEqualTo(minutes * 60 * firstReviewGoalShare),
          reason: 'day $day at $minutes minutes',
        );
      });
    }
  });

  test('waiting longer does not make the memory look stronger', () async {
    final alone = await marked(1);
    final crowded = await marked(900);
    final moved = crowded.schedules.values.where(
      (schedule) => schedule.interval.inDays > schedule.stability! + 1,
    );
    expect(moved, isNotEmpty);
    // Never above the longest interval the estimate itself allows.
    expect(
      crowded.schedules.values.every((schedule) => schedule.stability! <= 90),
      isTrue,
    );
    final single = alone.schedules.values.single;
    expect(single.stability, single.interval.inDays);

    final late = moved.first;
    // Elapsed time runs from the mark, so recall is under 90% by the review.
    expect(FsrsMemory.retrievabilityOf(late, late.dueAt), lessThan(0.9));
    expect(FsrsMemory.retrievabilityOf(late, now), closeTo(1, 1e-6));
    final next = engine.schedule(
      current: late,
      result: ReviewResult.good,
      now: late.dueAt,
    );
    expect(next.stability, greaterThan(late.stability!));
  });

  test('choosing the daily goal spreads what placement marked', () async {
    final progress = await marked(600);
    final before = Map.of(progress.schedules);
    await OnboardingService(
      progressRepository: progress,
    ).selectDailyGoal(const DailyGoal(20));

    final expected = await marked(600, minutes: 20);
    for (final schedule in progress.schedules.values) {
      expect(schedule.dueAt, expected.schedules[schedule.cardId]!.dueAt);
      expect(schedule.interval, expected.schedules[schedule.cardId]!.interval);
      expect(schedule.stability, before[schedule.cardId]!.stability);
    }
  });

  test('a new goal in Settings moves only untouched future reviews', () async {
    final progress = await marked(600, minutes: 20);
    CardSchedule known(String id, int dueIn, {bool imported = false}) {
      return CardSchedule.fresh(id, now).copyWith(
        state: CardLearningState.review,
        interval: const Duration(days: 30),
        dueAt: now.add(Duration(days: dueIn)),
        introducedAsKnown: true,
        imported: imported,
        stability: 30,
        difficulty: 5,
      );
    }

    final kept = [
      known('overdue', -3),
      known('today', 0),
      known('imported', 12, imported: true),
      known('reviewed', 12).copyWith(reviewCount: 1, lastReviewedAt: now),
    ];
    await progress.saveSchedules(kept);

    final settings = SettingsController(progressRepository: progress);
    await settings.load();
    await settings.setDailyStudyMinutes(5);

    for (final schedule in kept) {
      expect(progress.schedules[schedule.cardId]!.dueAt, schedule.dueAt);
    }
    final placed = progress.schedules.values.where(
      (schedule) => schedule.cardId.startsWith('k'),
    );
    perDay(placed).forEach((day, count) {
      expect(
        seconds(day, count),
        lessThanOrEqualTo(300 * firstReviewGoalShare),
      );
    });

    // Going back gives back the earlier dates.
    await settings.setDailyStudyMinutes(20);
    final latest = placed
        .map((schedule) => schedule.interval.inDays)
        .reduce((a, b) => a > b ? a : b);
    expect(latest, lessThan(60));
  });

  test('an older save keeps its memory estimate when it moves', () async {
    final progress = MemoryProgressRepository();
    await progress.saveSchedules([
      for (var i = 0; i < 30; i++)
        CardSchedule.fresh('old$i', now).copyWith(
          state: CardLearningState.review,
          interval: const Duration(days: 20),
          dueAt: now.add(const Duration(days: 20)),
        ),
    ]);
    await FirstReviewSpreadService(progressRepository: progress).respread();
    final all = progress.schedules.values;
    expect(all.any((schedule) => schedule.interval.inDays > 20), isTrue);
    for (final schedule in all) {
      expect(FsrsMemory.memoryOf(schedule)!.stability, 20);
    }
  });
}
