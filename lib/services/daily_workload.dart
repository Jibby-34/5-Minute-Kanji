import 'dart:math' as math;

import '../core/models/card_schedule.dart';
import '../core/models/daily_session_plan.dart';
import '../core/models/kanji_card.dart';
import '../core/models/practice_offer.dart';
import '../core/models/progress.dart';
import '../core/models/review.dart';
import '../core/models/start_of_day.dart';
import '../core/models/study_allocation.dart';
import '../core/models/study_day_type.dart';
import '../repositories/kanji_repository.dart';
import '../repositories/progress_repository.dart';
import 'analytics/analytics_service.dart';
import 'auto_new_cards.dart';
import 'card_priority_scorer.dart';
import 'card_time_estimator.dart';
import 'clock_repair.dart';
import 'curriculum/curriculum_access.dart';
import 'curriculum_priority_service.dart';
import 'due_card_selector.dart';
import 'new_card_target.dart';
import 'reinforcement_day.dart';
import 'review_load_forecast.dart' show calendarDaysBetween;
import 'session_planner.dart';
import 'srs_engine.dart';
import 'tricky_returns.dart';

/// One reading of what is left in the current study day.
///
/// The Home screen and the daily reminder both render this snapshot, so the
/// two can never disagree about the day's workload. [sessionCards] is the
/// time-budgeted recommendation, not every eligible card.
class DailyWorkload {
  const DailyWorkload({
    required this.dueCount,
    required this.newRemainingToday,
    required this.estimatedMinutes,
    required this.startOfDay,
    this.nextReviewAt,
    this.sessionCards = const [],
    this.overflowCards = const [],
    this.extraNewCards = const [],
    this.recommendedComplete = false,
    this.tomorrowReviews = 0,
    this.tomorrowNew = 0,
    this.plannedRemaining,
    this.studyItemCount = 0,
    this.allocation = StudyAllocation.empty,
    this.dayType = StudyDayType.normal,
  });

  static const empty = DailyWorkload(
    dueCount: 0,
    newRemainingToday: 0,
    estimatedMinutes: 0,
    startOfDay: StartOfDay.defaults,
  );

  final int dueCount;

  /// New kanji still left in today's allowance.
  final int newRemainingToday;

  /// Ceiled minutes for the recommended sitting. Reminders still use this.
  /// Home shows [allocation], whose seconds add up without that rounding.
  final int estimatedMinutes;

  final StartOfDay startOfDay;
  final DateTime? nextReviewAt;

  /// Cards the normal sitting would draw from.
  final List<KanjiCard> sessionCards;

  /// Eligible cards that did not fit the normal sitting, priority order.
  ///
  /// Empty until the recommended sitting is finished.
  final List<KanjiCard> overflowCards;

  /// New kanji past today's allowance, offered once nothing else is left.
  ///
  /// Empty while any work remains, on a Reinforcement Day, while overdue
  /// reviews are holding the target down, and after
  /// [DailyWorkloadService.maxExtraNewPerDay] have been taken.
  final List<KanjiCard> extraNewCards;

  /// The user finished today's recommended sitting.
  final bool recommendedComplete;

  /// Reviews and new kanji the next study day's sitting is expected to hold,
  /// not everything that will be due. An estimate: more study today, a changed
  /// setting or a missed day alters it. Set only once [recommendedComplete].
  final int tomorrowReviews;
  final int tomorrowNew;

  /// When set, Home and reminders count the planned sitting rather than
  /// every due or new card. Null keeps the older count for callers that
  /// build a workload by hand.
  final int? plannedRemaining;

  /// Card showings in today's sitting. A review counts once. A new kanji
  /// counts twice, because the sitting introduces it and then retrieves it.
  final int studyItemCount;

  /// Review cards and new kanji in the recommended sitting, with the seconds
  /// each group reserves. Empty once that sitting is finished.
  final StudyAllocation allocation;

  /// Day type stored with today's plan. A Reinforcement Day plans no new kanji.
  final StudyDayType dayType;

  bool get isCaughtUp => dueCount == 0 && newRemainingToday == 0;

  bool get studyAnywayAvailable =>
      recommendedComplete && overflowCards.isNotEmpty;

  bool get usesPlannedSession =>
      recommendedComplete || plannedRemaining != null;

  /// True when the headline count refers to new kanji rather than reviews.
  /// Mirrors how Home picks its wording for workloads built without a plan.
  bool get countsNewKanji => newRemainingToday > 0;

  /// The number Home and the reminder treat as today's work.
  int get remainingCount {
    if (recommendedComplete) return 0;
    if (plannedRemaining != null) return plannedRemaining!;
    return countsNewKanji ? newRemainingToday : dueCount;
  }
}

