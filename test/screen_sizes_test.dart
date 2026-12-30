// Lays every screen out on phones, tablets and large text, and fails on any
// layout error such as an overflow. Add new screens to the list below.
import 'package:fiveminutekanji/app.dart';
import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/kanji_card.dart';
import 'package:fiveminutekanji/core/models/kanji_status.dart';
import 'package:fiveminutekanji/core/models/onboarding.dart';
import 'package:fiveminutekanji/core/models/practice_offer.dart';
import 'package:fiveminutekanji/core/models/review.dart';
import 'package:fiveminutekanji/core/navigation/app_navigator.dart';
import 'package:fiveminutekanji/data/hardcoded_kanji_repository.dart';
import 'package:fiveminutekanji/features/import/screens/import_screen.dart';
import 'package:fiveminutekanji/features/import/widgets/import_source_card.dart';
import 'package:fiveminutekanji/features/kanji_list/kanji_detail_screen.dart';
import 'package:fiveminutekanji/features/kanji_list/kanji_list_screen.dart';
import 'package:fiveminutekanji/features/onboarding/daily_goal_screen.dart';
import 'package:fiveminutekanji/features/onboarding/first_session_complete_screen.dart';
import 'package:fiveminutekanji/features/onboarding/reminder_prompt_screen.dart';
import 'package:fiveminutekanji/features/onboarding/welcome_screen.dart';
import 'package:fiveminutekanji/features/placement/placement_screen.dart';
import 'package:fiveminutekanji/features/purchase/unlock_curriculum_screen.dart';
import 'package:fiveminutekanji/features/review/review_screen.dart';
import 'package:fiveminutekanji/features/session_complete/keep_going_screen.dart';
import 'package:fiveminutekanji/features/session_complete/session_complete_screen.dart';
import 'package:fiveminutekanji/features/settings/open_source_licenses_screen.dart';
import 'package:fiveminutekanji/features/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import 'package:fiveminutekanji/features/onboarding/about_you_screen.dart';
import 'package:fiveminutekanji/features/onboarding/study_plan_screen.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_access.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_billing.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_products.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_repository.dart';
import 'package:fiveminutekanji/services/experiments/experiments.dart';

import 'support/fakes.dart';

const sizes = <String, (Size, double)>{
  'w320': (Size(320, 568), 1),
  'se': (Size(375, 667), 1),
  'tall': (Size(390, 844), 1),
  'big13': (Size(375, 667), 1.3),
  'big20': (Size(375, 667), 2.0),
  'ipad': (Size(768, 1024), 1),
  'land': (Size(1024, 768), 1),
};

const _aboutYou = <String, OnboardingProgress>{
  'about_reason': OnboardingProgress(stage: OnboardingStage.completed),
  'about_obstacle': OnboardingProgress(
    stage: OnboardingStage.completed,
    reason: LearningReason.jlpt,
  ),
  'about_answer': OnboardingProgress(
    stage: OnboardingStage.completed,
    reason: LearningReason.jlpt,
    obstacle: StudyObstacle.time,
  ),
};

