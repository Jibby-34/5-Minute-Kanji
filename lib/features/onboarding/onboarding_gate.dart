import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models/daily_goal.dart';
import '../../core/models/kanji_card.dart';
import '../../core/models/onboarding.dart';
import '../../core/navigation/app_routes.dart';
import '../../repositories/progress_repository.dart';
import '../../services/analytics/analytics_scope.dart';
import '../../services/analytics/onboarding_completion.dart';
import '../../services/curriculum/curriculum_access.dart';
import '../../services/curriculum/curriculum_products.dart';
import '../../services/experiments/experiments.dart';
import '../../services/notification_gateway.dart';
import '../../services/onboarding_service.dart';
import '../../services/placement_service.dart';
import '../../services/reminder_scheduler.dart';
import '../home/home_controller.dart';
import '../home/home_screen.dart';
import '../placement/placement_screen.dart';
import '../purchase/unlock_curriculum_screen.dart';
import '../review/review_screen.dart';
import 'about_you_screen.dart';
import 'daily_goal_screen.dart';
import 'first_session_complete_screen.dart';
import 'reminder_prompt_screen.dart';
import 'study_plan_screen.dart';
import 'welcome_screen.dart';

/// App root. Resumes the first-launch flow at whatever step it reached, and
/// renders Home for everyone who is past it.
///
/// The steps up to the daily goal replace Home; the first session and the
/// reminder question are routes pushed over it, so closing them leaves the
/// user in the app rather than stuck in onboarding.
class OnboardingGate extends StatefulWidget {
  const OnboardingGate({super.key});

  @override
  State<OnboardingGate> createState() => _OnboardingGateState();
}

class _OnboardingGateState extends State<OnboardingGate> {
  OnboardingStage? _stage;

  /// Guards the pushed steps so they are attempted at most once per launch.
  bool _followUpStarted = false;

  /// Keeps Home out of the tree for the frame before the first session is
  /// pushed over it.
  bool _holdHome = false;

  /// The plan to show between choosing a daily goal and the first lesson.
  /// Not a stored stage: reopening the app goes straight to the lesson.
  StudyPlanScreen? _plan;

  /// Kanji brought over from WaniKani or Anki.
  int _importedCount = 0;

  bool _starting = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  Future<void> _resolve() async {
    final onboarding = context.read<OnboardingService>();
    final placement = context.read<PlacementService>();
    var stage = OnboardingStage.completed;
    try {
      stage = await onboarding.resolveStage();
      if (stage == OnboardingStage.placementInProgress &&
          !await placement.isRequired()) {
        // Nothing left to place: don't hold the user on a test with no
        // questions.
        stage = await onboarding.advanceTo(OnboardingStage.placementCompleted);
      }
      if (stage == OnboardingStage.placementCompleted) {
        _importedCount = (await onboarding.startingKanji()).imported;
      }
    } catch (_) {
      // Never let a storage failure lock the user out of the app.
      stage = OnboardingStage.completed;
    }
    if (mounted && stage != OnboardingStage.completed) _reportStep(stage);
    _apply(stage);
  }

  /// The questions report their own pages. Later stages have events already.
  void _reportStep(OnboardingStage stage) {
    final step = switch (stage) {
      OnboardingStage.notStarted => 'welcome',
      OnboardingStage.placementInProgress => 'level',
      OnboardingStage.placementCompleted => 'daily_goal',
      _ => null,
    };
    if (step != null) readAnalytics(context).onboardingStepViewed(step: step);
  }

  Future<OnboardingStage> _advance(OnboardingStage stage) {
    return context.read<OnboardingService>().advanceTo(stage);
  }

  void _apply(OnboardingStage stage) {
    if (!mounted) return;
    setState(() {
      _stage = stage;
      _holdHome = stage == OnboardingStage.dailyGoalSelected;
    });
    _startFollowUp();
  }

  Future<void> _getStarted() async {
    if (_starting) return;
    _starting = true;
    readAnalytics(context).onboardingStarted();
    await _settleFreeLimit();
    if (!mounted) return;
    _apply(await _advance(OnboardingStage.aboutYou));
  }