/// Computes the day's workload from progress + settings.
///
/// SRS still decides which encountered cards are eligible. Today's new kanji,
/// already limited to the daily allowance and ordered by
/// [CurriculumPriorityService], are always part of the sitting. The session
/// planner then fills any time that remains with reviews.
class DailyWorkloadService {
  const DailyWorkloadService({
    required this.kanjiRepository,
    required this.progressRepository,
    this.selector = const DueCardSelector(),
    this.scorer = const CardPriorityScorer(),
    this.timeEstimator = const CardTimeEstimator(),
    this.planner = const SessionPlanner(),
    this.dayPolicy = const ReinforcementDayPolicy(),
    this.newCardPolicy = const NewCardTargetPolicy(),
    this.newCardGuarantee = NewCardGuarantee.standard,
    this.autoNewCards = const AutoNewCardPolicy(),
    this.srsEngine = const SrsEngine(),
    this.curriculumAccess,
    this.analytics,
  });

  /// New kanji in one optional extra sitting.
  static const extraNewPerSitting = 2;

  /// Most optional new kanji in one study day. Every extra kanji comes back
  /// as reviews, so an eager first evening must not bury the following days.
  static const maxExtraNewPerDay = 4;

  /// Extras are offered only on a learner's first study days. They exist to
  /// fill the short, review-free first sessions; later, every extra kanji
  /// only adds reviews to days that already have them.
  static const extraNewStudyDays = 3;

  final KanjiRepository kanjiRepository;
  final ProgressRepository progressRepository;
  final DueCardSelector selector;
  final CardPriorityScorer scorer;
  final CardTimeEstimator timeEstimator;
  final SessionPlanner planner;
  final SrsEngine srsEngine;

  /// Recall thresholds for a Reinforcement Day. The estimator is [scorer]'s.
  final ReinforcementDayPolicy dayPolicy;

  /// Lowers a fixed new-kanji count while reviews are overdue.
  final NewCardTargetPolicy newCardPolicy;

  /// Keeps an occasional new kanji coming under a fixed count too. The
  /// automatic policy holds its own.
  final NewCardGuarantee newCardGuarantee;

  /// Chooses the new-kanji count when the learner has not fixed one.
  final AutoNewCardPolicy autoNewCards;

  /// When set, new kanji stop at the number the free trial has left.
  final CurriculumAccess? curriculumAccess;

  /// Reports a Reinforcement Day when a new plan is saved as one.
  final AnalyticsService? analytics;

  /// Recall probabilities for cards due today.
  ///
  /// Reads the queue and does not save a plan, a schedule, a setting, or
  /// trial progress. The debugger predicts from this sample.
  Future<List<double>> dueRecallProbabilities({required DateTime now}) async {
    final cards = await kanjiRepository.getAll();
    final schedules = await progressRepository.getSchedules();
    final settings = await progressRepository.getSettings();
    now = _onOpenSessionDay(now, settings.startOfDay);
    return dayPolicy.recallProbabilities(
      cards: cards,
      schedules: schedules,
      now: now,
      startOfDay: settings.startOfDay,
      recall: scorer.recall,
      dueCards: selector,
    );
  }

  /// What the automatic new-kanji count would be worked out from right now.
  ///
  /// Reads only. The debugger tunes its own copy of the policy with this.
  Future<AutoNewCardInputs> autoNewCardInputs({required DateTime now}) async {
    final settings = await progressRepository.getSettings();
    final schedules = await progressRepository.getSchedules();
    now = _onOpenSessionDay(now, settings.startOfDay);
    return AutoNewCardInputs(
      schedules: schedules.values.toList(),
      now: now,
      startOfDay: settings.startOfDay,
      dailyGoal: Duration(minutes: settings.dailyStudyMinutes),
      estimator: await _estimator(),
      history: await progressRepository.getHistory(),
      daysSinceNewKanji: await _daysSinceNewKanji(now, settings.startOfDay),
    );
  }

