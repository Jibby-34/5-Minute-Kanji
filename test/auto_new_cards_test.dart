import 'dart:math' as math;

import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/daily_session_plan.dart';
import 'package:fiveminutekanji/core/models/progress.dart';
import 'package:fiveminutekanji/core/models/review.dart';
import 'package:fiveminutekanji/core/models/review_duration.dart';
import 'package:fiveminutekanji/core/models/start_of_day.dart';
import 'package:fiveminutekanji/core/theme/app_theme.dart';
import 'package:fiveminutekanji/features/home/home_controller.dart';
import 'package:fiveminutekanji/features/settings/auto_new_cards_debugger_controller.dart';
import 'package:fiveminutekanji/features/settings/auto_new_cards_debugger_screen.dart';
import 'package:fiveminutekanji/features/settings/settings_controller.dart';
import 'package:fiveminutekanji/features/settings/settings_screen.dart';
import 'package:fiveminutekanji/repositories/kanji_repository.dart';
import 'package:fiveminutekanji/repositories/progress_repository.dart';
import 'package:fiveminutekanji/services/auto_new_cards.dart';
import 'package:fiveminutekanji/services/auto_new_cards_scenarios.dart';
import 'package:fiveminutekanji/services/card_time_estimator.dart';
import 'package:fiveminutekanji/services/daily_workload.dart';
import 'package:fiveminutekanji/services/recall_estimator.dart';
import 'package:fiveminutekanji/services/reminder_scheduler.dart';
import 'package:fiveminutekanji/services/review_load_forecast.dart';
import 'package:fiveminutekanji/services/srs_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import 'support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  final now = DateTime(2026, 9, 2, 12);
  const estimator = CardTimeEstimator();
  const engine = SrsEngine();

  double sum(Iterable<double> values) => values.fold(0, (a, b) => a + b);

  AutoNewCardPlan planFor(
    List<CardSchedule> schedules, {
    int minutes = 5,
    AutoNewCardConfig config = AutoNewCardConfig.production,
    CardTimeEstimator pace = estimator,
    List<ReviewHistoryEntry> history = const [],
  }) {
    return AutoNewCardPolicy(config: config).plan(
      AutoNewCardInputs(
        schedules: schedules,
        now: now,
        startOfDay: StartOfDay.defaults,
        dailyGoal: Duration(minutes: minutes),
        estimator: pace,
        history: history,
      ),
    );
  }

  /// [count] spaced answers on different cards, [missed] of them Again.
  List<ReviewHistoryEntry> answers(int count, int missed) => [
    for (var i = 0; i < count; i++)
      for (final daysAgo in const [10, 1])
        ReviewHistoryEntry(
          cardId: 'h$i',
          rating: daysAgo == 1 && i < missed
              ? ReviewResult.again
              : ReviewResult.good,
          timestamp: now.subtract(Duration(days: daysAgo)),
          timeOnCard: const Duration(seconds: 10),
        ),
  ];

  group('forecast', () {
    test('matches random runs of the real scheduler', () {
      const days = 60;
      const runs = 3000;
      final random = math.Random(1);
      const recall = RecallEstimator();
      var showings = 0;
      for (var run = 0; run < runs; run++) {
        final start = DateTime.utc(2026);
        var card = engine.introduce(
          current: CardSchedule.fresh('a', start),
          now: start,
        );
        showings += 2;
        for (var day = 0; day < days;) {
          final at = start.add(Duration(days: day));
          if (day > 0) showings++;
          final chance = day == 0
              ? AnswerProfile.expectedPassRate
              : recall.probability(schedule: card, now: at, isNew: false);
          final result = random.nextDouble() >= chance
              ? ReviewResult.again
              : random.nextDouble() < AnswerProfile.expectedHardShare
              ? ReviewResult.hard
              : ReviewResult.good;
          card = engine.schedule(current: card, result: result, now: at);
          if (card.learningStep == 0) {
            if (result == ReviewResult.again) showings++;
            card = engine.schedule(
              current: card,
              result: ReviewResult.good,
              now: at,
            );
          }
          day += math.max(1, card.dueAt.difference(at).inDays);
        }
      }

      final forecast = ReviewLoadForecaster(
        days: days,
        estimator: estimator,
      ).newCard();
      expect(
        sum(forecast.reviews),
        closeTo(showings / runs, showings / runs * 0.05),
      );
    });

    test('puts known reviews on their due day and overdue ones apart', () {
      final steady = AutoNewCardScenario.largeBacklog.schedules(now);
      final forecast = ReviewLoadForecaster(
        days: 30,
        estimator: estimator,
      ).deck(schedules: steady, now: now, startOfDay: StartOfDay.defaults);

      expect(forecast.overdue.reviews.single, 80);

      final placed = ReviewLoadForecaster(days: 60, estimator: estimator).deck(
        schedules: AutoNewCardScenario.placed.schedules(now),
        now: now,
        startOfDay: StartOfDay.defaults,
      );
      expect(sum(placed.load.reviews.take(20)), 0);
      expect(placed.load.reviews[20], greaterThanOrEqualTo(12));
    });

    test('new and resting kanji add nothing', () {
      final resting = AutoNewCardScenario.steady
          .schedules(now)
          .map((card) => card.copyWith(trickyAtStudyDay: 1));
      final forecast = ReviewLoadForecaster(days: 30, estimator: estimator)
          .deck(
            schedules: [...resting, CardSchedule.fresh('new', now)],
            now: now,
            startOfDay: StartOfDay.defaults,
          );

      expect(sum(forecast.load.seconds), 0);
      expect(forecast.overdue.seconds.single, 0);
    });

    test('recall is learned from spaced answers only', () {
      expect(AnswerProfile.fromHistory(const []).passRate, closeTo(0.9, 1e-9));
      final weak = AnswerProfile.fromHistory(answers(100, 40));
      expect(weak.sampleCount, 100);
      expect(weak.passRate, inExclusiveRange(0.6, 0.75));

      final retries = [
        for (var i = 0; i < 50; i++)
          ReviewHistoryEntry(
            cardId: 'same',
            rating: ReviewResult.again,
            timestamp: now.add(Duration(minutes: i)),
            timeOnCard: Duration.zero,
          ),
      ];
      expect(AnswerProfile.fromHistory(retries).sampleCount, 0);
    });
  });

  group('count', () {
    test('grows with the study time', () {
      final targets = [
        for (final minutes in [3, 5, 10, 15, 20, 30])
          const AutoNewCardPolicy().startingTarget(minutes),
      ];
      expect(targets.first, greaterThanOrEqualTo(1));
      for (var i = 1; i < targets.length; i++) {
        expect(targets[i], greaterThan(targets[i - 1]));
      }
    });

    test('a small backlog is tolerated and a large one pauses', () {
      final none = planFor(AutoNewCardScenario.steady.schedules(now));
      final small = planFor(AutoNewCardScenario.smallBacklog.schedules(now));
      final large = planFor(AutoNewCardScenario.largeBacklog.schedules(now));

      expect(none.target, greaterThan(0));
      expect(small.target, greaterThan(0));
      expect(large.target, 0);
      expect(large.limit, AutoNewCardLimit.paused);
    });

    test('sees reviews coming that are not due yet', () {
      final placed = planFor(AutoNewCardScenario.placed.schedules(now));

      expect(placed.dueTodayCount, 0);
      expect(placed.overdueCount, 0);
      expect(placed.sustainable, lessThan(planFor(const []).sustainable));
    });

    test('future reviews alone never leave a day empty', () {
      final schedules = AutoNewCardScenario.placed.schedules(now);
      var last = 0;
      for (final minutes in [3, 5, 10, 15, 20, 30]) {
        final plan = planFor(schedules, minutes: minutes);
        expect(plan.target, greaterThan(last), reason: '$minutes minutes');
        last = plan.target;
      }
      final five = planFor(schedules);
      expect(five.sustainable, lessThan(five.minimum));
      expect(five.target, 2);
      expect(five.limit, AutoNewCardLimit.minimum);
    });

    test('the minimum gives way when today is already full', () {
      CardSchedule due(int i) => CardSchedule(
        cardId: 'today$i',
        state: CardLearningState.review,
        reviewCount: 3,
        correctCount: 3,
        incorrectCount: 0,
        dueAt: now,
        interval: const Duration(days: 35),
        ease: 2.5,
        lastReviewedAt: now.subtract(const Duration(days: 35)),
      );

      final placed = AutoNewCardScenario.placed.schedules(now);
      final full = planFor([...placed, for (var i = 0; i < 40; i++) due(i)]);
      expect(full.overdueCount, 0);
      expect(full.minimum, 0);
      expect(full.target, full.sustainable.round());
      expect(full.target, lessThan(planFor(placed).target));
    });

    test('slower or weaker learners get fewer', () {
      const slow = PaceStats(ewmaMs: 40000, count: 50);
      final base = planFor(const [], minutes: 20).sustainable;

      expect(
        planFor(
          const [],
          minutes: 20,
          pace: estimator.withModel(
            const ReviewDurationModel(
              global: slow,
              newCards: slow,
              young: slow,
              mature: slow,
            ),
          ),
        ).sustainable,
        lessThan(base),
      );
      expect(
        planFor(const [], minutes: 20, history: answers(100, 40)).sustainable,
        lessThan(base),
      );
    });

    test('more tolerance never lowers it', () {
      var last = 0.0;
      for (final ratio in [0.0, 0.25, 0.5, 1.0, 1.9]) {
        final plan = planFor(
          AutoNewCardScenario.steady.schedules(now),
          minutes: 10,
          config: AutoNewCardConfig(toleratedBacklogRatio: ratio),
        );
        expect(plan.sustainable, greaterThanOrEqualTo(last));
        last = plan.sustainable;
      }
    });
  });

  group('daily plan', () {
    (DailyWorkloadService, MemoryProgressRepository) build(
      List<CardSchedule> schedules, {
      AppSettings settings = const AppSettings(),
    }) {
      final progress = MemoryProgressRepository(
        settings: settings,
        schedules: {for (final card in schedules) card.cardId: card},
        dailyNewKanji: DailyNewKanjiProgress(
          date: now.subtract(const Duration(days: 1)),
        ),
      );
      return (
        DailyWorkloadService(
          kanjiRepository: FakeKanjiRepository([
            for (final card in schedules) testCard(card.cardId),
            for (var i = 0; i < 60; i++) testCard('new$i'),
          ]),
          progressRepository: progress,
        ),
        progress,
      );
    }

    test('uses the automatic count and keeps it for the day', () async {
      final schedules = AutoNewCardScenario.largeBacklog.schedules(now);
      final (service, progress) = build(schedules);

      expect((await service.read(now: now)).newRemainingToday, 0);
      expect(progress.dailySessionPlan.newCardTarget, 0);
      expect(
        progress.dailySessionPlan.newKanjiPerDay,
        AppSettings.autoNewKanjiPlanKey,
      );

      progress.schedules.clear();
      final later = await service.read(now: now.add(const Duration(hours: 1)));
      expect(later.newRemainingToday, 0);
      final tomorrow = await service.read(
        now: now.add(const Duration(days: 1)),
      );
      expect(
        tomorrow.newRemainingToday,
        const AutoNewCardPolicy().startingTarget(5),
      );
    });

    test('a fixed count replaces it', () async {
      final (service, progress) = build(const []);
      await service.read(now: now);
      progress.settings = progress.settings.copyWith(newKanjiPerDay: 7);

      expect((await service.read(now: now)).newRemainingToday, 7);
    });

    for (final fixed in [null, 3]) {
      for (final scenario in AutoNewCardScenario.values) {
        test('tomorrow previews its plan, not all that is due '
            '(${scenario.name}, ${fixed ?? 'automatic'})', () async {
          final (service, progress) = build(scenario.schedules(now));
          if (fixed != null) {
            progress.settings = progress.settings.copyWith(
              newKanjiPerDay: fixed,
            );
          }
          await service.read(now: now);
          progress.dailySessionPlan = progress.dailySessionPlan.copyWith(
            completed: true,
          );
          final today = await service.read(now: now);
          final tomorrow = await service.read(
            now: StartOfDay.defaults.startOfNextStudyDay(now),
          );

          expect(today.tomorrowReviews, tomorrow.allocation.reviewCards);
          expect(today.tomorrowNew, tomorrow.allocation.newCards);
          if (scenario == AutoNewCardScenario.largeBacklog) {
            expect(today.tomorrowReviews, lessThan(tomorrow.dueCount));
          }
        });
      }
    }

    test('tomorrow is forecast once today is done', () async {
      final (service, progress) = build(
        AutoNewCardScenario.placed.schedules(now),
      );
      await service.read(now: now);
      progress.dailySessionPlan = progress.dailySessionPlan.copyWith(
        completed: true,
      );
      final workload = await service.read(now: now);

      expect(workload.recommendedComplete, isTrue);
      expect(
        workload.tomorrowNew,
        lessThanOrEqualTo(const AutoNewCardPolicy().startingTarget(5)),
      );
    });
  });

  group('settings', () {
    test('switching off fixes today\'s count, and back on clears it', () async {
      final progress = MemoryProgressRepository(
        dailySessionPlan: DailySessionPlan(
          studyDate: StartOfDay.defaults.studyDate(now),
          budgetMinutes: 5,
          newKanjiPerDay: AppSettings.autoNewKanjiPlanKey,
          newCardTarget: 2,
        ),
      );
      final settings = SettingsController(
        progressRepository: progress,
        clock: () => now,
      );
      await settings.load();
      expect(settings.autoNewKanji, isTrue);
      expect(settings.autoNewKanjiToday, 2);

      await settings.setAutoNewKanji(false);
      expect(progress.settings.customNewKanjiPerDay, 2);
      expect(
        AppSettings.fromJson(progress.settings.toJson()).autoNewKanji,
        isFalse,
      );

      await settings.setAutoNewKanji(true);
      expect(
        AppSettings.fromJson(progress.settings.toJson()).autoNewKanji,
        isTrue,
      );
    });

    test('changing the study time stays automatic', () async {
      final progress = MemoryProgressRepository();
      final settings = SettingsController(progressRepository: progress);
      await settings.load();
      await settings.setDailyStudyMinutes(15);

      expect(progress.settings.autoNewKanji, isTrue);
    });

    testWidgets('the slider and its warning show when switched off', (
      tester,
    ) async {
      final progress = MemoryProgressRepository();
      await _pump(tester, progress, const SettingsScreen());
      expect(find.byType(Slider), findsNothing);
      expect(find.textContaining('less optimal'), findsNothing);

      await tester.tap(find.byKey(const Key('auto-new-kanji')));
      await tester.pumpAndSettle();

      expect(find.byType(Slider), findsOneWidget);
      expect(find.text('New kanji per day'), findsOneWidget);
      expect(find.textContaining('less optimal sessions'), findsOneWidget);
      expect(progress.settings.autoNewKanji, isFalse);
    });
  });

  group('debugger', () {
    test('tuning changes the result and saves nothing', () async {
      final progress = MemoryProgressRepository();
      final controller = AutoNewCardsDebuggerController(
        kanjiRepository: FakeKanjiRepository([testCard('a')]),
        progressRepository: progress,
        clock: () => now,
      );
      await controller.load();
      final shipped = controller.plan!.target;

      expect(controller.applyGoal('30'), isTrue);
      expect(controller.plan!.target, greaterThan(shipped));
      expect(controller.applyGoal('500'), isFalse);
      expect(controller.apply(AutoNewCardKnob.horizonDays, '20.5'), isFalse);
      expect(controller.apply(AutoNewCardKnob.maxNewShare, '0.2'), isTrue);
      expect(controller.plan!.limit, AutoNewCardLimit.newShare);
      // The pause has to stay above what is tolerated.
      expect(
        controller.apply(AutoNewCardKnob.pauseBacklogRatio, '0.4'),
        isFalse,
      );

      for (final scenario in AutoNewCardScenario.values) {
        controller.selectScenario(scenario);
      }
      controller
        ..selectScenario(AutoNewCardScenario.live)
        ..reset();
      expect(controller.usingProductionValues, isTrue);
      expect(controller.plan!.target, shipped);
      expect(progress.dailySessionPlan.studyDate, isNull);
      expect(progress.settings.toJson(), const AppSettings().toJson());
    });

    for (final size in const [Size(390, 844), Size(320, 568)]) {
      testWidgets('opens and scrolls at ${size.width.round()} wide', (
        tester,
      ) async {
        final progress = MemoryProgressRepository();
        await _pump(
          tester,
          progress,
          const AutoNewCardsDebuggerScreen(),
          size: size,
        );
        expect(find.textContaining('New kanji today:'), findsOneWidget);

        final field = find.byKey(const Key('auto-debug-horizonDays'));
        await tester.scrollUntilVisible(
          field,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(field, '5');
        await tester.pump();
        expect(
          find.text('Enter a whole number from 14 to 180.'),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.text("Rebuild today's saved plan"),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });
}

Future<void> _pump(
  WidgetTester tester,
  MemoryProgressRepository progress,
  Widget home, {
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final kanji = FakeKanjiRepository([testCard('a'), testCard('b')]);
  final homeController = HomeController(
    kanjiRepository: kanji,
    progressRepository: progress,
  );
  addTearDown(homeController.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<KanjiRepository>.value(value: kanji),
        Provider<ProgressRepository>.value(value: progress),
        Provider<ReminderScheduler?>.value(value: null),
        ChangeNotifierProvider<HomeController>.value(value: homeController),
      ],
      child: MaterialApp(theme: AppTheme.light, home: home),
    ),
  );
  await tester.pumpAndSettle();
}