class _AllPlans extends UnavailableCurriculumBilling {
  const _AllPlans();

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<CurriculumCatalog> loadCatalog() async => const CurriculumCatalog(
    lifetime: CurriculumProduct(
      id: fullCurriculumUnlock,
      price: 'Rp 1.599.000,00',
      raw: Object(),
      amount: 1599000,
      currency: 'IDR',
    ),
    monthly: CurriculumProduct(
      id: fullCurriculumMonthly,
      price: 'Rp 109.000,00',
      raw: Object(),
      amount: 109000,
      currency: 'IDR',
    ),
    yearly: CurriculumProduct(
      id: fullCurriculumYearly,
      price: 'Rp 629.000,00',
      raw: Object(),
      amount: 629000,
      currency: 'IDR',
    ),
  );
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late List<KanjiCard> deck;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;
    deck = await const HardcodedKanjiRepository().getAll();
  });

  final now = DateTime.now();

  // The wordiest card in the deck.
  int weight(KanjiCard c) =>
      c.mnemonic.length +
      c.keyword.length * 3 +
      c.commonWords.fold<int>(
        0,
        (n, w) => n + w.meaning.length + w.word.length * 2 + w.reading.length,
      );

  KanjiCard longest() => deck.reduce((a, b) => weight(a) >= weight(b) ? a : b);

  Future<void> push(WidgetTester tester, Widget screen) async {
    AppNavigator.key.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => screen),
    );
    await settle(tester);
  }

  Widget review(KanjiCard card) =>
      ReviewScreen(cards: [card], config: ReviewSessionConfig.fiveMinute);

  final summary = SessionSummary(
    duration: const Duration(minutes: 4, seconds: 50),
    reviewedCount: 128,
    successfulCount: 120,
    againCount: 8,
  );

  final screens = <String, Future<void> Function(WidgetTester)>{
    'home': (t) async {},
    'settings': (t) => push(t, const SettingsScreen()),
    'licenses': (t) => push(t, const OpenSourceLicensesScreen()),
    'welcome': (t) => push(t, WelcomeScreen(onGetStarted: () {})),
    for (final page in _aboutYou.keys)
      page: (t) => push(t, AboutYouScreen(onDone: () async {})),
    'goal': (t) => push(t, DailyGoalScreen(onSelected: (_) async {})),
    'goal_import': (t) =>
        push(t, DailyGoalScreen(onSelected: (_) async {}, importedCount: 1240)),
    'plan': (t) => push(
      t,
      StudyPlanScreen(
        minutes: 30,
        newPerDay: 14,
        reason: LearningReason.living,
        knownCount: 1240,
        freeKanji: 40,
        onBegin: () {},
      ),
    ),
    'reminder': (t) => push(t, ReminderPromptScreen(onDone: () {})),
    'first_done': (t) => push(
      t,
      FirstSessionCompleteScreen(summary: summary, onContinue: () {}),
    ),
    'done': (t) => push(t, SessionCompleteScreen(summary: summary)),
    'keep_going': (t) => push(
      t,
      Scaffold(
        body: KeepGoingScreen(
          offer: PracticeOffer(
            cards: deck.take(120).toList(),
            estimated: const Duration(minutes: 25),
            newKanji: const NewKanjiTomorrow(
              usual: 16,
              ifStopped: 10,
              ifPracticed: 16,
            ),
          ),
          onOfferPracticeChanged: (_) {},
        ),
      ),
    ),
    'list': (t) => push(t, const KanjiListScreen()),
    'detail': (t) => push(
      t,
      KanjiDetailScreen(card: longest(), status: KanjiProgressStatus.tricky),
    ),
    'learn': (t) => push(t, review(longest())),
    'practice': (t) async {
      await push(t, review(longest()));
      await t.tap(find.text('Practice Writing'));
      await settle(t);
    },
    'recall': (t) async => push(t, review(deck[1])),
    'compare_first': (t) async {
      await push(t, review(longest()));
      await t.tap(find.text('Submit'));
      await settle(t);
    },
    'compare': (t) async {
      await push(t, review(longest()));
      await t.tap(find.text('Submit'));
      await settle(t);
    },
    'placement': (t) => push(t, PlacementScreen(onFinished: () {})),
    for (final placement in PaywallPlacement.values)
      'unlock_${placement.name}': (t) =>
          push(t, UnlockCurriculumScreen(placement: placement)),
    // Every plan on sale, with prices as long as they get.
    for (final layout in PaywallLayout.values)
      'plans_${layout.name}': (t) => push(
        t,
        MultiProvider(
          providers: [
            Provider<Experiments>.value(
              value: Experiments(
                stored:
                    '{"round":0,"values":{"paywall_layout":"${layout.key}"}}',
              ),
            ),
            ChangeNotifierProvider(
              create: (_) => CurriculumAccess(
                progressRepository: MemoryProgressRepository(),
                repository: MemoryCurriculumRepository(),
                billing: const _AllPlans(),
              )..load(),
            ),
          ],
          child: const UnlockCurriculumScreen(
            placement: PaywallPlacement.dayOne,
            learner: PaywallLearner(
              reason: LearningReason.reading,
              importedCount: 1240,
            ),
          ),
        ),
      ),
    'import': (t) => push(t, const ImportScreen()),
    'import_details': (t) async {
      await push(t, const ImportScreen());
      await t.tap(find.byType(ImportSourceCard).first);
      await settle(t);
    },
  };

  for (final size in sizes.entries) {
    for (final screen in screens.entries) {
      testWidgets('${screen.key} ${size.key}', (tester) async {
        final (dimensions, scale) = size.value;
        tester.view.physicalSize = dimensions;
        tester.view.devicePixelRatio = 1;
        if (dimensions.height > 800) {
          tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
          tester.view.viewPadding = const FakeViewPadding(top: 47, bottom: 34);
        }
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final problems = <String>{};
        final previous = FlutterError.onError;
        FlutterError.onError = (details) {
          final text = details.toString();
          if (text.contains('google_fonts') || text.contains('GoogleFonts')) {
            return;
          }
          final where = RegExp(r'file:///\S+/lib/(\S+)').firstMatch(text);
          problems.add(
            '${details.exceptionAsString().split('\n').first} '
            '${where?.group(1) ?? ''}',
          );
        };

        final progress = MemoryProgressRepository();
        final compareNormal = screen.key == 'compare';
        final reviewing =
            compareNormal ||
            screen.key == 'compare_first' ||
            screen.key == 'recall';
        if (reviewing) {
          for (final card in [longest(), deck[1]]) {
            progress.schedules[card.id] = CardSchedule(
              cardId: card.id,
              state: CardLearningState.review,
              reviewCount: 2,
              correctCount: 2,
              incorrectCount: 0,
              dueAt: now,
              interval: const Duration(days: 4),
              ease: 2.5,
              lastReviewedAt: now.subtract(const Duration(days: 4)),
              consecutiveGoodCount: 2,
            );
          }
        }
        await completeOnboarding(progress);
        if (_aboutYou[screen.key] case final answers?) {
          await progress.saveOnboarding(answers);
        } else if (screen.key != 'compare_first') {
          await progress.saveOnboarding(
            const OnboardingProgress(
              stage: OnboardingStage.completed,
              seenHints: {...OnboardingHint.values},
            ),
          );
        }

        try {
          await tester.pumpWidget(
            FiveMinuteKanjiApp(
              kanjiRepository: const HardcodedKanjiRepository(),
              progressRepository: progress,
            ),
          );
          await settle(tester);
          await screen.value(tester);
        } catch (e) {
          problems.add('THREW ${e.toString().split('\n').take(3).join(' ')}');
        } finally {
          FlutterError.onError = previous;
        }
        tester.takeException();
        expect(problems, isEmpty);
      });
    }
  }
}