  Future<DailyWorkload> read({required DateTime now}) async {
    final cards = await kanjiRepository.getAll();
    final settings = await progressRepository.getSettings();
    await repairFutureSchedules(progressRepository, now: now);
    // A sitting still on screen keeps yesterday's plan. Leaving it clears the
    // hold, and this read then builds the new day.
    now = _onOpenSessionDay(now, settings.startOfDay);
    final schedules = await _liveSchedules(now);
    final dayBoundary = settings.startOfDay;
    final daily = (await progressRepository.getDailyNewKanji()).forDay(
      now,
      startOfDay: dayBoundary,
    );
    final unencountered = selector.countNew(cards: cards, schedules: schedules);
    // A returning tricky kanji is not part of the new-kanji allowance.
    final returning = _countReturning(cards, schedules);
    final due = selector.countDue(
      cards: cards,
      schedules: schedules,
      now: now,
      startOfDay: dayBoundary,
    );
    final allowNew = await _allowsNewKanji();
    final estimator = await _estimator();
    final studyDate = dayBoundary.studyDate(now);
    final stored = _withoutStalePlan(
      await progressRepository.getDailySessionPlan(),
      cards: cards,
      schedules: schedules,
      dueCount: due,
    );
    final newCardTarget = await _newCardTarget(
      stored: stored,
      studyDate: studyDate,
      settings: settings,
      allowNew: allowNew,
      cards: cards,
      schedules: schedules,
      now: now,
      estimator: estimator,
    );
    final freeLeft = curriculumAccess?.newKanjiLeft ?? unencountered;
    final remainingNew = allowNew
        ? [
            unencountered - returning,
            daily.remainingAllowance(newCardTarget),
            freeLeft,
          ].reduce(math.min)
        : 0;
    final curriculum = CurriculumPriorityService(cards);
    final knownCardIds = {
      for (final card in cards)
        if (!selector.isNew(schedules[card.id])) card.id,
    };
    final compareNewCards = curriculum.comparer(
      mode: settings.curriculumMode,
      knownCardIds: knownCardIds,
    );
    final day = _resolveDay(
      stored: stored,
      studyDate: studyDate,
      settings: settings,
      startOfDay: dayBoundary,
      allowNew: allowNew,
      remainingNew: remainingNew,
      cards: cards,
      schedules: schedules,
      now: now,
    );
    final candidates = _candidates(
      cards: cards,
      schedules: schedules,
      now: now,
      startOfDay: dayBoundary,
      maxNewCards: day.maxNewCards,
      compareNewCards: compareNewCards,
      estimator: estimator,
    );
    final planMatches = day.matches;

    final List<KanjiCard> session;
    final List<KanjiCard> overflow;
    final bool complete;
    final Duration estimated;

    if (planMatches) {
      final outstanding = _outstanding(stored, candidates);
      final finished =
          stored.completed ||
          (stored.cardIds.isNotEmpty && outstanding.isEmpty);
      if (finished) {
        complete = true;
        session = const [];
        overflow = _byPriority(candidates);
        estimated = Duration.zero;
        if (!stored.completed) {
          await progressRepository.saveDailySessionPlan(
            stored.copyWith(completed: true),
          );
        }
      } else {
        complete = false;
        session = outstanding;
        overflow = const [];
        estimated = _estimateCards(outstanding, candidates);
      }
    } else {
      final planned = planner.plan(
        candidates: candidates,
        budget: Duration(minutes: settings.dailyStudyMinutes),
        maxNewCards: day.maxNewCards,
        compareNewCards: compareNewCards,
      );
      final next = DailySessionPlan(
        studyDate: studyDate,
        budgetMinutes: settings.dailyStudyMinutes,
        newKanjiPerDay: settings.newKanjiPlanKey,
        startOfDay: dayBoundary,
        curriculumMode: settings.curriculumMode,
        allowsNewKanji: allowNew,
        dayType: day.dayType,
        reinforcementRun: day.dayType == StudyDayType.reinforcement
            ? _reinforcementRunBefore(stored, studyDate) + 1
            : _reinforcementRunBefore(stored, studyDate),
        newCardTarget: newCardTarget,
        extensionSeconds: planned.extension.inSeconds,
        cardIds: planned.selected
            .map((candidate) => candidate.card.id)
            .toList(),
      );
      await progressRepository.saveDailySessionPlan(next);
      _reportReinforcementDay(day);
      complete = false;
      session = planned.selected.map((candidate) => candidate.card).toList();
      overflow = const [];
      estimated = planned.estimated;
    }

    final extraNew = <KanjiCard>[];
    if (complete &&
        overflow.isEmpty &&
        remainingNew == 0 &&
        day.dayType == StudyDayType.normal &&
        allowNew &&
        newCardTarget > 0 &&
        (settings.autoNewKanji || newCardTarget >= settings.newKanjiPerDay) &&
        (await progressRepository.getStreak()).studyDays <= extraNewStudyDays) {
      final extraLeft = newCardTarget + maxExtraNewPerDay - daily.count;
      final take = [extraNewPerSitting, extraLeft, freeLeft].reduce(math.min);
      if (take > 0) {
        final news = [
          for (final card in cards)
            if (selector.isNew(schedules[card.id]) &&
                !selector.isPaused(schedules[card.id]) &&
                !(schedules[card.id]?.returningFromTricky ?? false))
              card,
        ]..sort(compareNewCards);
        extraNew.addAll(news.take(take));
      }
    }

    var tomorrowReviews = 0;
    var tomorrowNew = 0;
    if (complete) {
      final tomorrow = dayBoundary.startOfNextStudyDay(now);
      final newCards = allowNew
          ? await _newKanjiOn(
              tomorrow,
              settings: settings,
              cards: cards,
              schedules: schedules,
              estimator: estimator,
              stored: stored,
              available: math.min(unencountered - returning, freeLeft),
            )
          : 0;
      final preview = planner
          .plan(
            candidates: _candidates(
              cards: cards,
              schedules: schedules,
              now: tomorrow,
              startOfDay: dayBoundary,
              maxNewCards: newCards,
              compareNewCards: compareNewCards,
              estimator: estimator,
            ),
            budget: Duration(minutes: settings.dailyStudyMinutes),
            maxNewCards: newCards,
            compareNewCards: compareNewCards,
          )
          .selected;
      // Kanji back from a rest are not new, so they count with the reviews.
      tomorrowNew = preview
          .where((candidate) => candidate.isNew && !candidate.mustInclude)
          .length;
      tomorrowReviews = preview.length - tomorrowNew;
    }

    return DailyWorkload(
      extraNewCards: extraNew,
      tomorrowReviews: tomorrowReviews,
      tomorrowNew: tomorrowNew,
      dueCount: due,
      newRemainingToday: remainingNew,
      estimatedMinutes: estimatedMinutesFor(estimated),
      startOfDay: dayBoundary,
      nextReviewAt: _nextReviewAt(
        cards: cards,
        schedules: schedules,
        now: now,
        settings: settings,
        dueCount: due,
        unencountered: unencountered,
        remainingNew: day.maxNewCards + returning,
        allowNewKanji: allowNew,
      ),
      sessionCards: session,
      overflowCards: overflow,
      recommendedComplete: complete,
      plannedRemaining: session.length,
      studyItemCount: _studyItemCount(session, candidates),
      allocation: _allocation(session, candidates),
      dayType: day.dayType,
    );
  }

