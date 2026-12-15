import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/kanji_status.dart';
import 'package:fiveminutekanji/core/models/progress.dart';
import 'package:fiveminutekanji/core/models/review.dart';
import 'package:fiveminutekanji/core/models/study_day_type.dart';
import 'package:fiveminutekanji/core/theme/app_colors.dart';
import 'package:fiveminutekanji/core/theme/app_theme.dart';
import 'package:fiveminutekanji/features/kanji_list/kanji_detail_screen.dart';
import 'package:fiveminutekanji/features/kanji_list/kanji_list_controller.dart';
import 'package:fiveminutekanji/features/review/review_controller.dart';
import 'package:fiveminutekanji/repositories/progress_repository.dart';
import 'package:fiveminutekanji/repositories/stroke_data_repository.dart';
import 'package:fiveminutekanji/services/daily_workload.dart';
import 'package:fiveminutekanji/services/due_card_selector.dart';
import 'package:fiveminutekanji/services/mark_as_known.dart';
import 'package:fiveminutekanji/services/session_planner.dart';
import 'package:fiveminutekanji/services/srs_engine.dart';
import 'package:fiveminutekanji/widgets/tricky_kanji_indicator.dart';

import 'support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const engine = SrsEngine();
  const selector = DueCardSelector();
  const planner = SessionPlanner();
  final now = DateTime(2026, 9, 2, 8);

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  CardSchedule reviewed(String id, {int incorrect = 0}) {
    return CardSchedule(
      cardId: id,
      state: CardLearningState.review,
      reviewCount: incorrect + 1,
      correctCount: 1,
      incorrectCount: incorrect,
      dueAt: now,
      interval: SrsEngine.graduatingInterval,
      ease: 2.5,
      lastReviewedAt: now,
      consecutiveGoodCount: 1,
    );
  }

  test('the eighth Again pulls the card from reviews', () {
    var schedule = reviewed('a');
    for (var i = 0; i < 7; i++) {
      schedule = engine.schedule(
        current: schedule,
        result: ReviewResult.again,
        now: now,
        studyDays: 4,
      );
      expect(schedule.isTricky, isFalse);
    }
    schedule = engine.schedule(
      current: schedule,
      result: ReviewResult.again,
      now: now,
      studyDays: 4,
    );
    expect(schedule.incorrectCount, 8);
    expect(schedule.isTricky, isTrue);
    expect(schedule.trickyAtStudyDay, 4);
  });

  test('misses do not have to be consecutive', () {
    var schedule = reviewed('a', incorrect: 4);
    schedule = engine.schedule(
      current: schedule,
      result: ReviewResult.again,
      now: now,
      studyDays: 1,
    );
    schedule = engine.schedule(
      current: schedule,
      result: ReviewResult.good,
      now: now,
      studyDays: 1,
    );
    schedule = engine.schedule(
      current: schedule,
      result: ReviewResult.again,
      now: now,
      studyDays: 2,
    );
    schedule = engine.schedule(
      current: schedule,
      result: ReviewResult.hard,
      now: now,
      studyDays: 2,
    );
    schedule = engine.schedule(
      current: schedule,
      result: ReviewResult.again,
      now: now,
      studyDays: 3,
    );
    expect(schedule.isTricky, isFalse);
    schedule = engine.schedule(
      current: schedule,
      result: ReviewResult.again,
      now: now,
      studyDays: 3,
    );
    expect(schedule.isTricky, isTrue);
  });

  test('Hard does not count as a miss', () {
    var schedule = reviewed('a', incorrect: 7);
    schedule = engine.schedule(
      current: schedule,
      result: ReviewResult.hard,
      now: now,
      studyDays: 5,
    );
    expect(schedule.incorrectCount, 7);
    expect(schedule.isTricky, isFalse);
  });

  test(
    'existing cards with eight misses are not pulled until the next Again',
    () {
      final legacy = reviewed('a', incorrect: 10);
      expect(legacy.isTricky, isFalse);
      expect(engine.reviveIfReady(legacy, studyDays: 20, now: now), isNull);
    },
  );

  test(
    'the rest lasts seven study days, not including the day it was pulled',
    () {
      final tricky = engine.schedule(
        current: reviewed('a', incorrect: 7),
        result: ReviewResult.again,
        now: now,
        studyDays: 10,
      );
      expect(engine.studyDaysRemaining(tricky, 10), 7);
      expect(engine.reviveIfReady(tricky, studyDays: 16, now: now), isNull);
      final revived = engine.reviveIfReady(tricky, studyDays: 17, now: now);
      expect(revived, isNotNull);
      expect(revived!.state, CardLearningState.newCard);
      expect(revived.returningFromTricky, isTrue);
      expect(revived.isTricky, isFalse);
      expect(revived.incorrectCount, 0);
    },
  );

  test('Learn treats a returning card like any other new kanji', () {
    final returning = CardSchedule.fresh(
      'a',
      now,
    ).copyWith(returningFromTricky: true);
    final introduced = engine.introduce(current: returning, now: now);
    expect(introduced.state, CardLearningState.learning);
    expect(introduced.returningFromTricky, isFalse);
    expect(introduced.interval, SrsEngine.newLearnInterval);
  });

  test('paused cards stay out of due selection', () {
    final tricky = reviewed('paused').copyWith(trickyAtStudyDay: 2);
    final selected = selector.select(
      cards: [testCard('paused'), testCard('fresh')],
      schedules: {'paused': tricky, 'fresh': CardSchedule.fresh('fresh', now)},
      now: now,
      limit: 10,
    );
    expect(selected.map((card) => card.id), ['fresh']);
    expect(selector.isDue(tricky, now), isFalse);
  });

  test('returning cards bypass the new-kanji cap', () {
    final plan = planner.plan(
      candidates: [
        SessionCandidate(
          card: testCard('returning'),
          priority: 0.1,
          estimated: const Duration(seconds: 30),
          isNew: true,
          mustInclude: true,
        ),
        SessionCandidate(
          card: testCard('regular'),
          priority: 0.1,
          estimated: const Duration(seconds: 30),
          isNew: true,
        ),
      ],
      budget: const Duration(minutes: 5),
      maxNewCards: 0,
    );
    expect(plan.selected.map((item) => item.card.id), ['returning']);
    expect(
      plan.selected.map((item) => item.card.id),
      isNot(contains('regular')),
    );
  });

  test('a finished rest puts the kanji back in today\'s new cards', () async {
    final cards = [testCard('a'), testCard('b')];
    final progress =
        MemoryProgressRepository(
            settings: const AppSettings(newKanjiPerDay: 0),
            schedules: {
              'a': reviewed('a', incorrect: 4).copyWith(trickyAtStudyDay: 10),
              'b': reviewed('b'),
            },
          )
          ..streak = const StreakInfo(
            current: 17,
            lastStudyDate: null,
            studyDays: 17,
          );
    final workload = await DailyWorkloadService(
      kanjiRepository: FakeKanjiRepository(cards),
      progressRepository: progress,
    ).read(now: now);
    expect(progress.schedules['a']!.returningFromTricky, isTrue);
    expect(workload.sessionCards.map((card) => card.id), contains('a'));
    // Listed as returning, not as a new kanji.
    expect(workload.allocation.returningCards, 1);
    expect(workload.allocation.returningSeconds, greaterThan(0));
    expect(workload.allocation.newCards, 0);
    expect(workload.newRemainingToday, 0);
  });

  test('a returning kanji leaves the new-kanji allowance whole', () async {
    final progress = MemoryProgressRepository(
      settings: const AppSettings(newKanjiPerDay: 1),
      schedules: {
        'a': CardSchedule.fresh('a', now).copyWith(returningFromTricky: true),
      },
    );
    final workload = await DailyWorkloadService(
      kanjiRepository: FakeKanjiRepository([testCard('a'), testCard('b')]),
      progressRepository: progress,
    ).read(now: now);
    expect(workload.allocation.returningCards, 1);
    expect(workload.allocation.newCards, 1);
    expect(workload.newRemainingToday, 1);
  });

  test('learning a returning kanji does not use a new-kanji slot', () async {
    final returning = CardSchedule.fresh(
      'a',
      now,
    ).copyWith(returningFromTricky: true);
    final progress = MemoryProgressRepository(schedules: {'a': returning});
    final controller = ReviewController(
      progressRepository: progress,
      srsEngine: engine,
      cards: [testCard('a')],
      config: const ReviewSessionConfig(duration: Duration(minutes: 5)),
      startTime: now,
      clock: () => now,
      schedules: {'a': returning},
    );
    expect(controller.currentIsReturning, isTrue);

    controller.beginPractice();
    await controller.completePractice();

    expect(progress.schedules['a']!.returningFromTricky, isFalse);
    expect(progress.schedules['a']!.isLearningProtected, isTrue);
    expect(progress.dailyNewKanji.count, 0);
  });

  test('only one tricky kanji comes back on a day', () async {
    CardSchedule waiting(String id) {
      return reviewed(id, incorrect: 4).copyWith(trickyAtStudyDay: 10);
    }

    final cards = [testCard('a'), testCard('b'), testCard('c')];
    final progress = MemoryProgressRepository(
      settings: const AppSettings(newKanjiPerDay: 0),
      schedules: {'a': waiting('a'), 'b': waiting('b'), 'c': waiting('c')},
    )..streak = const StreakInfo(current: 17, studyDays: 17);
    final workload = DailyWorkloadService(
      kanjiRepository: FakeKanjiRepository(cards),
      progressRepository: progress,
    );

    final today = await workload.read(now: now);
    expect(progress.schedules['a']!.returningFromTricky, isTrue);
    expect(progress.schedules['b']!.isTricky, isTrue);
    expect(progress.schedules['c']!.isTricky, isTrue);
    expect(today.sessionCards.map((card) => card.id), contains('a'));
    expect(today.sessionCards.map((card) => card.id), isNot(contains('b')));
    expect(
      engine.daysUntilTrickyReturn(
        progress.schedules['b']!,
        schedules: progress.schedules.values,
        studyDays: 17,
        alreadyReturnedToday: true,
      ),
      1,
    );
    expect(
      engine.daysUntilTrickyReturn(
        progress.schedules['c']!,
        schedules: progress.schedules.values,
        studyDays: 17,
        alreadyReturnedToday: true,
      ),
      2,
    );

    await workload.read(now: now.add(const Duration(hours: 4)));
    expect(progress.schedules['b']!.isTricky, isTrue);
    expect(progress.schedules['c']!.isTricky, isTrue);

    final tomorrow = await workload.read(now: now.add(const Duration(days: 1)));
    expect(progress.schedules['b']!.returningFromTricky, isTrue);
    expect(progress.schedules['c']!.isTricky, isTrue);
    expect(tomorrow.sessionCards.map((card) => card.id), contains('b'));
    expect(tomorrow.sessionCards.map((card) => card.id), isNot(contains('c')));
  });

  test('the eighth miss leaves the sitting', () async {
    final progress = MemoryProgressRepository(
      schedules: {'a': reviewed('a', incorrect: 7), 'b': reviewed('b')},
    );
    final controller = ReviewController(
      progressRepository: progress,
      srsEngine: engine,
      cards: [testCard('a'), testCard('b')],
      config: const ReviewSessionConfig(
        duration: Duration(minutes: 5),
        maxCards: 2,
      ),
      startTime: now,
      clock: () => now,
      schedules: Map<String, CardSchedule>.from(progress.schedules),
    );
    expect(controller.current?.id, 'a');
    controller.submit();
    await controller.rate(ReviewResult.again);
    expect((await progress.getSchedule('a'))!.isTricky, isTrue);
    expect(controller.current?.id, 'b');
    expect(
      controller.session.queued.map((card) => card.id),
      isNot(contains('a')),
    );
  });

  test('Practice does not pull a card from reviews', () async {
    final progress = MemoryProgressRepository(
      schedules: {'a': reviewed('a', incorrect: 7)},
    );
    final controller = ReviewController(
      progressRepository: progress,
      srsEngine: engine,
      cards: [testCard('a')],
      config: const ReviewSessionConfig(
        duration: Duration(minutes: 5),
        maxCards: 1,
      ),
      isPractice: true,
      startTime: now,
      clock: () => now,
      schedules: Map<String, CardSchedule>.from(progress.schedules),
    );
    controller.submit();
    await controller.rate(ReviewResult.again);
    expect((await progress.getSchedule('a'))!.isTricky, isFalse);
    expect((await progress.getSchedule('a'))!.incorrectCount, 7);
  });

  test('the list wash and Tricky filter include tricky kanji', () async {
    expect(AppColors.trickyWash, isNot(AppColors.learningWash));
    final progress = MemoryProgressRepository(
      schedules: {
        'a': reviewed('a', incorrect: 4).copyWith(trickyAtStudyDay: 4),
        'b': reviewed('b'),
        'c': CardSchedule.fresh('c', now),
      },
    );
    final controller = KanjiListController(
      kanjiRepository: FakeKanjiRepository([
        testCard('a'),
        testCard('b'),
        testCard('c'),
      ]),
      progressRepository: progress,
    );
    await controller.load();
    expect(controller.items[0].status, KanjiProgressStatus.tricky);
    controller.setStatusFilter(KanjiListStatusFilter.tricky);
    expect(controller.visibleItems.map((item) => item.card.id), ['a']);
    controller.setStatusFilter(KanjiListStatusFilter.learning);
    expect(controller.visibleItems.map((item) => item.card.id), ['b']);
    controller.setStatusFilter(KanjiListStatusFilter.unlearned);
    expect(controller.visibleItems.map((item) => item.card.id), ['c']);
  });

  test('restoring by hand keeps progress and restarts the miss count', () {
    final tricky = reviewed('a', incorrect: 8).copyWith(
      trickyAtStudyDay: 4,
      dueAt: now.add(const Duration(days: 2)),
    );
    final restored = engine.restoreTricky(current: tricky, now: now);

    expect(restored.isTricky, isFalse);
    expect(restored.returningFromTricky, isFalse);
    expect(restored.state, tricky.state);
    expect(restored.reviewCount, tricky.reviewCount);
    expect(restored.correctCount, tricky.correctCount);
    expect(restored.incorrectCount, 0);
    expect(restored.dueAt, now);
    final missed = engine.schedule(
      current: restored,
      result: ReviewResult.again,
      now: now,
    );
    expect(missed.isTricky, isFalse);
  });

  test('tricky kanji do not count toward a Reinforcement Day', () async {
    final forgotten = reviewed('x').copyWith(
      lastReviewedAt: now.subtract(const Duration(days: 60)),
    );
    final cards = [for (var i = 0; i < 8; i++) testCard('k$i')];
    Future<StudyDayType> dayType({required int tricky}) async {
      final progress = MemoryProgressRepository(
        settings: const AppSettings(newKanjiPerDay: 0),
        schedules: {
          for (final (index, card) in cards.indexed)
            card.id: forgotten
                .withCardId(card.id)
                .copyWith(trickyAtStudyDay: index < tricky ? 1 : null),
        },
      );
      final workload = await DailyWorkloadService(
        kanjiRepository: FakeKanjiRepository(cards),
        progressRepository: progress,
      ).read(now: now);
      return workload.dayType;
    }

    expect(await dayType(tricky: 0), StudyDayType.reinforcement);
    // Seven cards left is under the minimum of eight.
    expect(await dayType(tricky: 1), StudyDayType.normal);
  });

  test('a tricky kanji still returns on a Reinforcement Day', () async {
    final forgotten = reviewed('x').copyWith(
      lastReviewedAt: now.subtract(const Duration(days: 60)),
    );
    final cards = [
      testCard('a'),
      for (var i = 0; i < 8; i++) testCard('k$i'),
    ];
    final progress = MemoryProgressRepository(
      settings: const AppSettings(newKanjiPerDay: 5),
      schedules: {
        'a': reviewed('a', incorrect: 8).copyWith(trickyAtStudyDay: 10),
        for (var i = 0; i < 8; i++) 'k$i': forgotten.withCardId('k$i'),
      },
    )..streak = const StreakInfo(current: 17, studyDays: 17);

    final workload = await DailyWorkloadService(
      kanjiRepository: FakeKanjiRepository(cards),
      progressRepository: progress,
    ).read(now: now);

    expect(workload.dayType, StudyDayType.reinforcement);
    expect(workload.sessionCards.map((card) => card.id), contains('a'));
    expect(workload.allocation.returningCards, 1);
    expect(workload.allocation.newCards, 0);
  });

  testWidgets('detail shows an info note with days until return', (
    tester,
  ) async {
    final schedule = reviewed(
      'sun',
      incorrect: 4,
    ).copyWith(trickyAtStudyDay: 10);
    final progress = MemoryProgressRepository(schedules: {'sun': schedule})
      ..streak = const StreakInfo(
        current: 12,
        lastStudyDate: null,
        studyDays: 12,
      );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ProgressRepository>.value(value: progress),
          Provider<StrokeDataRepository>.value(
            value: MemoryStrokeDataRepository(const {}),
          ),
          Provider<MarkAsKnownService>(
            create: (_) => MarkAsKnownService(
              progressRepository: progress,
              srsEngine: engine,
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: KanjiDetailScreen(
            card: testCard('sun', character: '日'),
            status: KanjiProgressStatus.tricky,
            schedule: schedule,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byIcon(Icons.info_outline), findsOneWidget);
    expect(find.text('Tricky'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pumpAndSettle();
    expect(find.text(TrickyKanjiIndicator.title), findsWidgets);
    expect(find.text(TrickyKanjiIndicator.explanationFor(5)), findsOneWidget);
    expect(find.text('leech'), findsNothing);

    // Close the note, then take the card out of its rest by hand.
    await tester.tapAt(const Offset(5, 300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Return to Reviews'));
    await tester.pumpAndSettle();
    expect((await progress.getSchedule('sun'))!.isTricky, isFalse);
    expect(find.text('Return to Reviews'), findsNothing);
    expect(find.text('Tricky'), findsNothing);
    expect(find.byIcon(Icons.info_outline), findsNothing);
  });

  test('UI copy never says leech', () {
    expect(TrickyKanjiIndicator.title.toLowerCase(), isNot(contains('leech')));
    expect(
      TrickyKanjiIndicator.explanationFor(3).toLowerCase(),
      isNot(contains('leech')),
    );
    expect(
      KanjiProgressStatus.tricky.label.toLowerCase(),
      isNot(contains('leech')),
    );
  });
}