  /// The number of free kanji is part of what a new learner is told, so it is
  /// fixed before the first screen that mentions it.
  Future<void> _settleFreeLimit() async {
    final experiments = readExperiments(context);
    final access = context.read<CurriculumAccess?>();
    if (access == null) return;
    try {
      await experiments.ready();
      await access.adoptFreeLimit(experiments.freeKanjiLimit ?? freeKanjiLimit);
    } catch (_) {
      // The usual number applies.
    }
  }

  Future<void> _finishAboutYou() async {
    final needsPlacement = await context.read<PlacementService>().isRequired();
    await _enter(
      needsPlacement
          ? OnboardingStage.placementInProgress
          : OnboardingStage.placementCompleted,
    );
  }

  Future<void> _finishPlacement() => _enter(OnboardingStage.placementCompleted);

  Future<void> _enter(OnboardingStage next) async {
    final stage = await _advance(next);
    if (!mounted) return;
    _reportStep(stage);
    _apply(stage);
  }

  /// A confirmed import has already stored schedules, so there is no level
  /// left to find. How much of it to review a day is still theirs to choose.
  Future<void> _finishImport() async {
    readAnalytics(context).onboardingImportCompleted();
    final starting = await context.read<OnboardingService>().startingKanji();
    if (!mounted) return;
    _importedCount = starting.imported;
    await _enter(OnboardingStage.placementCompleted);
  }

  Future<void> _selectGoal(DailyGoal goal) async {
    final onboarding = context.read<OnboardingService>();
    await onboarding.selectDailyGoal(goal);
    if (!mounted) return;
    final analytics = readAnalytics(context);
    analytics.onboardingGoalSelected(dailyGoalMinutes: goal.minutes);
    _refreshHome();

    final reason = await _reason();
    final starting = await onboarding.startingKanji();
    if (!mounted) return;
    final access = context.read<CurriculumAccess?>();
    analytics.onboardingStepViewed(step: 'plan');
    setState(() {
      _plan = StudyPlanScreen(
        minutes: goal.minutes,
        newPerDay: onboarding.newKanjiPerDayFor(goal),
        reason: reason,
        knownCount: starting.known,
        freeKanji: access == null || access.unlocked ? null : access.freeLimit,
        onBegin: _begin,
      );
    });
  }

  void _begin() {
    if (_plan == null) return;
    _plan = null;
    _apply(OnboardingStage.dailyGoalSelected);
  }

  Future<LearningReason?> _reason() async {
    try {
      return (await context.read<OnboardingService>().progress()).reason;
    } catch (_) {
      return null;
    }
  }

  /// Today's workload has changed. Deliberately not awaited: a reload also
  /// reschedules the daily reminder, and a slow notification stack must not
  /// hold up the next step.
  void _refreshHome() {
    context.read<HomeController>().load(showLoading: false);
  }

  /// Runs the steps that sit on top of Home: the first session, then the
  /// reminder question.
  void _startFollowUp() {
    final stage = _stage;
    if (_followUpStarted ||
        stage == null ||
        stage == OnboardingStage.completed ||
        !stage.isAtLeast(OnboardingStage.dailyGoalSelected)) {
      return;
    }
    _followUpStarted = true;
    _runFollowUp();
  }

  Future<void> _runFollowUp() async {
    try {
      if (_stage == OnboardingStage.dailyGoalSelected) {
        final cards = await _firstSessionCards();
        if (!mounted) return;

        if (cards.isNotEmpty) {
          await _pushFirstSession(cards);
          // The rest of the flow continues from the completion screen.
          return;
        }

        // Nothing is due and nothing new is left, so there is no first
        // session to run. Treat it as done instead of asking every launch.
        _apply(await _advance(OnboardingStage.firstSessionCompleted));
      }

      await _finishOnboarding();
    } catch (_) {
      // Whatever goes wrong, the user ends up in the app rather than in
      // front of a spinner.
      if (mounted) setState(() => _holdHome = false);
    }
  }