  /// Eligible cards for today, highest priority first.
  ///
  /// This is the same ranking Study Anyway uses once the planned sitting is
  /// finished. A card is included only when today's SRS rules already allow
  /// it: a review available today, or a new kanji still inside the daily
  /// allowance. A Reinforcement Day leaves the new kanji out. Cards already
  /// chosen for the open sitting stay in this list until their schedules
  /// change; the session drops those itself.
  Future<List<KanjiCard>> eligibleByPriority({required DateTime now}) async {
    final cards = await kanjiRepository.getAll();
    final settings = await progressRepository.getSettings();
    now = _onOpenSessionDay(now, settings.startOfDay);
    final schedules = await _liveSchedules(now);
    final dayBoundary = settings.startOfDay;
    final daily = (await progressRepository.getDailyNewKanji()).forDay(
      now,
      startOfDay: dayBoundary,
    );
    final allowNew = await _allowsNewKanji();
    final estimator = await _estimator();
    final stored = await progressRepository.getDailySessionPlan();
    final newCardTarget = await _newCardTarget(
      stored: stored,
      studyDate: dayBoundary.studyDate(now),
      settings: settings,
      allowNew: allowNew,
      cards: cards,
      schedules: schedules,
      now: now,
      estimator: estimator,
    );
    final unencountered = selector.countNew(cards: cards, schedules: schedules);
    final remainingNew = allowNew
        ? [
            unencountered - _countReturning(cards, schedules),
            daily.remainingAllowance(newCardTarget),
            curriculumAccess?.newKanjiLeft ?? unencountered,
          ].reduce(math.min)
        : 0;
    final curriculum = CurriculumPriorityService(cards);
    final knownCardIds = {
      for (final card in cards)
        if (!selector.isNew(schedules[card.id])) card.id,
    };
    final day = _resolveDay(
      stored: stored,
      studyDate: dayBoundary.studyDate(now),
      settings: settings,
      startOfDay: dayBoundary,
      allowNew: allowNew,
      remainingNew: remainingNew,
      cards: cards,
      schedules: schedules,
      now: now,
    );
    return _byPriority(
      _candidates(
        cards: cards,
        schedules: schedules,
        now: now,
        startOfDay: dayBoundary,
        maxNewCards: day.maxNewCards,
        compareNewCards: curriculum.comparer(
          mode: settings.curriculumMode,
          knownCardIds: knownCardIds,
        ),
        estimator: estimator,
      ),
    );
  }

  /// Due reviews that today's sitting did not take, highest priority first.
  ///
  /// New kanji and cards that are not due stay out. The stored plan's
  /// [DailySessionPlan.cardIds] are the day's selected cards; leftovers are
  /// everything still eligible that is not on that list.
  Future<List<KanjiCard>> leftoverDueReviews({required DateTime now}) async {
    final ranked = await eligibleByPriority(now: now);
    final plan = await progressRepository.getDailySessionPlan();
    final schedules = await progressRepository.getSchedules();
    final planned = plan.cardIds.toSet();
    return [
      for (final card in ranked)
        if (!planned.contains(card.id) &&
            !selector.isPaused(schedules[card.id]) &&
            !selector.isNew(schedules[card.id]) &&
            schedules[card.id]?.state != CardLearningState.learning)
          card,
    ];
  }

