import 'package:flutter_test/flutter_test.dart';
import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/daily_goal.dart';
import 'package:fiveminutekanji/core/models/daily_session_plan.dart';
import 'package:fiveminutekanji/core/models/progress.dart';
import 'package:fiveminutekanji/features/settings/settings_controller.dart';
import 'package:fiveminutekanji/services/daily_workload.dart';
import 'package:fiveminutekanji/services/new_card_target.dart';

import 'support/fakes.dart';

void main() {
  final now = DateTime(2026, 9, 2, 8);

  CardSchedule review(String id, {required DateTime dueAt}) {
    return CardSchedule(
      cardId: id,
      state: CardLearningState.review,
      reviewCount: 3,
      correctCount: 3,
      incorrectCount: 0,
      dueAt: dueAt,
      interval: const Duration(days: 30),
      ease: 2.5,
      lastReviewedAt: dueAt.subtract(const Duration(days: 30)),
      consecutiveGoodCount: 3,
    );
  }

  CardSchedule overdue(String id) =>
      review(id, dueAt: now.subtract(const Duration(days: 2)));

  CardSchedule learning(String id) {
    return CardSchedule(
      cardId: id,
      state: CardLearningState.learning,
      reviewCount: 1,
      correctCount: 0,
      incorrectCount: 1,
      dueAt: now.subtract(const Duration(days: 1)),
      interval: const Duration(days: 1),
      ease: 2.5,
      lastReviewedAt: now.subtract(const Duration(days: 2)),
      learningStep: 1,
      relearning: true,
    );
  }

  final fresh = [for (var i = 0; i < 30; i++) testCard('new$i')];

  /// Thirty unlearned kanji plus [schedules], with the suggested count for
  /// [minutes] fixed in Settings.
  (DailyWorkloadService, MemoryProgressRepository) build({
    required int minutes,
    Map<String, CardSchedule> schedules = const {},
  }) {
    final progress = MemoryProgressRepository(
      settings: AppSettings(
        dailyStudyMinutes: minutes,
        newKanjiPerDay: DailyGoal.newKanjiFor(minutes),
      ),
      schedules: Map.of(schedules),
      dailyNewKanji: DailyNewKanjiProgress(date: DateTime(2026, 9, 1)),
    );
    final service = DailyWorkloadService(
      kanjiRepository: FakeKanjiRepository([
        for (final id in schedules.keys) testCard(id),
        ...fresh,
      ]),
      progressRepository: progress,
    );
    return (service, progress);
  }

  Map<String, CardSchedule> backlog(int count) => {
    for (var i = 0; i < count; i++) 'old$i': overdue('old$i'),
  };

  group('base target', () {
    for (final entry in {5: 3, 10: 5, 15: 7, 20: 10}.entries) {
      test('${entry.key} minutes plans ${entry.value} new kanji', () async {
        final (service, _) = build(minutes: entry.key);
        final workload = await service.read(now: now);

        expect(workload.newRemainingToday, entry.value);
        expect(workload.allocation.newCards, entry.value);
      });
    }

    test('other study times are interpolated', () {
      expect([3, 7, 12, 18, 30].map(DailyGoal.newKanjiFor), [2, 4, 6, 9, 16]);
    });

    test(
      'a count chosen in Settings is the base until the time changes',
      () async {
        final progress = MemoryProgressRepository();
        final settings = SettingsController(progressRepository: progress);
        await settings.load();

        await settings.setNewKanjiPerDay(12);
        expect(progress.settings.newKanjiPerDay, 12);

        await settings.setDailyStudyMinutes(10);
        expect(progress.settings.customNewKanjiPerDay, 5);
        expect(progress.settings.autoNewKanji, isFalse);
      },
    );

    test('older saves keep a chosen count and update an automatic one', () {
      AppSettings read(int count, int minutes) => AppSettings.fromJson({
        'newKanjiPerDay': count,
        'dailyStudyMinutes': minutes,
      });

      // The old default, and what onboarding used to derive.
      expect(read(5, 5).newKanjiPerDay, 3);
      expect(read(4, 5).newKanjiPerDay, 3);
      expect(read(8, 10).newKanjiPerDay, 5);
      // Anything else was chosen on the slider.
      expect(read(12, 5).newKanjiPerDay, 12);
      expect(read(0, 10).newKanjiPerDay, 0);

      final saved = AppSettings.fromJson(
        const AppSettings(newKanjiPerDay: 5).toJson(),
      );
      expect(saved.customNewKanjiPerDay, 5);
    });
  });

  group('overdue backlog', () {
    test('the target steps down as overdue time grows', () {
      const policy = NewCardTargetPolicy();
      const goal = Duration(minutes: 10);
      final targets = [
        for (var seconds = 0; seconds <= 1200; seconds += 30)
          policy.target(
            base: 10,
            overdue: Duration(seconds: seconds),
            dailyGoal: goal,
          ),
      ];

      expect(targets.first, 10);
      expect(targets.last, 0);
      for (var i = 1; i < targets.length; i++) {
        expect(targets[i], lessThanOrEqualTo(targets[i - 1]));
        expect(targets[i - 1] - targets[i], lessThanOrEqualTo(1));
      }
      // A quarter of the goal is still healthy.
      expect(
        policy.target(
          base: 10,
          overdue: const Duration(seconds: 150),
          dailyGoal: goal,
        ),
        10,
      );
    });

    test('planned new kanji shrink to the guaranteed few', () async {
      Future<int> plannedWith(int count) async {
        final (service, _) = build(minutes: 10, schedules: backlog(count));
        return (await service.read(now: now)).allocation.newCards;
      }

      final none = await plannedWith(0);
      final moderate = await plannedWith(30);
      final severe = await plannedWith(100);

      expect(none, 5);
      expect(moderate, inExclusiveRange(0, 5));
      expect(severe, 1);
    });

    test('many reviews due today do not count against the target', () async {
      final (service, _) = build(
        minutes: 5,
        schedules: {
          for (var i = 0; i < 100; i++)
            'today$i': review('today$i', dueAt: now),
        },
      );

      expect((await service.read(now: now)).newRemainingToday, 3);
    });

    test('learning cards stay in the sitting with no new kanji', () async {
      final (service, _) = build(
        minutes: 5,
        schedules: {...backlog(80), 'lapsed': learning('lapsed')},
      );

      final workload = await service.read(now: now);

      expect(workload.newRemainingToday, 0);
      expect(workload.sessionCards.map((card) => card.id), contains('lapsed'));
    });

    test('planning does not touch any schedule', () async {
      final (service, progress) = build(minutes: 5, schedules: backlog(20));
      Map<String, Object?> snapshot() => {
        for (final entry in progress.schedules.entries)
          entry.key: entry.value.toJson(),
      };
      final before = snapshot();

      await service.read(now: now);
      await service.eligibleByPriority(now: now);

      expect(snapshot(), before);
    });

    test('the target holds for the day and recovers the next', () async {
      final (service, progress) = build(minutes: 5, schedules: backlog(80));
      final first = await service.read(now: now);
      expect(first.newRemainingToday, 0);
      expect(progress.dailySessionPlan.newCardTarget, 0);

      // The backlog is cleared part way through the day.
      for (final id in progress.schedules.keys.toList()) {
        progress.schedules[id] = review(
          id,
          dueAt: now.add(const Duration(days: 9)),
        );
      }
      final later = await service.read(now: now.add(const Duration(hours: 2)));
      expect(later.newRemainingToday, 0);
      final eligible = await service.eligibleByPriority(now: now);
      expect(eligible.where((card) => card.id.startsWith('new')), isEmpty);

      final tomorrow = await service.read(
        now: now.add(const Duration(days: 1)),
      );
      expect(tomorrow.newRemainingToday, 3);
    });

    test('the saved target survives a round trip', () {
      final plan = DailySessionPlan(studyDate: now, newCardTarget: 2);

      expect(DailySessionPlan.fromJson(plan.toJson()).newCardTarget, 2);
      expect(plan.copyWith(completed: true).newCardTarget, 2);
    });
  });
}
