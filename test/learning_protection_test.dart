import 'package:flutter_test/flutter_test.dart';
import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/kanji_card.dart';
import 'package:fiveminutekanji/core/models/progress.dart';
import 'package:fiveminutekanji/core/models/review.dart';
import 'package:fiveminutekanji/services/new_card_target.dart';
import 'package:fiveminutekanji/services/adaptive_session_adjuster.dart';
import 'package:fiveminutekanji/services/daily_workload.dart';
import 'package:fiveminutekanji/services/session_planner.dart';
import 'package:fiveminutekanji/services/srs_engine.dart';

import 'support/fakes.dart';

void main() {
  const engine = SrsEngine();
  const planner = SessionPlanner();
  final now = DateTime(2026, 9, 2, 9);

  SessionCandidate candidate(
    String id, {
    double priority = 1,
    int seconds = 20,
    bool isNew = false,
    bool mustInclude = false,
  }) {
    return SessionCandidate(
      card: testCard(id),
      priority: priority,
      estimated: Duration(seconds: seconds),
      isNew: isNew,
      mustInclude: mustInclude,
    );
  }

  /// A comfortable mature review that is due now.
  CardSchedule mature(String id) {
    return CardSchedule(
      cardId: id,
      state: CardLearningState.review,
      reviewCount: 8,
      correctCount: 8,
      incorrectCount: 0,
      dueAt: now,
      interval: const Duration(days: 30),
      ease: 2.5,
      lastReviewedAt: now.subtract(const Duration(days: 30)),
      consecutiveGoodCount: 8,
      stability: 30,
      difficulty: 4,
    );
  }

  /// Badly overdue mature card: very high priority, still not protected.
  CardSchedule urgentMature(String id) {
    return mature(id).copyWith(
      lastReviewedAt: now.subtract(const Duration(days: 120)),
      dueAt: now.subtract(const Duration(days: 90)),
      incorrectCount: 3,
    );
  }

  /// Learned yesterday: FSRS learning step 1, due today.
  CardSchedule learningStepOne(String id) {
    final learned = now.subtract(const Duration(days: 1));
    var card = engine.introduce(
      current: CardSchedule.fresh(id, learned),
      now: learned,
    );
    card = engine.schedule(
      current: card,
      result: ReviewResult.good,
      now: learned,
    );
    return card;
  }

  /// Missed yesterday and left mid-relearning.
  CardSchedule relearning(String id) {
    final missed = now.subtract(const Duration(days: 1));
    return engine.schedule(
      current: mature(id).copyWith(
        lastReviewedAt: missed.subtract(const Duration(days: 30)),
        dueAt: missed,
      ),
      result: ReviewResult.again,
      now: missed,
    );
  }

  group('which cards are protected', () {
    test('Learn, both learning steps and relearning are protected', () {
      final introduced = engine.introduce(
        current: CardSchedule.fresh('a', now),
        now: now,
      );
      expect(introduced.learningStep, 0);
      expect(introduced.isLearningProtected, isTrue);

      final missedFirst = engine.schedule(
        current: introduced,
        result: ReviewResult.again,
        now: now,
      );
      expect(missedFirst.isLearningProtected, isTrue);

      final stepOne = learningStepOne('b');
      expect(stepOne.learningStep, 1);
      expect(stepOne.isLearningProtected, isTrue);

      final lapsed = relearning('c');
      expect(lapsed.isRelearning, isTrue);
      expect(lapsed.isLearningProtected, isTrue);
    });

    test('a card graduates out of protection after its learning steps', () {
      final graduated = engine.schedule(
        current: learningStepOne('a'),
        result: ReviewResult.good,
        now: now,
      );
      expect(graduated.state, CardLearningState.review);
      expect(graduated.isLearningProtected, isFalse);
      expect(mature('m').isLearningProtected, isFalse);
    });

    test('placement guesses, imports and tricky cards are not protected', () {
      final placed = CardSchedule.fresh('p', now).copyWith(
        state: CardLearningState.learning,
        interval: const Duration(days: 4),
        dueAt: now,
      );
      expect(placed.isLearningProtected, isFalse);

      final imported = CardSchedule.fresh('i', now).copyWith(
        state: CardLearningState.learning,
        interval: const Duration(hours: 4),
        dueAt: now,
        imported: true,
        introducedAsKnown: true,
      );
      expect(imported.isLearningProtected, isFalse);

      final tricky = relearning('t').copyWith(trickyAtStudyDay: 3);
      expect(tricky.isLearningProtected, isFalse);
    });
  });

  group('SessionPlanner', () {
    test('new learning cards are never dropped for time', () {
      final plan = planner.plan(
        candidates: [
          for (var i = 0; i < 10; i++)
            candidate('r$i', priority: 20.0 - i, seconds: 15),
          candidate('n0', isNew: true, seconds: 40, priority: 0.1),
          candidate('n1', isNew: true, seconds: 40, priority: 0.1),
        ],
        budget: const Duration(seconds: 30),
        maxNewCards: 2,
      );
      final ids = plan.selected.map((item) => item.card.id);
      expect(ids, containsAll(['n0', 'n1']));
      expect(plan.overflow.where((item) => item.isNew), isEmpty);
    });

    test('mature cards give way before protected ones', () {
      final plan = planner.plan(
        candidates: [
          candidate('urgent', priority: 50, seconds: 30),
          candidate('learning', priority: 0.1, seconds: 30, mustInclude: true),
          candidate(
            'relearning',
            priority: 0.1,
            seconds: 30,
            mustInclude: true,
          ),
        ],
        // 60s of protected cards already pass the 50s budget.
        budget: const Duration(seconds: 50),
        maxNewCards: 0,
      );
      expect(plan.selected.map((item) => item.card.id).toSet(), {
        'learning',
        'relearning',
      });
      expect(plan.overflow.single.card.id, 'urgent');
      expect(plan.overflow.every((item) => !item.isProtected), isTrue);
    });

    test('lowest-priority mature cards are left out first', () {
      final plan = planner.plan(
        candidates: [
          candidate('p', mustInclude: true, seconds: 20),
          candidate('high', priority: 9, seconds: 20),
          candidate('mid', priority: 5, seconds: 20),
          candidate('low', priority: 1, seconds: 20),
        ],
        budget: const Duration(seconds: 50),
        maxNewCards: 0,
      );
      // 20s protected earns a 20s extension: 70s fits p + two reviews.
      expect(plan.selected.map((item) => item.card.id).toSet(), {
        'p',
        'high',
        'mid',
      });
      expect(plan.overflow.map((item) => item.card.id), ['low']);
    });

    test('protected cards stretch the budget by the grace period', () {
      final candidates = [
        candidate('p0', mustInclude: true, seconds: 30),
        candidate('p1', mustInclude: true, seconds: 30),
        for (var i = 0; i < 10; i++)
          candidate('m$i', priority: 10.0 - i, seconds: 15),
      ];
      const budget = Duration(seconds: 120);
      final plan = planner.plan(
        candidates: candidates,
        budget: budget,
        maxNewCards: 0,
      );

      final grace = SessionPlanner.defaultProtectedGrace;
      expect(plan.estimated, greaterThan(budget));
      expect(plan.estimated, lessThanOrEqualTo(budget + grace));
      // 60s protected + 105s of reviews = 165s = 120s + 45s.
      expect(plan.estimated, budget + grace);

      final strict = const SessionPlanner(
        protectedGrace: Duration.zero,
      ).plan(candidates: candidates, budget: budget, maxNewCards: 0);
      expect(strict.estimated, lessThanOrEqualTo(budget));
      expect(plan.selected.length, greaterThan(strict.selected.length));
    });

    test('the extension is never more than the protected cards cost', () {
      expect(
        SessionPlanner.extensionFor(
          const Duration(seconds: 10),
          budget: const Duration(minutes: 5),
        ),
        const Duration(seconds: 10),
      );
      expect(
        SessionPlanner.extensionFor(
          const Duration(seconds: 200),
          budget: const Duration(minutes: 5),
        ),
        SessionPlanner.defaultProtectedGrace,
      );
      expect(
        SessionPlanner.extensionFor(
          Duration.zero,
          budget: const Duration(minutes: 5),
        ),
        Duration.zero,
      );
    });

    test('protected cards past budget and grace are all still included', () {
      final plan = planner.plan(
        candidates: [
          for (var i = 0; i < 6; i++)
            candidate('p$i', mustInclude: true, seconds: 40),
          candidate('n0', isNew: true, seconds: 40),
          for (var i = 0; i < 5; i++)
            candidate('m$i', priority: 30, seconds: 5),
        ],
        budget: const Duration(seconds: 60),
        maxNewCards: 1,
      );
      final ids = plan.selected.map((item) => item.card.id).toSet();
      expect(ids, containsAll([for (var i = 0; i < 6; i++) 'p$i']));
      expect(ids, contains('n0'));
      // Protected alone pass the budget, so no mature review is added.
      expect(ids.where((id) => id.startsWith('m')), isEmpty);
      expect(plan.estimated, const Duration(seconds: 6 * 40 + 80));
    });

    test('no duplicates and the same sitting whatever the input order', () {
      final candidates = [
        candidate('p0', mustInclude: true, seconds: 25),
        candidate('n0', isNew: true, seconds: 20),
        for (var i = 0; i < 12; i++)
          candidate('m$i', priority: (i % 4).toDouble(), seconds: 12),
      ];
      final first = planner.plan(
        candidates: candidates,
        budget: const Duration(seconds: 120),
        maxNewCards: 1,
      );
      final second = planner.plan(
        candidates: candidates.reversed.toList(),
        budget: const Duration(seconds: 120),
        maxNewCards: 1,
      );
      final ids = first.selected.map((item) => item.card.id).toList();
      expect(ids.toSet(), hasLength(ids.length));
      expect(second.selected.map((item) => item.card.id), ids);
      expect(
        second.overflow.map((item) => item.card.id),
        first.overflow.map((item) => item.card.id),
      );
      final overlap = ids.toSet().intersection(
        first.overflow.map((item) => item.card.id).toSet(),
      );
      expect(overlap, isEmpty);
    });
  });

  group('daily plan', () {
    // These are about what the planner protects, so the backlog adjustment to
    // the new-kanji target is kept out of the way.
    DailyWorkloadService service(
      MemoryProgressRepository progress,
      List<KanjiCard> cards,
    ) {
      return DailyWorkloadService(
        newCardPolicy: const NewCardTargetPolicy(
          config: NewCardTargetConfig(
            healthyBacklogRatio: 100,
            severeBacklogRatio: 101,
          ),
        ),
        kanjiRepository: FakeKanjiRepository(cards),
        progressRepository: progress,
      );
    }

    test('learning and relearning cards stay in a sitting packed with '
        'higher-priority overdue reviews', () async {
      // Five plus the two protected cards stays under Reinforcement Day's
      // minimum of eight, so today still plans a new kanji.
      final overdue = [for (var i = 0; i < 5; i++) testCard('u$i')];
      final cards = [
        ...overdue,
        testCard('step1'),
        testCard('relearn'),
        testCard('n0'),
      ];
      final progress = MemoryProgressRepository(
        settings: const AppSettings(dailyStudyMinutes: 1, newKanjiPerDay: 1),
        schedules: {
          for (final card in overdue) card.id: urgentMature(card.id),
          'step1': learningStepOne('step1'),
          'relearn': relearning('relearn'),
        },
      );

      final workload = await service(progress, cards).read(now: now);
      final ids = workload.sessionCards.map((card) => card.id).toList();

      expect(ids, containsAll(['step1', 'relearn', 'n0']));
      expect(ids.toSet(), hasLength(ids.length));
      // Reading again keeps the frozen plan: nothing flips in and out.
      final again = await service(progress, cards).read(now: now);
      expect(again.sessionCards.map((card) => card.id), ids);
    });

    test('a graduated card competes on priority again', () async {
      final graduated = engine.schedule(
        current: learningStepOne('g'),
        result: ReviewResult.good,
        now: now.subtract(const Duration(days: 4)),
      );
      final overdue = [for (var i = 0; i < 40; i++) testCard('u$i')];
      final progress = MemoryProgressRepository(
        settings: const AppSettings(dailyStudyMinutes: 1, newKanjiPerDay: 0),
        schedules: {
          for (final card in overdue) card.id: urgentMature(card.id),
          'g': graduated.copyWith(dueAt: now),
        },
      );

      final workload = await service(progress, [
        ...overdue,
        testCard('g'),
      ]).read(now: now);
      expect(
        workload.sessionCards.map((card) => card.id),
        isNot(contains('g')),
      );
    });
  });

  group('AdaptiveSessionAdjuster', () {
    AdaptiveQueueCard queued(
      String id, {
      int seconds = 20,
      double priority = 1,
      bool protected = false,
      bool isCurrent = false,
    }) {
      return AdaptiveQueueCard(
        id: id,
        card: testCard(id),
        priority: priority,
        estimated: Duration(seconds: seconds),
        protected: protected,
        isCurrent: isCurrent,
      );
    }

    test('over budget, only mature cards are removed', () {
      const adjuster = AdaptiveSessionAdjuster();
      final queue = [
        queued('now', isCurrent: true),
        queued('learning', protected: true, seconds: 60),
        queued('relearning', protected: true, seconds: 60),
        queued('m-low', priority: 0.5),
        queued('m-high', priority: 5),
      ];
      final decision = adjuster.decide(
        elapsed: const Duration(seconds: 100),
        goal: const Duration(seconds: 120),
        queue: queue,
        replacements: const [],
        droppedIds: const {},
        adjustmentsUsed: 0,
        maxQueueLength: queue.length,
      );

      final removed = decision.steps.map((step) => step.removedId).toSet();
      expect(removed, containsAll(['m-low', 'm-high']));
      expect(removed, isNot(contains('learning')));
      expect(removed, isNot(contains('relearning')));
      expect(removed, isNot(contains('now')));
      // Protected cards alone still pass the goal; they stay anyway.
      expect(decision.projectedAfter, greaterThan(decision.goal));
    });

    test('the protected extension moves both the trim and the fill limit', () {
      const adjuster = AdaptiveSessionAdjuster();
      final queue = [
        queued('now', isCurrent: true),
        queued('learning', protected: true),
        queued('m0', priority: 2),
      ];
      const goal = Duration(seconds: 120);
      const elapsed = Duration(seconds: 70);
      // Projected 130s: 10s over the goal, inside a 20s extension.
      expect(
        adjuster.needsAdjustment(
          elapsed: elapsed,
          goal: goal,
          queue: queue,
          adjustmentsUsed: 0,
        ),
        isTrue,
      );
      expect(
        adjuster.needsAdjustment(
          elapsed: elapsed,
          goal: goal,
          queue: queue,
          adjustmentsUsed: 0,
          protectedExtension: const Duration(seconds: 20),
        ),
        isFalse,
      );

      // A short sitting is filled to the same limit, like the plan was.
      final fill = adjuster.decide(
        elapsed: const Duration(seconds: 20),
        goal: goal,
        queue: [queued('now', isCurrent: true)],
        replacements: [
          for (var i = 0; i < 10; i++) queued('extra$i', priority: 3),
        ],
        droppedIds: const {},
        adjustmentsUsed: 0,
        maxQueueLength: 1,
        protectedExtension: const Duration(seconds: 45),
      );
      // Once the goal itself has been studied, nothing more is added.
      expect(
        adjuster.needsAdjustment(
          elapsed: goal,
          goal: goal,
          queue: const [],
          adjustmentsUsed: 0,
          protectedExtension: const Duration(seconds: 45),
        ),
        isFalse,
      );
      const limit = Duration(seconds: 165);
      expect(fill.projectedAfter, greaterThan(goal));
      expect(fill.projectedAfter, lessThanOrEqualTo(limit));
    });
  });
}