  /// Tomorrow's new kanji with and without reviewing [practice] today.
  ///
  /// Null unless overdue reviews are high enough to hold tomorrow below the
  /// usual count for the daily goal. A count kept low for another reason,
  /// such as the end of the free trial, is not something practice can change.
  /// Also null when [practice] would clear that work and still add nothing.
  Future<NewKanjiTomorrow?> newKanjiTomorrow({
    required DateTime now,
    required List<KanjiCard> practice,
  }) async {
    if (!await _allowsNewKanji()) return null;
    final settings = await progressRepository.getSettings();
    final startOfDay = settings.startOfDay;
    now = _onOpenSessionDay(now, startOfDay);
    final tomorrow = startOfDay.startOfNextStudyDay(now);
    final cards = await kanjiRepository.getAll();
    final schedules = await progressRepository.getSchedules();
    final estimator = await _estimator();

    // Reviews left undone today are overdue by then.
    int overdueWith(Map<String, CardSchedule> schedules) => newCardPolicy
        .overdueReviewTime(
          cards: cards,
          schedules: schedules,
          now: tomorrow,
          startOfDay: startOfDay,
          estimator: estimator,
          selector: selector,
        )
        .inSeconds;
    final tolerated =
        settings.dailyStudyMinutes *
        60 *
        (settings.autoNewKanji
            ? autoNewCards.config.toleratedBacklogRatio
            : newCardPolicy.config.healthyBacklogRatio);
    final overdue = overdueWith(schedules);
    final excess = overdue - tolerated;
    if (excess <= 0) return null;

    final unencountered =
        selector.countNew(cards: cards, schedules: schedules) -
        _countReturning(cards, schedules);
    final available = math.min(
      unencountered,
      curriculumAccess?.newKanjiLeft ?? unencountered,
    );
    final usual = math.min(
      settings.customNewKanjiPerDay ??
          autoNewCards.startingTarget(settings.dailyStudyMinutes),
      available,
    );
    final stored = await progressRepository.getDailySessionPlan();
    Future<int> countWith(Map<String, CardSchedule> schedules) => _newKanjiOn(
      tomorrow,
      settings: settings,
      cards: cards,
      schedules: schedules,
      estimator: estimator,
      stored: stored,
      available: available,
    );

    final ifStopped = await countWith(schedules);
    if (ifStopped >= usual) return null;

    final studyDays = (await progressRepository.getStreak()).studyDays;
    final practiced = Map.of(schedules);
    for (final card in practice) {
      final schedule = schedules[card.id];
      if (schedule == null) continue;
      practiced[card.id] = srsEngine.schedule(
        current: schedule,
        result: ReviewResult.good,
        now: now,
        studyDays: studyDays,
      );
    }
    final ifPracticed = await countWith(practiced);
    final catchUpShare = (overdue - overdueWith(practiced)) / excess;
    if (ifPracticed <= ifStopped && (catchUpShare <= 0 || catchUpShare >= 1)) {
      return null;
    }
    return NewKanjiTomorrow(
      usual: usual,
      ifStopped: ifStopped,
      ifPracticed: ifPracticed,
      catchUpShare: catchUpShare.clamp(0.0, 1.0),
    );
  }

  /// New kanji expected on the later study day that starts at [dayStart], if
  /// nothing else were studied before it. Zero on a Reinforcement Day, and
  /// never more than [available].
  Future<int> _newKanjiOn(
    DateTime dayStart, {
    required AppSettings settings,
    required List<KanjiCard> cards,
    required Map<String, CardSchedule> schedules,
    required CardTimeEstimator estimator,
    required DailySessionPlan stored,
    required int available,
  }) async {
    final startOfDay = settings.startOfDay;
    final rested =
        _reinforcementRunBefore(stored, startOfDay.studyDate(dayStart)) >=
        dayPolicy.config.maxDaysInARow;
    final dayType = dayPolicy.dayTypeForCards(
      cards: cards,
      schedules: schedules,
      now: dayStart,
      startOfDay: startOfDay,
      recall: scorer.recall,
      dueCards: selector,
    );
    if (!rested && dayType == StudyDayType.reinforcement) return 0;
    final target = await _freshTarget(
      settings: settings,
      cards: cards,
      schedules: schedules,
      now: dayStart,
      estimator: estimator,
    );
    return math.min(target, available);
  }

  /// [stored], or an empty plan when today's queue can no longer be studied.
  ///
  /// An unfinished queue goes stale in two ways. It was built with nothing to
  /// do, and cards have come in since, from an import or a kanji taken back
  /// out of rest. Or every card left it without being studied, because the
  /// learner marked those kanji as known. Neither is a finished day, so the
  /// next read chooses cards again.
  DailySessionPlan _withoutStalePlan(
    DailySessionPlan stored, {
    required List<KanjiCard> cards,
    required Map<String, CardSchedule> schedules,
    required int dueCount,
  }) {
    if (stored.studyDate == null || stored.completed) return stored;
    final bool stale;
    if (stored.cardIds.isEmpty) {
      stale = dueCount > 0 || _countReturning(cards, schedules) > 0;
    } else {
      stale = stored.cardIds.every(
        (id) => schedules[id]?.awaitsFirstKnownReview ?? false,
      );
    }
    if (!stale) return stored;
    // Keeps the run of Reinforcement Days that led up to this day.
    return DailySessionPlan(
      reinforcementRun: _reinforcementRunBefore(stored, stored.studyDate!),
    );
  }

