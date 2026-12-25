import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fiveminutekanji/app.dart';
import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/handwriting.dart';
import 'package:fiveminutekanji/core/models/review.dart';
import 'package:fiveminutekanji/core/theme/app_theme.dart';
import 'package:fiveminutekanji/data/hardcoded_kanji_repository.dart';
import 'package:fiveminutekanji/data/shared_prefs_progress_repository.dart';
import 'package:fiveminutekanji/features/review/compare_body.dart';
import 'package:fiveminutekanji/features/review/review_controller.dart';
import 'package:fiveminutekanji/features/review/review_screen.dart';
import 'package:fiveminutekanji/features/review/widgets/handwriting_pad.dart';
import 'package:fiveminutekanji/features/stroke_order/kanji_stroke_animation.dart';
import 'package:fiveminutekanji/repositories/progress_repository.dart';
import 'package:fiveminutekanji/services/srs_engine.dart';
import 'package:fiveminutekanji/services/srs_scheduler.dart';
import 'package:fiveminutekanji/widgets/common_words_section.dart';
import 'package:fiveminutekanji/widgets/time_wheel_sheet.dart';

import 'support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 9, 2, 8);

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  void usePhoneViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  /// [text] on the card itself. Common words are left out, because a kanji can
  /// be one of its own words, and a word can share the card's meaning.
  Finder cardText(String text) => find.byElementPredicate((element) {
    final widget = element.widget;
    return widget is Text &&
        widget.data == text &&
        element.findAncestorWidgetOfExactType<CommonWordsSection>() == null;
  }, description: 'card text "$text"');

  testWidgets('first launch shows due reviews and start review', (
    tester,
  ) async {
    usePhoneViewport(tester);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const kanji = HardcodedKanjiRepository();
    final progress = SharedPrefsProgressRepository(prefs);
    final cards = await kanji.getAll();
    await progress.seedIfNeeded(cards.map((card) => card.id).toList());

    await completeOnboarding(progress);
    await tester.pumpWidget(
      FiveMinuteKanjiApp(kanjiRepository: kanji, progressRepository: progress),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            (widget.data == 'Good Morning' ||
                widget.data == 'Good Afternoon' ||
                widget.data == 'Good Evening'),
      ),
      findsOneWidget,
    );
    expect(find.text('Reviews'), findsOneWidget);
    expect(find.text('New kanji'), findsOneWidget);
    expect(find.text('study items today'), findsNothing);
    expect(find.text('Start Review'), findsOneWidget);
    expect(find.text('days studied'), findsOneWidget);
  });

  testWidgets('review flow shows meaning then another mixed card', (
    tester,
  ) async {
    usePhoneViewport(tester);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const kanji = HardcodedKanjiRepository();
    final progress = SharedPrefsProgressRepository(prefs);
    final cards = await kanji.getAll();
    await progress.seedIfNeeded(cards.map((card) => card.id).toList());
    final first = cards.first;
    final second = cards[1];

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ProgressRepository>.value(value: progress),
          Provider<SrsScheduler>.value(value: const SrsEngine()),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: ReviewScreen(
            cards: [first, second],
            config: const ReviewSessionConfig(
              duration: Duration(minutes: 5),
              maxCards: 5,
            ),
            clock: () => now,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(cardText(first.character), findsOneWidget);
    expect(find.text('Practice Writing'), findsOneWidget);
    expect(find.text(first.mnemonic), findsOneWidget);
    expect(find.text('Submit'), findsNothing);

    await tester.tap(find.text('Practice Writing'));
    await tester.pumpAndSettle();
    expect(cardText(first.character), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(cardText(second.character), findsOneWidget);
    expect(find.text('Practice Writing'), findsOneWidget);
    expect(find.text('Submit'), findsNothing);
    expect(find.text(first.character), findsNothing);
  });

  testWidgets('review cards show meaning then handwriting compare', (
    tester,
  ) async {
    usePhoneViewport(tester);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const kanji = HardcodedKanjiRepository();
    final progress = SharedPrefsProgressRepository(prefs);
    final cards = await kanji.getAll();
    await progress.seedIfNeeded(cards.map((card) => card.id).toList());
    final first = cards.first;
    await progress.saveSchedule(
      CardSchedule(
        cardId: first.id,
        state: CardLearningState.review,
        reviewCount: 1,
        correctCount: 1,
        incorrectCount: 0,
        dueAt: DateTime.now(),
        interval: SrsEngine.graduatingInterval,
        ease: 2.5,
        lastReviewedAt: DateTime.now(),
        consecutiveGoodCount: 1,
      ),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ProgressRepository>.value(value: progress),
          Provider<SrsScheduler>.value(value: const SrsEngine()),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: ReviewScreen(
            cards: [first],
            config: const ReviewSessionConfig(
              duration: Duration(minutes: 5),
              maxCards: 1,
            ),
            clock: () => now,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(cardText(first.keyword), findsOneWidget);
    expect(find.text(first.character), findsNothing);
    expect(find.text('What does this mean?'), findsNothing);
    expect(find.text('Reveal Answer'), findsNothing);
    expect(find.text('HARD'), findsNothing);
    expect(find.text('Submit'), findsOneWidget);
    expect(find.byTooltip('Close'), findsOneWidget);

    const submitted = HandwritingInput(
      strokes: [
        HandwritingStroke([StrokePoint(0.2, 0.25), StrokePoint(0.8, 0.75)]),
      ],
    );
    Provider.of<ReviewController>(
      tester.element(find.text('Submit')),
      listen: false,
    ).updateDrawing(submitted);

    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();

    expect(find.byType(CompareBody), findsOneWidget);
    expect(find.text('Your drawing'), findsOneWidget);
    expect(find.text('Correct'), findsOneWidget);
    expect(cardText(first.character), findsOneWidget);
    expect(cardText(first.keyword), findsOneWidget);
    expect(find.text(first.mnemonic), findsOneWidget);
    expect(find.text('Mnemonic'), findsNothing);
    expect(find.byTooltip('Replay stroke order'), findsOneWidget);
    expect(find.byType(HandwritingPad), findsOneWidget);
    expect(find.byType(KanjiStrokeAnimation), findsOneWidget);
    expect(
      tester.widget<HandwritingPad>(find.byType(HandwritingPad)).readOnly,
      isTrue,
    );
    expect(
      tester.widget<HandwritingPad>(find.byType(HandwritingPad)).value.strokes,
      hasLength(submitted.strokes.length),
    );
    expect(
      tester.widget<HandwritingPad>(find.byType(HandwritingPad)).value.isEmpty,
      isFalse,
    );
    expect(find.text('Good'), findsOneWidget);
    expect(find.text('Again'), findsOneWidget);
    expect(find.text('HARD'), findsNothing);

    await tester.tap(find.byTooltip('Replay stroke order'));
    await tester.pump();
    expect(find.byType(CompareBody), findsOneWidget);
    expect(find.byType(KanjiStrokeAnimation), findsOneWidget);
    expect(find.text('Again'), findsOneWidget);

    await tester.tap(find.text('Good'));
    await tester.pumpAndSettle();

    expect(find.text("You're done for today!"), findsOneWidget);
  });

  testWidgets('finishing a session persists progress and streak', (
    tester,
  ) async {
    usePhoneViewport(tester);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const kanji = HardcodedKanjiRepository();
    final progress = SharedPrefsProgressRepository(prefs);
    final cards = await kanji.getAll();
    await progress.seedIfNeeded(cards.map((card) => card.id).toList());
    final first = cards.first;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ProgressRepository>.value(value: progress),
          Provider<SrsScheduler>.value(value: const SrsEngine()),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: ReviewScreen(
            cards: [first],
            config: const ReviewSessionConfig(
              duration: Duration(minutes: 5),
              maxCards: 1,
            ),
            clock: () => now,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Practice Writing'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Good'));
    await tester.pumpAndSettle();

    expect(find.text("You're done for today!"), findsOneWidget);
    expect(find.text('kanji reviewed'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);

    final schedule = await progress.getSchedule(first.id);
    // A first Good after Learn waits for the next-day FSRS learning step.
    expect(schedule?.state, CardLearningState.learning);
    expect(schedule!.dueAt.isAfter(now), isTrue);
    expect((await progress.getStreak()).current, 1);

    await tester.tap(find.text('Done'));
    await completeOnboarding(progress);
    await tester.pumpWidget(
      FiveMinuteKanjiApp(kanjiRepository: kanji, progressRepository: progress),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Reviews'), findsOneWidget);
    expect(find.text('1'), findsWidgets);
    expect(find.text('day studied'), findsOneWidget);
  });

  testWidgets('caught-up home shows an empty state instead of a session', (
    tester,
  ) async {
    usePhoneViewport(tester);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const kanji = HardcodedKanjiRepository();
    final progress = SharedPrefsProgressRepository(prefs);
    final cards = await kanji.getAll();
    final later = DateTime.now().add(const Duration(days: 2));
    for (final card in cards) {
      await progress.saveSchedule(
        CardSchedule(
          cardId: card.id,
          state: CardLearningState.review,
          reviewCount: 1,
          correctCount: 1,
          incorrectCount: 0,
          dueAt: later,
          interval: const Duration(days: 2),
          ease: 2.5,
        ),
      );
    }

    await completeOnboarding(progress);
    await tester.pumpWidget(
      FiveMinuteKanjiApp(kanjiRepository: kanji, progressRepository: progress),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('0'), findsWidgets);
    expect(find.text('Reviews'), findsNothing);
    expect(find.text("You're done for today!"), findsOneWidget);
    expect(find.text('Start Review'), findsNothing);
    expect(find.text('Practice Anyway'), findsNothing);
    expect(find.text('Study Anyway'), findsNothing);
  });

  testWidgets('progress survives a new repository instance after learn', (
    tester,
  ) async {
    usePhoneViewport(tester);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const kanji = HardcodedKanjiRepository();
    final progress = SharedPrefsProgressRepository(prefs);
    final cards = await kanji.getAll();
    await progress.seedIfNeeded(cards.map((card) => card.id).toList());
    final first = cards.first;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ProgressRepository>.value(value: progress),
          Provider<SrsScheduler>.value(value: const SrsEngine()),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: ReviewScreen(
            cards: [first],
            config: const ReviewSessionConfig(
              duration: Duration(minutes: 5),
              maxCards: 1,
            ),
            clock: () => now,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Practice Writing'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    final restarted = SharedPrefsProgressRepository(prefs);
    final schedule = await restarted.getSchedule(first.id);
    expect(schedule?.state, CardLearningState.learning);
    expect(schedule?.reviewCount, 0);
    expect(schedule!.dueAt, now.add(SrsEngine.newLearnInterval));
    expect(schedule.isDueAt(now), isFalse);
    expect((await restarted.getDailyNewKanji()).count, 1);
    expect((await restarted.getStreak()).current, 1);

    await completeOnboarding(restarted);
    await tester.pumpWidget(
      FiveMinuteKanjiApp(kanjiRepository: kanji, progressRepository: restarted),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Reviews'), findsOneWidget);
    expect(find.text('Start Review'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('day studied'), findsOneWidget);
  });

  testWidgets('settings screen shows new-kanji limit and a workload estimate', (
    tester,
  ) async {
    usePhoneViewport(tester);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const kanji = HardcodedKanjiRepository();
    final progress = SharedPrefsProgressRepository(prefs);
    final cards = await kanji.getAll();
    await progress.seedIfNeeded(cards.map((card) => card.id).toList());

    await completeOnboarding(progress);
    await tester.pumpWidget(
      FiveMinuteKanjiApp(kanjiRepository: kanji, progressRepository: progress),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('Daily study time'), findsOneWidget);
    expect(find.textContaining('due kanji'), findsNothing);
    expect(find.text('5 minutes'), findsOneWidget);
    expect(find.text('Automatic new kanji'), findsOneWidget);
    expect(find.text('New kanji per day'), findsNothing);
    expect(find.text('Start of day'), findsOneWidget);
    expect(find.text('4:00 AM'), findsOneWidget);

    await tester.ensureVisible(find.text('4:00 AM'));
    await tester.tap(find.text('4:00 AM'));
    await tester.pumpAndSettle();
    expect(find.byType(TimeWheelSheet), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Reviews'), findsOneWidget);
  });
}