  Future<List<KanjiCard>> _firstSessionCards() async {
    try {
      return await context.read<HomeController>().cardsForSession();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _pushFirstSession(List<KanjiCard> cards) async {
    final home = context.read<HomeController>();
    final route = AppRoutes.session<void>(
      context,
      ReviewScreen(
        cards: cards,
        config: home.config,
        onSessionComplete: (summary, startOfDay) => FirstSessionCompleteScreen(
          summary: summary,
          startOfDay: startOfDay,
          onContinue: _afterFirstSession,
        ),
      ),
    );

    final analytics = readAnalytics(context);
    analytics.firstLessonStarted(availableCards: cards.length);
    final pushed = Navigator.of(context).push(route);
    // Home can come back now: the session covers it.
    setState(() => _holdHome = false);
    await pushed;
    if (mounted) _refreshHome();
  }

  /// Leaves the completion screen, asks about reminders, then makes the one
  /// day-one offer.
  Future<void> _afterFirstSession() async {
    readAnalytics(context).firstLessonCompleted();
    Navigator.of(context).popUntil((route) => route.isFirst);
    _refreshHome();
    _apply(await _advance(OnboardingStage.firstSessionCompleted));
    if (!mounted) return;
    await _finishOnboarding();
    if (!mounted) return;
    await _offerFullVersion();
  }

  /// Skippable, and only straight after the first lesson: onboarding is
  /// already recorded as finished, so a later launch never opens on it.
  /// Without a price from the store there is nothing to offer.
  Future<void> _offerFullVersion() async {
    final access = context.read<CurriculumAccess>();
    if (!access.isLoaded || access.unlocked || !access.priceLoaded) return;
    if (!readExperiments(context).dayOneOffer) return;
    final onboarding = context.read<OnboardingService>();
    final reason = await _reason();
    final starting = await onboarding.startingKanji();
    if (!mounted) return;
    await openPaywall(
      context,
      PaywallPlacement.dayOne,
      learner: PaywallLearner(reason: reason, importedCount: starting.imported),
    );
    if (mounted) _refreshHome();
  }

  Future<void> _finishOnboarding() async {
    if (!mounted) return;
    await _askAboutReminders();
    if (!mounted) return;
    await _reportOnboardingCompleted();
    _apply(await _advance(OnboardingStage.completed));
  }

  Future<void> _reportOnboardingCompleted() async {
    final analytics = readAnalytics(context);
    final progressRepository = context.read<ProgressRepository>();
    final placementService = context.read<PlacementService>();
    try {
      final settings = await progressRepository.getSettings();
      final placement = await placementService.progress();
      final details = OnboardingCompletion.assemble(
        dailyGoalMinutes: settings.dailyStudyMinutes,
        selfAssessment: placement.selfAssessment,
        estimatedLevel: placementService.lastEstimatedLevel,
      );
      analytics.onboardingCompleted(
        dailyGoalMinutes: details.dailyGoalMinutes,
        startingLevel: details.startingLevel,
        startingMethod: details.startingMethod,
      );
    } catch (_) {
      analytics.onboardingCompleted();
    }
  }

  /// Only worth asking when the OS has something left to grant.
  Future<void> _askAboutReminders() async {
    final scheduler = context.read<ReminderScheduler?>();
    if (scheduler == null) return;

    try {
      if (await scheduler.permission() == NotificationPermission.granted) {
        return;
      }
    } catch (_) {
      return;
    }
    if (!mounted) return;

    await showReminderPrompt(context);
  }

  @override
  Widget build(BuildContext context) {
    final stage = _stage;
    if (stage == null || _holdHome) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    if (_plan case final plan?) return plan;

    return switch (stage) {
      OnboardingStage.notStarted => WelcomeScreen(onGetStarted: _getStarted),
      OnboardingStage.aboutYou => AboutYouScreen(onDone: _finishAboutYou),
      OnboardingStage.placementInProgress => PlacementScreen(
        onFinished: _finishPlacement,
        skipResultsForNewLearner: true,
        onImported: _finishImport,
      ),
      OnboardingStage.placementCompleted => DailyGoalScreen(
        onSelected: _selectGoal,
        importedCount: _importedCount,
      ),
      OnboardingStage.dailyGoalSelected ||
      OnboardingStage.firstSessionCompleted ||
      OnboardingStage.completed => const HomeScreen(),
    };
  }
}