  /// Reinforcement Days in a row before [studyDate].
  ///
  /// Rebuilding today's plan neither counts today twice nor forgets that
  /// today was given a rest from them.
  int _reinforcementRunBefore(DailySessionPlan stored, DateTime studyDate) {
    final date = stored.studyDate;
    // A plan dropped as stale: only its run was kept.
    if (date == null) return stored.reinforcementRun;
    final reinforcement = stored.dayType == StudyDayType.reinforcement;
    if (calendarDay(date) == calendarDay(studyDate)) {
      return math.max(0, stored.reinforcementRun - (reinforcement ? 1 : 0));
    }
    return reinforcement ? stored.reinforcementRun : 0;
  }

  /// Calendar days since a new kanji was last introduced.
  ///
  /// With none on record, or a record from a clock that was ahead, one is
  /// treated as long due.
  Future<int> _daysSinceNewKanji(DateTime now, StartOfDay startOfDay) async {
    const longAgo = 365;
    final date = (await progressRepository.getDailyNewKanji()).date;
    if (date == null) return longAgo;
    final days = calendarDaysBetween(
      calendarDay(date),
      startOfDay.studyDate(now),
    );
    return days < 0 ? longAgo : days;
  }

  void _reportReinforcementDay(
    ({bool matches, StudyDayType dayType, int maxNewCards, String? trigger})
    day,
  ) {
    if (day.dayType != StudyDayType.reinforcement) return;
    analytics?.reinforcementDayStarted(
      dayType: 'reinforcement',
      triggerCategory: day.trigger,
    );
  }

  /// The day type already saved for this study day, or a fresh decision.
  ///
  /// A matching plan is not asked again. Reviews finished later in the day
  /// therefore cannot turn new kanji back on. The next study day, or any
  /// other change that makes the plan stop matching, decides again.
  ({bool matches, StudyDayType dayType, int maxNewCards, String? trigger})
  _resolveDay({
    required DailySessionPlan stored,
    required DateTime studyDate,
    required AppSettings settings,
    required StartOfDay startOfDay,
    required bool allowNew,
    required int remainingNew,
    required List<KanjiCard> cards,
    required Map<String, CardSchedule> schedules,
    required DateTime now,
  }) {
    final identity = stored.matches(
      studyDate: studyDate,
      budgetMinutes: settings.dailyStudyMinutes,
      newKanjiPerDay: settings.newKanjiPlanKey,
      startOfDay: startOfDay,
      curriculumMode: settings.curriculumMode,
      allowsNewKanji: allowNew,
      ignoreStudyLoad: true,
    );
    // A finished sitting keeps today's cards even if the time budget or
    // new-kanji allowance changed. An unfinished sitting is rebuilt so the
    // remaining queue matches the new goal.
    final matches = stored.completed && identity
        ? true
        : stored.matches(
            studyDate: studyDate,
            budgetMinutes: settings.dailyStudyMinutes,
            newKanjiPerDay: settings.newKanjiPlanKey,
            startOfDay: startOfDay,
            curriculumMode: settings.curriculumMode,
            allowsNewKanji: allowNew,
          );
    final String? trigger;
    final StudyDayType dayType;
    if (matches) {
      dayType = stored.dayType;
      trigger = null;
    } else {
      final diagnosis = dayPolicy.diagnose(
        dayPolicy.recallProbabilities(
          cards: cards,
          schedules: schedules,
          now: now,
          startOfDay: startOfDay,
          recall: scorer.recall,
          dueCards: selector,
        ),
      );
      final rested =
          _reinforcementRunBefore(stored, studyDate) >=
          dayPolicy.config.maxDaysInARow;
      dayType = rested ? StudyDayType.normal : diagnosis.dayType;
      trigger = rested || diagnosis.reasons.isEmpty
          ? null
          : diagnosis.reasons.first.analyticsName;
    }
    final maxNewCards = dayType == StudyDayType.reinforcement
        ? 0
        : remainingNew;
    return (
      matches: matches,
      dayType: dayType,
      maxNewCards: maxNewCards,
      trigger: trigger,
    );
  }

  /// The target saved with today's plan, or a fresh one when that plan is
  /// about to be rebuilt.
  Future<int> _newCardTarget({
    required DailySessionPlan stored,
    required DateTime studyDate,
    required AppSettings settings,
    required bool allowNew,
    required List<KanjiCard> cards,
    required Map<String, CardSchedule> schedules,
    required DateTime now,
    required CardTimeEstimator estimator,
  }) async {
    final saved = stored.newCardTarget;
    if (saved != null &&
        stored.matches(
          studyDate: studyDate,
          budgetMinutes: settings.dailyStudyMinutes,
          newKanjiPerDay: settings.newKanjiPlanKey,
          startOfDay: settings.startOfDay,
          curriculumMode: settings.curriculumMode,
          allowsNewKanji: allowNew,
        )) {
      return saved;
    }
    return _freshTarget(
      settings: settings,
      cards: cards,
      schedules: schedules,
      now: now,
      estimator: estimator,
    );
  }

