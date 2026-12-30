import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/kanji_card.dart';
import 'package:fiveminutekanji/core/models/practice_offer.dart';
import 'package:fiveminutekanji/core/models/progress.dart';
import 'package:fiveminutekanji/core/models/review.dart';
import 'package:fiveminutekanji/core/theme/app_theme.dart';
import 'package:fiveminutekanji/features/review/review_controller.dart';
import 'package:fiveminutekanji/features/session_complete/keep_going_screen.dart';
import 'package:fiveminutekanji/features/session_complete/session_complete_screen.dart';
import 'package:fiveminutekanji/services/card_time_estimator.dart';
import 'package:fiveminutekanji/services/daily_workload.dart';
import 'package:fiveminutekanji/services/auto_new_cards.dart';
import 'package:fiveminutekanji/services/srs_engine.dart';
import 'package:fiveminutekanji/widgets/primary_button.dart';

import 'support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  final now = DateTime(2026, 9, 2, 8);
  final current = now.add(const Duration(minutes: 1));

  CardSchedule review(String id, {int daysOverdue = 0, int incorrect = 0}) {
    final dueAt = now.subtract(Duration(days: daysOverdue));
    return CardSchedule(
      cardId: id,
      state: CardLearningState.review,
      reviewCount: incorrect + 2,
      correctCount: 2,
      incorrectCount: incorrect,
      dueAt: dueAt,
      interval: const Duration(days: 3),
      ease: 2.5,
      lastReviewedAt: dueAt.subtract(const Duration(days: 3)),
      consecutiveGoodCount: 1,
    );
  }

  /// The planned card and [count] more reviews left over.
  Map<String, CardSchedule> leftover(int count, {int daysOverdue = 2}) => {
    'planned': review('planned'),
    for (var i = 0; i < count; i++)
      'due$i': review('due$i', daysOverdue: daysOverdue),
  };

  /// Enough to hold a 5-minute goal under its usual count, and few enough
  /// for one round of practice to clear.
  Map<String, CardSchedule> schedulesFor() => leftover(16);

  const boosted = NewKanjiTomorrow(usual: 2, ifStopped: 1, ifPracticed: 2);

  Future<(ReviewController, MemoryProgressRepository)> open({
    Map<String, CardSchedule>? schedules,
    List<String> fresh = const ['unlearned', 'n1', 'n2', 'n3', 'n4', 'n5'],
    int? newKanjiPerDay = 3,
  }) async {
    final saved = schedules ?? schedulesFor();
    final progress = MemoryProgressRepository(
      settings: AppSettings(
        dailyStudyMinutes: 5,
        newKanjiPerDay: newKanjiPerDay,
      ),
      schedules: saved,
    );
    final deck = <KanjiCard>[
      for (final id in saved.keys) testCard(id),
      for (final id in fresh) testCard(id),
    ];
    final controller = ReviewController(
      progressRepository: progress,
      srsEngine: const SrsEngine(),
      cards: [deck.first],
      config: ReviewSessionConfig.fiveMinute,
      startTime: now,
      clock: () => current,
      schedules: Map.of(saved),
      // Keep the sitting to its one card so the rest is left to offer.
      extraDueReviews: const [],
      workloadService: DailyWorkloadService(
        kanjiRepository: FakeKanjiRepository(deck),
        progressRepository: progress,
      ),
    );
    return (controller, progress);
  }

  Future<SessionSummary?> good(ReviewController controller) {
    controller.submit();
    return controller.rate(ReviewResult.good);
  }

  group('offer', () {
    test('lists the due reviews left, without new kanji', () async {
      final (controller, _) = await open();
      final summary = await good(controller);
      final offer = summary!.practice!;

      expect(summary.canContinue, isTrue);
      expect(offer.cards.map((card) => card.id).toSet(), {
        for (var i = 0; i < 16; i++) 'due$i',
      });
    });

    test('is absent when only new kanji remain', () async {
      final (controller, _) = await open(
        schedules: {'planned': review('planned')},
      );
      final summary = await good(controller);

      expect(summary!.canContinue, isFalse);
      expect(summary.practice, isNull);
    });

    test('adds up the estimate of each offered card', () async {
      final (controller, progress) = await open();
      final offer = (await good(controller))!.practice!;
      final estimator = const CardTimeEstimator().withModel(
        progress.reviewDurations,
      );

      var expected = Duration.zero;
      for (final card in offer.cards) {
        expected += estimator.estimate(
          progress.schedules[card.id],
          isNew: false,
        );
      }
      expect(offer.estimated, expected);
    });

    test('rounds to the nearest minute, never below one', () {
      int minutes(int seconds) => PracticeOffer(
        cards: const [],
        estimated: Duration(seconds: seconds),
        newKanji: boosted,
      ).minutes;

      expect([20, 89, 90, 200, 240].map(minutes), [1, 1, 2, 3, 4]);
    });

    test('says how many new kanji tomorrow gains', () async {
      final (controller, _) = await open();
      final newKanji = (await good(controller))!.practice!.newKanji;

      expect(newKanji.usual, 3);
      expect(newKanji.ifStopped, lessThan(3));
      expect(newKanji.ifPracticed, 3);
      expect(newKanji.practiceAddsKanji, isTrue);
    });

    test('the boost is the gain as a share of the usual count', () {
      int boost(int usual, int stopped, int practiced, [double share = 0]) =>
          NewKanjiTomorrow(
            usual: usual,
            ifStopped: stopped,
            ifPracticed: practiced,
            catchUpShare: share,
          ).boostPercent;

      expect(boost(2, 1, 2), 50);
      expect(boost(2, 0, 2), 100);
      expect(boost(5, 3, 5), 40);
      expect(boost(2, 0, 0, 0.2), 20);
      expect(boost(2, 0, 0, 0.001), 1);
    });

    test('follows the automatic count for the daily goal too', () async {
      final (controller, _) = await open(newKanjiPerDay: null);
      final newKanji = (await good(controller))!.practice!.newKanji;

      expect(newKanji.usual, const AutoNewCardPolicy().startingTarget(5));
      expect(newKanji.ifStopped, lessThan(newKanji.usual));
      expect(newKanji.ifPracticed, greaterThan(newKanji.ifStopped));
    });

    test('matches the count tomorrow really brings', () async {
      for (final practise in [false, true]) {
        final (controller, progress) = await open(newKanjiPerDay: null);
        final newKanji = (await good(controller))!.practice!.newKanji;
        if (practise) {
          await controller.continuePastAllotment();
          while (await good(controller) == null) {}
        }
        controller.completeHeldSession();
        progress.openSessionStudyDate = null;

        final tomorrow = await DailyWorkloadService(
          kanjiRepository: FakeKanjiRepository([
            for (final id in progress.schedules.keys) testCard(id),
            for (var i = 0; i < 6; i++) testCard('n$i'),
          ]),
          progressRepository: progress,
        ).read(now: DateTime(2026, 9, 3, 4));
        expect(
          tomorrow.allocation.newCards,
          practise ? newKanji.ifPracticed : newKanji.ifStopped,
          reason: 'practise: $practise',
        );
      }
    });

    for (final count in [3, null]) {
      final mode = count == null ? 'automatic' : 'fixed';

      test('is absent with only a few reviews left ($mode)', () async {
        final (controller, _) = await open(
          schedules: leftover(3),
          newKanjiPerDay: count,
        );
        final summary = await good(controller);

        expect(summary!.canContinue, isFalse);
        expect(summary.practice, isNull);
      });

      test('promises no gain one round cannot bring ($mode)', () async {
        final (controller, _) = await open(
          schedules: leftover(150),
          newKanjiPerDay: count,
        );
        final newKanji = (await good(controller))!.practice!.newKanji;

        expect(newKanji.ifStopped, 0);
        expect(newKanji.practiceAddsKanji, isFalse);
        expect(newKanji.boostPercent, inInclusiveRange(1, 99));
      });

      test('is absent when no new kanji are left ($mode)', () async {
        final (controller, _) = await open(
          fresh: const [],
          newKanjiPerDay: count,
        );
        expect((await good(controller))!.practice, isNull);
      });
    }

    test('is absent when the learner chose no new kanji', () async {
      final (controller, _) = await open(newKanjiPerDay: 0);
      expect((await good(controller))!.practice, isNull);
    });
  });

  group('after the time goal', () {
    Map<String, CardSchedule> many() => leftover(100);

    test('still offers one goal of cards, and again after those', () async {
      final (controller, progress) = await open(schedules: many());
      await progress.saveDailyReviewTime(
        DailyReviewTime(
          date: DateTime(2026, 9, 2),
          duration: const Duration(minutes: 20),
        ),
      );
      await controller.hydrate();
      final first = (await good(controller))!.practice!;

      expect(first.count, inExclusiveRange(1, 100));
      expect(first.estimated, greaterThanOrEqualTo(const Duration(minutes: 5)));
      expect(first.estimated, lessThan(const Duration(minutes: 6)));

      await controller.continuePastAllotment();
      SessionSummary? summary;
      while (summary == null) {
        summary = await good(controller);
      }

      expect(summary.reviewedCount, 1 + first.count);
      final second = summary.practice!;
      expect(second.count, first.count);
      expect(
        second.cards.map((card) => card.id),
        isNot(anyElement(isIn(first.cards.map((card) => card.id)))),
      );
    });
  });

  group('turned off', () {
    test('offers nothing once the setting is off', () async {
      final (controller, progress) = await open();
      await progress.saveSettings(
        progress.settings.copyWith(offerExtraPractice: false),
      );
      final summary = await good(controller);

      expect(summary!.canContinue, isFalse);
      expect(summary.practice, isNull);
    });

    test('the checkbox choice is saved and can be undone', () async {
      final (controller, progress) = await open();

      await controller.setOfferExtraPractice(false);
      expect(progress.settings.offerExtraPractice, isFalse);
      expect(progress.settings.dailyStudyMinutes, 5);

      await controller.setOfferExtraPractice(true);
      expect(progress.settings.offerExtraPractice, isTrue);
    });

    test('the setting is on by default and survives a save', () {
      expect(AppSettings.fromJson({}).offerExtraPractice, isTrue);
      const off = AppSettings(offerExtraPractice: false);
      expect(AppSettings.fromJson(off.toJson()).offerExtraPractice, isFalse);
    });

    testWidgets("ticking Don't show this again reports the choice", (
      tester,
    ) async {
      final choices = <bool>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: KeepGoingScreen(
            offer: PracticeOffer(
              cards: [testCard('a')],
              estimated: const Duration(seconds: 13),
              newKanji: boosted,
            ),
            onOfferPracticeChanged: choices.add,
          ),
        ),
      );

      await tester.tap(find.text("Don't show this again"));
      await tester.pumpAndSettle();
      expect(find.text('You can turn it back on in Settings.'), findsOneWidget);
      await tester.tap(find.text("Don't show this again"));
      await tester.pumpAndSettle();

      expect(choices, [false, true]);
    });
  });

  group('session', () {
    test('keeping going studies exactly the offered cards', () async {
      final (controller, progress) = await open();
      final offer = (await good(controller))!.practice!;
      final daily = progress.dailyNewKanji.count;

      expect(await controller.continuePastAllotment(), isNull);
      expect(controller.remainingToDraw, offer.count);

      final shown = <String>[];
      SessionSummary? summary;
      while (summary == null && shown.length < 40) {
        shown.add(controller.current!.id);
        summary = await good(controller);
      }

      expect(shown, offer.cards.map((card) => card.id));
      expect(summary!.canContinue, isFalse);
      expect(summary.practice, isNull);
      expect(summary.reviewedCount, 1 + offer.count);
      expect(progress.history.map((entry) => entry.cardId), [
        'planned',
        ...shown,
      ]);
      expect(progress.schedules['due0']!.lastReviewedAt, current);
      expect(progress.schedules.containsKey('unlearned'), isFalse);
      expect(progress.dailyNewKanji.count, daily);
    });

    test('stopping leaves the offered cards as they were', () async {
      final (controller, progress) = await open();
      final offer = (await good(controller))!.practice!;
      final before = {
        for (final card in offer.cards)
          card.id: progress.schedules[card.id]!.toJson(),
      };

      controller.completeHeldSession();

      for (final card in offer.cards) {
        expect(progress.schedules[card.id]!.toJson(), before[card.id]);
      }
      expect(progress.history.map((entry) => entry.cardId), ['planned']);
    });
  });

  group('screen', () {
    Future<List<bool?>> pump(WidgetTester tester, PracticeOffer offer) async {
      final results = <bool?>[];
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                results.add(
                  await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (_) => SessionCompleteScreen(
                        summary: SessionSummary(
                          duration: const Duration(minutes: 1),
                          reviewedCount: 8,
                          successfulCount: 7,
                          againCount: 1,
                          canContinue: true,
                          practice: offer,
                        ),
                      ),
                    ),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      return results;
    }

    final cards = [for (var i = 0; i < 12; i++) testCard('k$i')];

    testWidgets('shows the count, time and boost, and both choices', (
      tester,
    ) async {
      final results = await pump(
        tester,
        PracticeOffer(
          cards: cards,
          estimated: const Duration(seconds: 220),
          newKanji: boosted,
        ),
      );

      expect(find.text('Keep going?'), findsOneWidget);
      expect(
        find.text(
          'Do 12 more cards (about 4 minutes) to give tomorrow a boost.',
        ),
        findsOneWidget,
      );
      expect(find.text('+50%'), findsOneWidget);
      expect(find.text('new kanji learning speed tomorrow'), findsOneWidget);
      expect(find.text('stop now'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.widgetWithText(PrimaryButton, 'Optional practice'));
      await tester.pumpAndSettle();
      expect(results, [true]);

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SecondaryButton, 'No thanks'));
      await tester.pumpAndSettle();
      expect(results, [true, false]);
    });

    testWidgets('shows progress when one round is not enough', (tester) async {
      await pump(
        tester,
        PracticeOffer(
          cards: [cards.first],
          estimated: const Duration(seconds: 13),
          newKanji: const NewKanjiTomorrow(
            usual: 2,
            ifStopped: 0,
            ifPracticed: 0,
            catchUpShare: 0.2,
          ),
        ),
      );

      expect(
        find.text(
          'Do 1 more card (about 1 minute) to make room for more new kanji.',
        ),
        findsOneWidget,
      );
      expect(find.text('+20%'), findsOneWidget);
      expect(find.text('progress toward more new kanji'), findsOneWidget);
      expect(find.textContaining('tomorrow'), findsNothing);
    });
  });
}
