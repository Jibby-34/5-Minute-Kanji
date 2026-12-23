@Timeout(Duration(minutes: 5))
library;

import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/daily_session_plan.dart';
import 'package:fiveminutekanji/core/models/progress.dart';
import 'package:fiveminutekanji/core/models/study_day_type.dart';
import 'package:fiveminutekanji/features/import/importers/anki/anki_scheduler.dart';
import 'package:fiveminutekanji/services/clock_repair.dart';
import 'package:fiveminutekanji/services/daily_workload.dart';
import 'package:fiveminutekanji/services/first_review_spread.dart';
import 'package:fiveminutekanji/services/mark_as_known.dart';
import 'package:fiveminutekanji/services/new_card_target.dart';
import 'package:fiveminutekanji/services/srs_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/learner_simulation.dart';

/// Different people, the same promises: new kanji never stop for long, and a
/// sitting stays near the daily goal.
void main() {
  void expectSteady(LearnerSimulation learner, {required int minutes}) {
    printOnFailure(learner.report('learner'));
    expect(learner.longestDrySpell, lessThanOrEqualTo(5));
    // A miss-heavy day may run over, but never without limit.
    expect(learner.longestSittingMinutes, lessThanOrEqualTo(minutes * 3 + 1));
    expect(learner.averageSittingMinutes, lessThanOrEqualTo(minutes * 1.3));
    expect(learner.emptyDays, 0);
  }

  group('learners over months', () {
    test('a large placement on a short goal', () async {
      final learner = LearnerSimulation(minutes: 3, catalogSize: 1200);
      await learner.place(1000);
      await learner.run(0, 75);
      expectSteady(learner, minutes: 3);
    });

    test('a placement the learner mostly did not know', () async {
      final learner = LearnerSimulation(catalogSize: 1200);
      await learner.place(1000, bluff: 0.9);
      await learner.run(0, 60);
      expectSteady(learner, minutes: 5);
    });

    test('weekends only, after a large placement', () async {
      final learner = LearnerSimulation(catalogSize: 1200);
      await learner.place(1000);
      await learner.run(0, 210, when: (day) => day % 7 > 4);
      expectSteady(learner, minutes: 5);
    });

    test('back after a year away', () async {
      final learner = LearnerSimulation(catalogSize: 1200);
      await learner.place(600);
      await learner.run(0, 30);
      learner.days.clear();
      await learner.run(395, 455);
      expectSteady(learner, minutes: 5);
      expect(learner.days.last.backlog, lessThan(learner.largestBacklog));
    });

    test('a very slow writer on the shortest goal', () async {
      final learner = LearnerSimulation(minutes: 3, pace: 3);
      await learner.run(0, 60);
      expectSteady(learner, minutes: 3);
    });

    test('someone who forgets far more than expected', () async {
      final learner = LearnerSimulation(memory: 5);
      await learner.run(0, 60);
      expectSteady(learner, minutes: 5);
    });

    test('clearing a huge import in one day does not flood the next', () async {
      final learner = LearnerSimulation(finishesExtra: true);
      for (final card in learner.cards.take(800)) {
        final index = learner.cards.indexOf(card);
        final due = learner.at(-(index % 90));
        learner.progress.schedules[card.id] = CardSchedule(
          cardId: card.id,
          state: CardLearningState.review,
          reviewCount: 5,
          correctCount: 0,
          incorrectCount: 0,
          dueAt: due,
          interval: const Duration(days: 20),
          ease: 2.5,
          lastReviewedAt: due.subtract(const Duration(days: 20)),
          introducedAsKnown: true,
          imported: true,
        );
      }
      await learner.run(0, 30);
      expect(learner.days.first.reviews, 800);
      expect(learner.longestSittingMinutes, lessThanOrEqualTo(16));
      expect(learner.longestDrySpell, lessThanOrEqualTo(5));
    });
  });

  group('new kanji guarantee', () {
    const guarantee = NewCardGuarantee.standard;
    int owed(
      int? days, {
      double goal = 300,
      double each = 52,
      double want = 0,
    }) => guarantee.owed(
      goalSeconds: goal,
      secondsEach: each,
      daysSinceNew: days,
      wanted: want,
    );

    test('waits its turn, and never past the longest wait', () {
      expect(owed(0), 0);
      expect(owed(1), 0);
      expect(owed(2), 1);
      expect(owed(4, goal: 180, each: 190), 0);
      expect(owed(5, goal: 180, each: 190), 1);
      expect(owed(null), 0);
    });

    test('a wanted rate under half a day is not rounded away', () {
      expect(owed(2, goal: 180, each: 190, want: 0.4), 0);
      expect(owed(3, goal: 180, each: 190, want: 0.4), 1);
    });

    test('a fixed count of none stays none', () async {
      final progress = MemoryProgressRepository(
        settings: const AppSettings(newKanjiPerDay: 0),
      );
      final service = DailyWorkloadService(
        kanjiRepository: FakeKanjiRepository([testCard('a')]),
        progressRepository: progress,
      );
      final workload = await service.read(now: DateTime(2026, 5, 4, 12));
      expect(workload.newRemainingToday, 0);
      expect(workload.sessionCards, isEmpty);
    });
  });

  group('one day', () {
    final now = DateTime(2026, 5, 4, 12);

    CardSchedule late(String id) => CardSchedule(
      cardId: id,
      state: CardLearningState.review,
      reviewCount: 3,
      correctCount: 3,
      incorrectCount: 0,
      dueAt: now.subtract(const Duration(days: 40)),
      interval: const Duration(days: 10),
      ease: 2.5,
      lastReviewedAt: now.subtract(const Duration(days: 50)),
    );

    test('Reinforcement Days stop after two in a row', () async {
      final cards = [
        for (var i = 0; i < 200; i++) testCard('old$i'),
        testCard('new'),
      ];
      final progress = MemoryProgressRepository(
        schedules: {for (var i = 0; i < 200; i++) 'old$i': late('old$i')},
      );
      final service = DailyWorkloadService(
        kanjiRepository: FakeKanjiRepository(cards),
        progressRepository: progress,
      );
      final types = <StudyDayType>[];
      for (var day = 0; day < 4; day++) {
        final at = now.add(Duration(days: day));
        types.add((await service.read(now: at)).dayType);
        // Reading again, or rebuilding the plan, is still the same day.
        progress.settings = progress.settings.copyWith(
          dailyStudyMinutes: 5 + day,
        );
        expect((await service.read(now: at)).dayType, types.last);
        progress.dailySessionPlan = DailySessionPlan.fromJson(
          progress.dailySessionPlan.toJson(),
        );
      }
      expect(types, const [
        StudyDayType.reinforcement,
        StudyDayType.reinforcement,
        StudyDayType.normal,
        StudyDayType.reinforcement,
      ]);
    });

    test('reviews that arrive on an empty day can be studied', () async {
      final progress = MemoryProgressRepository(
        settings: const AppSettings(newKanjiPerDay: 0),
      );
      final service = DailyWorkloadService(
        kanjiRepository: FakeKanjiRepository([testCard('a')]),
        progressRepository: progress,
      );
      expect((await service.read(now: now)).sessionCards, isEmpty);

      progress.schedules['a'] = late('a');
      final after = await service.read(now: now.add(const Duration(hours: 1)));
      expect(after.sessionCards.map((card) => card.id), ['a']);
    });

    test('marking all of today\'s kanji known brings others', () async {
      final cards = [for (var i = 0; i < 20; i++) testCard('n$i')];
      final kanji = FakeKanjiRepository(cards);
      final progress = MemoryProgressRepository();
      final service = DailyWorkloadService(
        kanjiRepository: kanji,
        progressRepository: progress,
      );
      final first = (await service.read(now: now)).sessionCards;
      expect(first, isNotEmpty);
      await MarkAsKnownService(
        progressRepository: progress,
        srsEngine: const SrsEngine(),
        kanjiRepository: kanji,
        clock: () => now,
      ).markKanjiAsKnownAll(first.map((card) => card.id));

      final next = await service.read(now: now);
      expect(next.recommendedComplete, isFalse);
      expect(next.sessionCards, isNotEmpty);
      expect(next.sessionCards.toSet().intersection(first.toSet()), isEmpty);
    });

    test('a clock that was a year ahead does not hide kanji', () async {
      final ahead = now.add(const Duration(days: 365));
      const engine = SrsEngine();
      final known = engine.markAsKnown(
        current: CardSchedule.fresh('known', ahead),
        now: ahead,
        interval: const Duration(days: 20),
      );
      final burned = CardSchedule.fresh('burned', now).copyWith(
        state: CardLearningState.review,
        dueAt: AnkiScheduler.notInQueue,
        imported: true,
      );
      final fine = late('fine');
      final progress = MemoryProgressRepository(
        schedules: {
          'late': late('late').copyWith(
            lastReviewedAt: ahead,
            dueAt: ahead.add(const Duration(days: 10)),
          ),
          'known': known,
          'burned': burned,
          'fine': fine,
        },
      );
      await repairFutureSchedules(progress, now: now);

      expect(
        progress.schedules['late']!.dueAt,
        now.add(const Duration(days: 10)),
      );
      expect(progress.schedules['late']!.lastReviewedAt, now);
      expect(
        progress.schedules['known']!.dueAt,
        now.add(const Duration(days: 20)),
      );
      expect(progress.schedules['known']!.awaitsFirstKnownReview, isTrue);
      expect(progress.schedules['burned'], same(burned));
      expect(progress.schedules['fine'], same(fine));
    });

    test('the whole catalog marked known still spreads out', () {
      final days = FirstReviewSpread(
        dailyGoal: const Duration(minutes: 5),
      ).assign({for (var i = 0; i < 2200; i++) 'k$i': 14 + i % 60}).values;
      final perDay = <int, int>{};
      for (final day in days) {
        perDay[day] = (perDay[day] ?? 0) + 1;
      }
      expect(perDay.values.every((count) => count <= 6), isTrue);
    });
  });

  test('a buried Anki card keeps its date and a suspended one stays out', () {
    DateTime? due(int queue, {int type = 2, int at = 100}) =>
        const AnkiScheduler()
            .toImported(
              character: '日',
              noteId: '1',
              deckName: 'Kanji',
              collectionCreatedSeconds: 1600000000,
              card: AnkiScheduleCard(
                id: '1',
                deckId: '1',
                type: type,
                queue: queue,
                due: at,
                intervalDays: 21,
                reps: 8,
                lapses: 0,
                modSeconds: 0,
              ),
            )
            .dueAt;

    expect(due(-2), due(2));
    expect(due(-3), due(2));
    expect(due(-2, type: 1, at: 1700000000), due(1, type: 1, at: 1700000000));
    expect(due(-1), AnkiScheduler.notInQueue);
  });
}