  /// The target for the study day holding [now], ignoring any saved plan.
  Future<int> _freshTarget({
    required AppSettings settings,
    required List<KanjiCard> cards,
    required Map<String, CardSchedule> schedules,
    required DateTime now,
    required CardTimeEstimator estimator,
  }) async {
    if (settings.autoNewKanji) {
      return _autoTarget(
        schedules: schedules,
        settings: settings,
        now: now,
        estimator: estimator,
      );
    }
    final goal = Duration(minutes: settings.dailyStudyMinutes);
    final lowered = newCardPolicy.target(
      base: settings.newKanjiPerDay,
      overdue: newCardPolicy.overdueReviewTime(
        cards: cards,
        schedules: schedules,
        now: now,
        startOfDay: settings.startOfDay,
        estimator: estimator,
        selector: selector,
      ),
      dailyGoal: goal,
    );
    final owed = newCardGuarantee.owed(
      goalSeconds: goal.inSeconds.toDouble(),
      secondsEach: estimator.estimate(null, isNew: true).inSeconds * 2.0,
      daysSinceNew: await _daysSinceNewKanji(now, settings.startOfDay),
    );
    // Never past the count the learner chose, which may be none at all.
    return math.max(lowered, math.min(owed, settings.newKanjiPerDay));
  }

  Future<int> _autoTarget({
    required Map<String, CardSchedule> schedules,
    required AppSettings settings,
    required DateTime now,
    required CardTimeEstimator estimator,
  }) async {
    return autoNewCards
        .plan(
          AutoNewCardInputs(
            schedules: schedules.values.toList(),
            now: now,
            startOfDay: settings.startOfDay,
            dailyGoal: Duration(minutes: settings.dailyStudyMinutes),
            estimator: estimator,
            history: await progressRepository.getHistory(),
            daysSinceNewKanji: await _daysSinceNewKanji(
              now,
              settings.startOfDay,
            ),
          ),
        )
        .target;
  }

  Future<bool> _allowsNewKanji() async {
    final access = curriculumAccess;
    if (access == null) return true;
    await access.ensureLoaded();
    return access.canLearnNewKanji;
  }

  Future<CardTimeEstimator> _estimator() async {
    final learned = await progressRepository.getReviewDurationModel();
    return timeEstimator.withModel(learned);
  }

  List<SessionCandidate> _candidates({
    required List<KanjiCard> cards,
    required Map<String, CardSchedule> schedules,
    required DateTime now,
    required StartOfDay startOfDay,
    required int maxNewCards,
    required int Function(KanjiCard a, KanjiCard b) compareNewCards,
    required CardTimeEstimator estimator,
  }) {
    final news = <KanjiCard>[];
    final existing = <KanjiCard>[];
    for (final card in cards) {
      final schedule = schedules[card.id];
      if (selector.isPaused(schedule)) continue;
      if (selector.isNew(schedule)) {
        news.add(card);
      } else if (selector.isAvailableToday(
        schedule!,
        now,
        startOfDay: startOfDay,
      )) {
        existing.add(card);
      }
    }
    news.sort(compareNewCards);

    final returning = [
      for (final card in news)
        if (schedules[card.id]?.returningFromTricky ?? false) card,
    ];
    final regular = [
      for (final card in news)
        if (!(schedules[card.id]?.returningFromTricky ?? false)) card,
    ];
    final result = <SessionCandidate>[];
    final newTake = [
      ...returning,
      if (maxNewCards > 0) ...regular.take(maxNewCards),
    ];
    for (final card in newTake) {
      result.add(
        _candidate(
          card: card,
          schedule: schedules[card.id],
          now: now,
          isNew: true,
          estimator: estimator,
        ),
      );
    }
    for (final card in existing) {
      result.add(
        _candidate(
          card: card,
          schedule: schedules[card.id],
          now: now,
          isNew: false,
          estimator: estimator,
        ),
      );
    }
    return result;
  }

  SessionCandidate _candidate({
    required KanjiCard card,
    required CardSchedule? schedule,
    required DateTime now,
    required bool isNew,
    required CardTimeEstimator estimator,
  }) {
    return SessionCandidate(
      card: card,
      isNew: isNew,
      mustInclude: isNew
          ? (schedule?.returningFromTricky ?? false)
          : (schedule?.isLearningProtected ?? false),
      priority: scorer.score(
        schedule: schedule,
        now: now,
        isNew: isNew,
        level: card.jlptLevel,
      ),
      estimated: estimator.estimate(schedule, isNew: isNew),
    );
  }

  int _countReturning(
    List<KanjiCard> cards,
    Map<String, CardSchedule> schedules,
  ) {
    return cards
        .where((card) => schedules[card.id]?.returningFromTricky ?? false)
        .length;
  }

  /// Cards and reserved seconds for the sitting Home draws.
  ///
  /// A card with no timing is left out rather than given a made-up pace.
  /// The session only includes cards that were timed, so this stays in step
  /// with [_estimateCards].
  StudyAllocation _allocation(
    List<KanjiCard> session,
    List<SessionCandidate> candidates,
  ) {
    if (session.isEmpty) return StudyAllocation.empty;
    final byId = {
      for (final candidate in candidates) candidate.card.id: candidate,
    };
    var reviewCards = 0;
    var reviewSeconds = 0;
    var newCards = 0;
    var newSeconds = 0;
    var returningCards = 0;
    var returningSeconds = 0;
    for (final card in session) {
      final candidate = byId[card.id];
      if (candidate == null) continue;
      // Only a returning kanji is both new to the queue and always included.
      if (candidate.isNew && candidate.mustInclude) {
        returningCards += 1;
        returningSeconds += candidate.reservedSeconds;
      } else if (candidate.isNew) {
        newCards += 1;
        newSeconds += candidate.reservedSeconds;
      } else {
        reviewCards += 1;
        reviewSeconds += candidate.reservedSeconds;
      }
    }
    return StudyAllocation(
      reviewCards: reviewCards,
      reviewSeconds: reviewSeconds,
      newCards: newCards,
      newSeconds: newSeconds,
      returningCards: returningCards,
      returningSeconds: returningSeconds,
    );
  }

  /// Priority reviews once, plus two showings for each new kanji still in
  /// [session]. Cards that are no longer new have already been introduced.
  int _studyItemCount(
    List<KanjiCard> session,
    List<SessionCandidate> candidates,
  ) {
    if (session.isEmpty) return 0;
    final isNew = {
      for (final candidate in candidates) candidate.card.id: candidate.isNew,
    };
    var count = 0;
    for (final card in session) {
      count += isNew[card.id] == true ? 2 : 1;
    }
    return count;
  }

  List<KanjiCard> _outstanding(
    DailySessionPlan plan,
    List<SessionCandidate> candidates,
  ) {
    final byId = {
      for (final candidate in candidates) candidate.card.id: candidate,
    };
    final outstanding = <KanjiCard>[];
    for (final id in plan.cardIds) {
      final candidate = byId[id];
      if (candidate != null) outstanding.add(candidate.card);
    }
    return outstanding;
  }

  List<KanjiCard> _byPriority(List<SessionCandidate> candidates) {
    final ordered = List<SessionCandidate>.from(candidates)
      ..sort((a, b) {
        final byScore = b.priority.compareTo(a.priority);
        if (byScore != 0) return byScore;
        return a.card.id.compareTo(b.card.id);
      });
    return ordered.map((candidate) => candidate.card).toList();
  }

  Duration _estimateCards(
    List<KanjiCard> cards,
    List<SessionCandidate> candidates,
  ) {
    final byId = {
      for (final candidate in candidates) candidate.card.id: candidate,
    };
    var seconds = 0;
    for (final card in cards) {
      seconds += byId[card.id]?.reservedSeconds ?? 0;
    }
    return Duration(seconds: seconds);
  }

  /// Wall-clock [now], unless a sitting is still open on an earlier study day.
  ///
  /// The returned instant falls on that day, so due cards, the frozen queue,
  /// and the new-kanji allowance stay as they were. After the sitting is left
  /// the hold is gone and [now] is used as-is.
  DateTime _onOpenSessionDay(DateTime now, StartOfDay startOfDay) {
    final held = progressRepository.openSessionStudyDate;
    if (held == null) return now;
    if (calendarDay(startOfDay.studyDate(now)) == calendarDay(held)) {
      return now;
    }
    final end = startOfDay.startOfStudyDate(addCalendarDays(held, 1));
    if (!now.isBefore(end)) {
      return end.subtract(const Duration(microseconds: 1));
    }
    return now;
  }

  Future<Map<String, CardSchedule>> _liveSchedules(DateTime now) async {
    final settings = await progressRepository.getSettings();
    return applyTrickyReturns(
      engine: srsEngine,
      progress: progressRepository,
      now: now,
      startOfDay: settings.startOfDay,
    );
  }

  DateTime? _nextReviewAt({
    required List<KanjiCard> cards,
    required Map<String, CardSchedule> schedules,
    required DateTime now,
    required AppSettings settings,
    required int dueCount,
    required int unencountered,
    required int remainingNew,
    required bool allowNewKanji,
  }) {
    if (dueCount > 0 || remainingNew > 0) return now;

    final nextDue = selector.nextFutureDue(
      cards: cards,
      schedules: schedules,
      now: now,
      startOfDay: settings.startOfDay,
    );

    if (allowNewKanji &&
        unencountered > 0 &&
        (settings.autoNewKanji || settings.newKanjiPerDay > 0)) {
      final tomorrow = settings.startOfDay.startOfNextStudyDay(now);
      if (nextDue == null || tomorrow.isBefore(nextDue)) return tomorrow;
    }
    return nextDue;
  }
}
