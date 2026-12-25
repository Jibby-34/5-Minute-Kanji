import 'package:flutter_test/flutter_test.dart';
import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/daily_session_plan.dart';
import 'package:fiveminutekanji/core/models/kanji_card.dart';
import 'package:fiveminutekanji/core/models/progress.dart';
import 'package:fiveminutekanji/core/models/review.dart';
import 'package:fiveminutekanji/core/models/study_day_type.dart';
import 'package:fiveminutekanji/core/models/study_phase.dart';
import 'package:fiveminutekanji/features/review/review_controller.dart';
import 'package:fiveminutekanji/services/adaptive_session_adjuster.dart';
import 'package:fiveminutekanji/services/card_time_estimator.dart';
import 'package:fiveminutekanji/services/daily_workload.dart';
import 'package:fiveminutekanji/services/review_session.dart';
import 'package:fiveminutekanji/services/srs_engine.dart';

import 'support/fakes.dart';

void main() {
  const adjuster = AdaptiveSessionAdjuster();
  const goal = Duration(seconds: 100);

  AdaptiveQueueCard card(
    String id, {
    required double priority,
    required int seconds,
    bool current = false,
    bool protected = false,
  }) {
    return AdaptiveQueueCard(
      id: id,
      card: testCard(id),
      priority: priority,
      estimated: Duration(seconds: seconds),
      protected: protected || current,
      isCurrent: current,
    );
  }

  AdaptiveQueueDecision decide({
    Duration elapsed = const Duration(seconds: 20),
    Duration sittingGoal = goal,
    required List<AdaptiveQueueCard> queue,
    List<AdaptiveQueueCard> replacements = const [],
    Set<String> droppedIds = const {},
    int adjustmentsUsed = 0,
    int? maxQueueLength,
    AdaptiveSessionAdjuster engine = adjuster,
  }) {
    return engine.decide(
      elapsed: elapsed,
      goal: sittingGoal,
      queue: queue,
      replacements: replacements,
      droppedIds: droppedIds,
      adjustmentsUsed: adjustmentsUsed,
      maxQueueLength: maxQueueLength ?? queue.length,
    );
  }

  group('SessionPaceTracker', () {
    test('matching times leave the historical estimate unchanged', () {
      final pace = SessionPaceTracker()
        ..record(const Duration(seconds: 18), const Duration(seconds: 18));

      expect(pace.factor, 1);
      expect(
        pace.scale(const Duration(seconds: 18)),
        const Duration(seconds: 18),
      );
    });

    test('one or two slow openers only nudge later estimates', () {
      final pace = SessionPaceTracker()
        ..record(const Duration(seconds: 18), const Duration(seconds: 60));
      expect(pace.factor, lessThan(1.5));

      pace.record(const Duration(seconds: 18), const Duration(seconds: 60));
      expect(pace.factor, lessThan(2));
    });

    test('a sitting that stays slow is trusted in full', () {
      final pace = SessionPaceTracker();
      for (var i = 0; i < SessionPaceTracker.fullTrustSamples; i++) {
        pace.record(const Duration(seconds: 18), const Duration(seconds: 36));
      }
      expect(pace.factor, closeTo(2, 0.001));
    });

    test('a slow sitting raises later estimates and a fast one does not', () {
      final slow = SessionPaceTracker()
        ..record(const Duration(seconds: 18), const Duration(seconds: 40))
        ..record(const Duration(seconds: 18), const Duration(seconds: 40));
      expect(slow.factor, greaterThan(1));
      expect(
        slow.scale(const Duration(seconds: 18)),
        greaterThan(const Duration(seconds: 18)),
      );

      final fast = SessionPaceTracker()
        ..record(const Duration(seconds: 18), const Duration(seconds: 8));
      expect(fast.factor, 1);
      expect(
        fast.scale(const Duration(seconds: 18)),
        const Duration(seconds: 18),
      );
    });
  });

  group('AdaptiveSessionAdjuster', () {
    test('a normal sitting inside the goal is left alone', () {
      final decision = decide(
        elapsed: const Duration(seconds: 30),
        queue: [
          card('now', priority: 2, seconds: 18, current: true),
          card('next', priority: 1, seconds: 18),
        ],
      );

      expect(decision.changed, isFalse);
      expect(decision.steps, isEmpty);
      expect(decision.projectedBefore, const Duration(seconds: 66));
    });

    test('slow reviews over the threshold drop the lowest future cards', () {
      final decision = decide(
        elapsed: const Duration(seconds: 20),
        queue: [
          card('now', priority: 3, seconds: 10, current: true),
          card('low', priority: 1, seconds: 30),
          card('mid', priority: 2, seconds: 30),
          card('high', priority: 5, seconds: 30),
        ],
      );

      expect(decision.changed, isTrue);
      expect(decision.projectedBefore, greaterThan(goal));
      expect(decision.steps.map((step) => step.removedId), ['low']);
      expect(decision.steps.single.replacement, isNull);
      expect(decision.projectedAfter, lessThanOrEqualTo(goal));
      expect(decision.eligibleIds, containsAll(['low', 'mid', 'high']));
      expect(decision.describe(), contains('removed=low'));
    });

    test('new and relearning cards are never removed', () {
      final decision = decide(
        elapsed: const Duration(seconds: 80),
        queue: [
          card('now', priority: 0.1, seconds: 40, current: true),
          card('fresh', priority: 0.1, seconds: 52, protected: true),
          card('again', priority: 0.1, seconds: 40, protected: true),
          card('review', priority: 0.2, seconds: 30),
        ],
      );

      expect(decision.steps.map((step) => step.removedId), ['review']);
      expect(decision.protectedCount, 3);
    });

    test('an ordinary review that failed this sitting stays protected', () {
      final decision = decide(
        elapsed: const Duration(seconds: 80),
        queue: [
          card('now', priority: 3, seconds: 10, current: true),
          card('failed-review', priority: 0.1, seconds: 90, protected: true),
          card('other', priority: 1, seconds: 30),
        ],
      );

      expect(
        decision.steps.map((step) => step.removedId),
        isNot(contains('failed-review')),
      );
      expect(decision.steps.map((step) => step.removedId), ['other']);
    });

    test('the lowest priority eligible review leaves before a higher one', () {
      final decision = decide(
        elapsed: const Duration(seconds: 20),
        queue: [
          card('now', priority: 9, seconds: 10, current: true),
          card('low', priority: 1, seconds: 30),
          card('mid', priority: 2, seconds: 30),
          card('high', priority: 5, seconds: 30),
        ],
      );

      expect(decision.steps.map((step) => step.removedId), ['low']);
      expect(decision.eligibleIds, containsAll(['mid', 'high']));
    });

    test('comparable priorities drop the review that saves more time', () {
      final decision = decide(
        elapsed: const Duration(seconds: 30),
        sittingGoal: const Duration(seconds: 60),
        queue: [
          card('now', priority: 4, seconds: 10, current: true),
          card('short-low', priority: 1.0, seconds: 10),
          card('long-near', priority: 1.1, seconds: 40),
        ],
      );

      expect(decision.steps.map((step) => step.removedId), ['long-near']);
      expect(decision.projectedAfter <= const Duration(seconds: 50), isTrue);
    });

    test(
      'a clearly lower priority leaves even when it is the shorter card',
      () {
        final decision = decide(
          elapsed: const Duration(seconds: 30),
          sittingGoal: const Duration(seconds: 60),
          queue: [
            card('now', priority: 4, seconds: 10, current: true),
            card('short-low', priority: 1, seconds: 20),
            card('long-high', priority: 2, seconds: 40),
          ],
        );

        expect(decision.steps.first.removedId, 'short-low');
      },
    );

    test('a long review is swapped for a shorter equal-or-better one', () {
      final replacement = card('short', priority: 1.2, seconds: 10);
      final decision = decide(
        elapsed: const Duration(seconds: 60),
        queue: [
          card('now', priority: 3, seconds: 20, current: true),
          card('long', priority: 1, seconds: 40),
        ],
        replacements: [replacement],
      );

      expect(decision.steps, hasLength(1));
      expect(decision.steps.single.removedId, 'long');
      expect(decision.steps.single.replacementId, 'short');
      expect(decision.steps.single.estimatedSaved, const Duration(seconds: 30));
      expect(decision.projectedAfter, lessThanOrEqualTo(goal));
    });

    test('a few seconds saved does not justify a swap', () {
      final decision = decide(
        elapsed: const Duration(seconds: 60),
        queue: [
          card('now', priority: 3, seconds: 20, current: true),
          card('long', priority: 1, seconds: 40),
        ],
        replacements: [card('almost', priority: 2, seconds: 36)],
      );

      expect(decision.steps.single.removedId, 'long');
      expect(decision.steps.single.replacement, isNull);
    });

    test(
      'an Again-sized overrun drops a review instead of swapping leftovers a few seconds shorter',
      () {
        final decision = decide(
          elapsed: const Duration(seconds: 18),
          sittingGoal: const Duration(seconds: 300),
          queue: [
            card('now', priority: 3, seconds: 18, current: true),
            card('missed', priority: 3, seconds: 18, protected: true),
            for (var i = 0; i < 14; i++) card('r$i', priority: 2, seconds: 18),
          ],
          replacements: [
            for (var i = 0; i < 8; i++)
              card('left$i', priority: 2, seconds: 13),
          ],
        );

        expect(decision.changed, isTrue);
        expect(
          decision.steps.every((step) => step.replacement == null),
          isTrue,
        );
        expect(decision.steps.map((step) => step.removedId), isNotEmpty);
        expect(
          decision.projectedAfter,
          lessThanOrEqualTo(const Duration(seconds: 300)),
        );
      },
    );

    test(
      'a drop that overshoots the cap is filled with leftover due reviews',
      () {
        final decision = decide(
          elapsed: const Duration(seconds: 18),
          sittingGoal: const Duration(seconds: 300),
          queue: [
            card('now', priority: 3, seconds: 18, current: true),
            card('missed', priority: 3, seconds: 18, protected: true),
            for (var i = 0; i < 14; i++) card('r$i', priority: 2, seconds: 18),
          ],
          replacements: [
            for (var i = 0; i < 8; i++)
              card('left$i', priority: 0.4, seconds: 10),
          ],
        );

        expect(decision.steps.any((step) => step.removedId != null), isTrue);
        expect(decision.steps.any((step) => step.isAddition), isTrue);
        expect(
          decision.steps.map((step) => step.replacementId),
          contains('left0'),
        );
        expect(
          decision.projectedAfter,
          lessThanOrEqualTo(const Duration(seconds: 300)),
        );
        expect(
          decision.projectedAfter,
          greaterThan(const Duration(seconds: 285)),
        );
      },
    );

    test('with no shorter stand-in the card is only removed', () {
      final decision = decide(
        elapsed: const Duration(seconds: 60),
        queue: [
          card('now', priority: 3, seconds: 20, current: true),
          card('long', priority: 1, seconds: 40),
        ],
      );

      expect(decision.steps.single.replacement, isNull);
      expect(decision.steps.single.removedId, 'long');
    });

    test('a sitting of only protected cards is allowed to run long', () {
      final decision = decide(
        elapsed: const Duration(seconds: 90),
        queue: [
          card('now', priority: 1, seconds: 40, current: true),
          card('fresh', priority: 1, seconds: 52, protected: true),
          card('learning', priority: 1, seconds: 21, protected: true),
        ],
      );

      expect(decision.changed, isFalse);
      expect(decision.projectedBefore, greaterThan(goal));
      expect(decision.eligibleCount, 0);
    });

    test('a dropped card is not brought back while still trimming', () {
      final first = decide(
        elapsed: const Duration(seconds: 60),
        queue: [
          card('now', priority: 3, seconds: 20, current: true),
          card('long', priority: 1, seconds: 40),
        ],
        replacements: [card('short', priority: 2, seconds: 10)],
      );
      expect(first.steps.single.removedId, 'long');

      final again = decide(
        elapsed: const Duration(seconds: 70),
        queue: [
          card('now', priority: 3, seconds: 20, current: true),
          card('short', priority: 2, seconds: 10),
          card('other', priority: 1, seconds: 40),
        ],
        replacements: [
          card('long', priority: 5, seconds: 5),
          card('short', priority: 2, seconds: 10),
        ],
        droppedIds: {'long'},
      );

      expect(
        again.steps.map((step) => step.removedId),
        isNot(contains('long')),
      );
      expect(
        again.steps.map((step) => step.replacementId),
        isNot(contains('long')),
      );
    });

    test('the card on screen is never removed', () {
      final decision = decide(
        elapsed: const Duration(seconds: 80),
        queue: [
          card('on-screen', priority: 0.1, seconds: 90, current: true),
          card('later', priority: 2, seconds: 30),
        ],
      );

      expect(decision.steps.map((step) => step.removedId), ['later']);
    });

    test('swaps do not grow the queue past its original length', () {
      final decision = decide(
        elapsed: const Duration(seconds: 60),
        queue: [
          card('now', priority: 3, seconds: 20, current: true),
          card('long', priority: 1, seconds: 40),
        ],
        replacements: [
          card('a', priority: 3, seconds: 10),
          card('b', priority: 3, seconds: 8),
        ],
        maxQueueLength: 2,
      );

      final swaps = decision.steps.where((step) => !step.isAddition).toList();
      expect(swaps, hasLength(1));
      expect(swaps.single.replacementId, 'b');
      expect(swaps.single.removedId, 'long');
    });

    test('adjustments stop at the configured cap', () {
      final engine = AdaptiveSessionAdjuster(
        config: const AdaptiveQueueConfig(maximumAdjustmentsPerSession: 2),
      );
      final decision = decide(
        engine: engine,
        elapsed: const Duration(seconds: 90),
        queue: [
          card('now', priority: 9, seconds: 10, current: true),
          for (var i = 0; i < 6; i++)
            card('r$i', priority: i.toDouble(), seconds: 30),
        ],
      );

      expect(decision.steps, hasLength(2));
      expect(decision.adjustmentsUsed, 2);
      expect(decision.projectedAfter, greaterThan(goal));

      final stopped = decide(
        engine: engine,
        elapsed: const Duration(seconds: 90),
        adjustmentsUsed: 2,
        queue: [
          card('now', priority: 9, seconds: 10, current: true),
          card('still', priority: 1, seconds: 30),
        ],
      );
      expect(stopped.changed, isFalse);
    });

    test('a slightly lower priority can replace a card when it saves time', () {
      final decision = decide(
        elapsed: const Duration(seconds: 60),
        queue: [
          card('now', priority: 3, seconds: 20, current: true),
          card('long', priority: 1, seconds: 40),
        ],
        replacements: [card('bit-lower', priority: 0.9, seconds: 10)],
      );

      expect(decision.steps.single.replacementId, 'bit-lower');
    });

    test('a large priority drop is not worth the time savings', () {
      final decision = decide(
        elapsed: const Duration(seconds: 60),
        queue: [
          card('now', priority: 3, seconds: 20, current: true),
          card('long', priority: 1, seconds: 40),
        ],
        replacements: [card('unrelated', priority: 0.1, seconds: 10)],
      );

      expect(decision.steps.first.removedId, 'long');
      expect(decision.steps.first.replacement, isNull);
      expect(
        decision.steps.any(
          (step) => step.isAddition && step.replacementId == 'unrelated',
        ),
        isTrue,
      );
    });

    test('a sitting a few seconds over the goal is trimmed', () {
      final decision = decide(
        elapsed: const Duration(seconds: 50),
        queue: [
          card('now', priority: 3, seconds: 20, current: true),
          card('extra', priority: 1, seconds: 40),
        ],
      );

      expect(decision.projectedBefore, const Duration(seconds: 110));
      expect(decision.steps.map((step) => step.removedId), ['extra']);
      expect(decision.projectedAfter, lessThanOrEqualTo(goal));
    });

    test('a short sitting appends leftover due reviews, highest first', () {
      final decision = decide(
        elapsed: const Duration(seconds: 20),
        queue: [
          card('now', priority: 3, seconds: 10, current: true),
          card('next', priority: 2, seconds: 10),
        ],
        replacements: [
          card('low', priority: 1, seconds: 18),
          card('high', priority: 4, seconds: 18),
        ],
      );

      expect(decision.changed, isTrue);
      expect(decision.steps.map((step) => step.replacementId), ['high', 'low']);
      expect(decision.steps.every((step) => step.isAddition), isTrue);
      expect(
        decision.projectedAfter,
        lessThan(goal - const Duration(seconds: 15)),
      );
      expect(decision.describe(), contains('added=high, low'));
    });

    test('once 15 seconds ahead, leftovers fill up to the goal', () {
      final decision = decide(
        elapsed: const Duration(seconds: 20),
        queue: [card('now', priority: 3, seconds: 10, current: true)],
        replacements: [
          for (var i = 0; i < 8; i++) card('left$i', priority: 1, seconds: 10),
        ],
      );

      expect(decision.steps.every((step) => step.isAddition), isTrue);
      expect(decision.projectedAfter, lessThanOrEqualTo(goal));
      expect(
        decision.projectedAfter,
        greaterThan(goal - const Duration(seconds: 15)),
      );
    });

    test('a short sitting takes back dropped cards but not new kanji', () {
      final decision = decide(
        elapsed: const Duration(seconds: 20),
        queue: [card('now', priority: 3, seconds: 10, current: true)],
        replacements: [
          card('fresh', priority: 9, seconds: 18, protected: true),
          card('dropped', priority: 8, seconds: 18),
          card('due', priority: 2, seconds: 18),
        ],
        droppedIds: {'dropped'},
      );

      expect(decision.steps.map((step) => step.replacementId), [
        'dropped',
        'due',
      ]);
      expect(
        decision.steps.map((step) => step.replacementId),
        isNot(contains('fresh')),
      );
    });

    test('a sitting less than 15 seconds ahead does not add a card', () {
      final decision = decide(
        elapsed: const Duration(seconds: 50),
        queue: [card('now', priority: 3, seconds: 40, current: true)],
        replacements: [card('due', priority: 2, seconds: 10)],
      );

      expect(decision.projectedBefore, const Duration(seconds: 90));
      expect(decision.changed, isFalse);
      expect(decision.steps, isEmpty);
    });

    test('an addition that would pass the goal is skipped', () {
      final decision = decide(
        elapsed: const Duration(seconds: 80),
        queue: [card('now', priority: 3, seconds: 4, current: true)],
        replacements: [card('long', priority: 2, seconds: 40)],
      );

      expect(decision.changed, isFalse);
      expect(decision.projectedBefore, const Duration(seconds: 84));
    });

    test('additions stop at the configured cap', () {
      final engine = AdaptiveSessionAdjuster(
        config: const AdaptiveQueueConfig(maximumAdditionsPerSession: 2),
      );
      final decision = decide(
        engine: engine,
        elapsed: const Duration(seconds: 10),
        queue: [card('now', priority: 3, seconds: 10, current: true)],
        replacements: [
          for (var i = 0; i < 6; i++) card('x$i', priority: 1, seconds: 10),
        ],
      );

      expect(decision.steps, hasLength(2));
      expect(decision.steps.every((step) => step.isAddition), isTrue);
    });
  });

  group('ReviewSession', () {
    test('dropped cards stay out and the card on screen stays', () {
      final session = ReviewSession(
        config: ReviewSessionConfig.fiveMinute,
        cards: [testCard('now'), testCard('later'), testCard('low')],
      );

      session.applyAdaptiveSteps(const [
        AdaptiveQueueStep(
          removedId: 'now',
          estimatedSaved: Duration(seconds: 10),
        ),
        AdaptiveQueueStep(
          removedId: 'low',
          estimatedSaved: Duration(seconds: 30),
        ),
      ]);

      expect(session.current?.id, 'now');
      expect(session.queued.map((queued) => queued.id), ['now', 'later']);
      expect(session.isDropped('low'), isTrue);
      expect(session.pool.map((pooled) => pooled.id), contains('low'));
      expect(session.adjustmentsMade, 1);

      session.offerDue([testCard('now'), testCard('later'), testCard('low')]);
      expect(session.queued.map((queued) => queued.id), ['now', 'later']);

      // The optional practice can still take the trimmed card.
      session.addPractice([testCard('low')]);
      expect(session.queued.map((queued) => queued.id), [
        'now',
        'later',
        'low',
      ]);
      expect(session.isDropped('low'), isFalse);
    });

    test('Again protects the requeued card for the rest of the sitting', () {
      final session = ReviewSession(
        config: ReviewSessionConfig.fiveMinute,
        cards: [testCard('review'), testCard('next')],
      );

      session.recordRating(ReviewResult.again);
      expect(session.isRelearningProtected('review'), isTrue);
      expect(session.queued.map((queued) => queued.id), contains('review'));

      final saved = session.checkpoint();
      session.restore(saved);
      expect(session.isRelearningProtected('review'), isTrue);
    });

    test('the first Again keeps the original budget through undo', () {
      final session = ReviewSession(
        config: ReviewSessionConfig.fiveMinute,
        cards: [testCard('review'), testCard('next')],
      );
      final before = session.checkpoint();

      session.recordRating(ReviewResult.again);
      session.rememberAgainBudget(
        'review',
        const Duration(seconds: 18),
        spent: const Duration(seconds: 3),
      );
      session.rememberAgainBudget(
        'review',
        const Duration(seconds: 4),
        spent: const Duration(seconds: 9),
      );
      expect(session.againBudgetFor('review'), const Duration(seconds: 18));
      expect(session.againSpentFor('review'), const Duration(seconds: 3));

      final after = session.checkpoint();
      session.rememberAgainBudget(
        'other',
        const Duration(seconds: 9),
        spent: const Duration(seconds: 1),
      );
      session.restore(after);
      expect(session.againBudgetFor('review'), const Duration(seconds: 18));
      expect(session.againSpentFor('review'), const Duration(seconds: 3));
      expect(session.againBudgetFor('other'), isNull);

      session.restore(before);
      expect(session.againBudgetFor('review'), isNull);
      expect(session.againSpentFor('review'), isNull);
    });

    test('added leftover reviews join the end of the queue and undo', () {
      final session = ReviewSession(
        config: ReviewSessionConfig.fiveMinute,
        cards: [testCard('now'), testCard('next')],
      );
      final saved = session.checkpoint();

      session.applyAdaptiveSteps([
        AdaptiveQueueStep(replacement: testCard('leftover')),
      ]);

      expect(session.queued.map((card) => card.id), [
        'now',
        'next',
        'leftover',
      ]);
      expect(session.additionsMade, 1);
      expect(session.pool.map((card) => card.id), contains('leftover'));

      session.restore(saved);
      expect(session.queued.map((card) => card.id), ['now', 'next']);
      expect(session.additionsMade, 0);
    });

    test('a dropped review can be added back and undone', () {
      final session = ReviewSession(
        config: ReviewSessionConfig.fiveMinute,
        cards: [testCard('now'), testCard('low')],
      );
      session.applyAdaptiveSteps(const [AdaptiveQueueStep(removedId: 'low')]);
      final saved = session.checkpoint();

      session.applyAdaptiveSteps([
        AdaptiveQueueStep(replacement: testCard('low')),
      ]);
      expect(session.queued.map((card) => card.id), ['now', 'low']);
      expect(session.isDropped('low'), isFalse);
      expect(session.pool.map((card) => card.id), ['now', 'low']);

      session.restore(saved);
      expect(session.queued.map((card) => card.id), ['now']);
      expect(session.isDropped('low'), isTrue);
    });

    test('undo restores a queue from before a drop', () {
      final session = ReviewSession(
        config: ReviewSessionConfig.fiveMinute,
        cards: [testCard('now'), testCard('later'), testCard('low')],
      );
      final saved = session.checkpoint();
      session.recordRating(ReviewResult.good);
      session.applyAdaptiveSteps(const [
        AdaptiveQueueStep(
          removedId: 'low',
          estimatedSaved: Duration(seconds: 20),
        ),
      ]);
      expect(session.isDropped('low'), isTrue);
      expect(session.current?.id, 'later');

      session.restore(saved);
      expect(session.current?.id, 'now');
      expect(session.isDropped('low'), isFalse);
      expect(session.adjustmentsMade, 0);
      expect(session.queued.map((queued) => queued.id), [
        'now',
        'later',
        'low',
      ]);
    });
  });

  group('ReviewController', () {
    final now = DateTime(2026, 9, 2, 8);

    CardSchedule dueReview(String id) {
      return CardSchedule(
        cardId: id,
        state: CardLearningState.review,
        reviewCount: 4,
        correctCount: 4,
        incorrectCount: 0,
        dueAt: now,
        interval: const Duration(days: 7),
        ease: 2.5,
        lastReviewedAt: now.subtract(const Duration(days: 7)),
        consecutiveGoodCount: 4,
      );
    }

    CardSchedule learning(String id) {
      return CardSchedule(
        cardId: id,
        state: CardLearningState.learning,
        reviewCount: 1,
        correctCount: 0,
        incorrectCount: 1,
        dueAt: now,
        interval: const Duration(minutes: 1),
        ease: 2.3,
        lastReviewedAt: now.subtract(const Duration(minutes: 1)),
      );
    }

    List<String> ids(int count) => [
      for (var i = 0; i < count; i++) 'c${i.toString().padLeft(2, '0')}',
    ];

    Future<ReviewController> open({
      required MemoryProgressRepository progress,
      required List<KanjiCard> cards,
      required Map<String, CardSchedule> schedules,
      DateTime? startTime,
      DateTime Function()? clock,
      bool studyAnyway = false,
      List<KanjiCard>? extraDueReviews,
      AdaptiveSessionAdjuster? queueAdjuster,
      CardTimeEstimator? timeEstimator,
      DailyWorkloadService? workloadService,
    }) async {
      return ReviewController(
        progressRepository: progress,
        srsEngine: const SrsEngine(),
        cards: cards,
        config: const ReviewSessionConfig(duration: Duration(minutes: 3)),
        isStudyAnyway: studyAnyway,
        startTime: startTime ?? now,
        clock: clock ?? () => now,
        schedules: schedules,
        extraDueReviews: extraDueReviews,
        workloadService: workloadService,
        queueAdjuster: queueAdjuster ?? const AdaptiveSessionAdjuster(),
        timeEstimator: timeEstimator ?? const CardTimeEstimator(),
      );
    }

    test(
      'reviews that match their estimates do not change the queue',
      () async {
        final names = ids(3);
        final schedules = {for (final id in names) id: dueReview(id)};
        var current = now;
        final progress = MemoryProgressRepository(
          settings: const AppSettings(dailyStudyMinutes: 5, newKanjiPerDay: 0),
          schedules: schedules,
        );
        final controller = await open(
          progress: progress,
          cards: names.map(testCard).toList(),
          schedules: schedules,
          clock: () => current,
        );

        current = now.add(const Duration(seconds: 18));
        controller.submit();
        expect(await controller.rate(ReviewResult.good), isNull);

        expect(controller.lastQueueAdjustment, isNull);
        expect(controller.session.queued.map((card) => card.id), [
          'c01',
          'c02',
        ]);
        expect(controller.remainingToDraw, 2);
      },
    );

    test(
      'a fast sitting appends leftover due reviews and skips new or later cards',
      () async {
        final sessionIds = ['c00', 'c01'];
        final leftoverIds = ['left-high', 'left-low'];
        final schedules = {
          for (final id in [...sessionIds, ...leftoverIds]) id: dueReview(id),
          'later': CardSchedule(
            cardId: 'later',
            state: CardLearningState.review,
            reviewCount: 2,
            correctCount: 2,
            incorrectCount: 0,
            dueAt: now.add(const Duration(days: 2)),
            interval: const Duration(days: 2),
            ease: 2.5,
            lastReviewedAt: now,
            consecutiveGoodCount: 2,
          ),
        };
        final progress = MemoryProgressRepository(
          settings: const AppSettings(dailyStudyMinutes: 3, newKanjiPerDay: 1),
          schedules: schedules,
        );
        var current = now;
        final controller = await open(
          progress: progress,
          cards: sessionIds.map(testCard).toList(),
          schedules: schedules,
          clock: () => current,
          extraDueReviews: [
            testCard('left-high'),
            testCard('left-low'),
            testCard('fresh'),
            testCard('later'),
          ],
        );

        current = now.add(const Duration(seconds: 2));
        controller.submit();
        expect(await controller.rate(ReviewResult.good), isNull);

        expect(controller.session.additionsMade, greaterThan(0));
        expect(
          controller.session.queued.map((card) => card.id),
          containsAll(['c01', 'left-high', 'left-low']),
        );
        expect(
          controller.session.queued.map((card) => card.id),
          isNot(contains('fresh')),
        );
        expect(
          controller.session.queued.map((card) => card.id),
          isNot(contains('later')),
        );
        expect(
          controller.lastQueueAdjustment?.steps.every(
            (step) => step.isAddition,
          ),
          isTrue,
        );

        expect(await controller.undoLastAnswer(), isTrue);
        expect(controller.session.queued.map((card) => card.id), sessionIds);
        expect(controller.session.additionsMade, 0);
      },
    );

    test(
      'leftover due reviews come from cards the daily plan left out',
      () async {
        final sessionCards = [testCard('c00'), testCard('c01')];
        final leftover = testCard('left-due');
        final later = testCard('later');
        final fresh = testCard('fresh');
        final schedules = {
          'c00': dueReview('c00'),
          'c01': dueReview('c01'),
          'left-due': dueReview('left-due'),
          'later': CardSchedule(
            cardId: 'later',
            state: CardLearningState.review,
            reviewCount: 2,
            correctCount: 2,
            incorrectCount: 0,
            dueAt: now.add(const Duration(days: 3)),
            interval: const Duration(days: 3),
            ease: 2.5,
            lastReviewedAt: now,
            consecutiveGoodCount: 2,
          ),
        };
        final progress = MemoryProgressRepository(
          settings: const AppSettings(dailyStudyMinutes: 5, newKanjiPerDay: 1),
          schedules: schedules,
          dailySessionPlan: DailySessionPlan(
            studyDate: DateTime(2026, 9, 2),
            budgetMinutes: 5,
            newKanjiPerDay: 1,
            cardIds: ['c00', 'c01'],
          ),
        );
        final workload = DailyWorkloadService(
          kanjiRepository: FakeKanjiRepository([
            ...sessionCards,
            leftover,
            later,
            fresh,
          ]),
          progressRepository: progress,
        );
        var current = now;
        final controller = await open(
          progress: progress,
          cards: sessionCards,
          schedules: schedules,
          clock: () => current,
          workloadService: workload,
        );

        current = now.add(const Duration(seconds: 2));
        controller.submit();
        expect(await controller.rate(ReviewResult.good), isNull);

        expect(
          controller.session.queued.map((card) => card.id),
          contains('left-due'),
        );
        expect(
          controller.session.queued.map((card) => card.id),
          isNot(contains('fresh')),
        );
        expect(
          controller.session.queued.map((card) => card.id),
          isNot(contains('later')),
        );
      },
    );

    test(
      'slow reviews shorten the assigned queue and leave SRS alone',
      () async {
        final names = ids(12);
        final schedules = {for (final id in names) id: dueReview(id)};
        final before = {for (final id in names) id: schedules[id]!.toJson()};
        final plan = DailySessionPlan(
          studyDate: DateTime(2026, 9, 2),
          budgetMinutes: 3,
          newKanjiPerDay: 0,
          cardIds: names,
        );
        var current = now;
        final progress = MemoryProgressRepository(
          settings: const AppSettings(dailyStudyMinutes: 3, newKanjiPerDay: 0),
          schedules: schedules,
          dailySessionPlan: plan,
        );
        final controller = await open(
          progress: progress,
          cards: names.map(testCard).toList(),
          schedules: schedules,
          clock: () => current,
        );

        current = now.add(const Duration(seconds: 60));
        controller.submit();
        expect(await controller.rate(ReviewResult.good), isNull);

        expect(
          controller.lastQueueAdjustment!.projectedAfter,
          lessThanOrEqualTo(const Duration(minutes: 3)),
        );
        expect(controller.session.queued.map((card) => card.id), [
          'c01',
          'c09',
          'c10',
          'c11',
        ]);
        expect(controller.remainingToDraw, 4);
        expect(controller.current?.id, 'c01');
        for (final id in ['c02', 'c03', 'c04', 'c05', 'c06', 'c07', 'c08']) {
          expect(controller.session.isDropped(id), isTrue);
          expect(progress.schedules[id]!.toJson(), before[id]);
        }
        expect(progress.history.map((entry) => entry.cardId), ['c00']);
        expect(progress.dailySessionPlan.cardIds, names);
        expect(progress.dailySessionPlan.completed, isFalse);

        final workload = await DailyWorkloadService(
          kanjiRepository: FakeKanjiRepository(names.map(testCard).toList()),
          progressRepository: progress,
        ).read(now: current);
        expect(workload.overflowCards, isEmpty);
        expect(workload.sessionCards.map((card) => card.id), contains('c02'));

        controller.session.offerDue([testCard('c02')]);
        expect(
          controller.session.queued.map((card) => card.id),
          isNot(contains('c02')),
        );

        controller.submit();
        expect(await controller.rate(ReviewResult.good), isNull);
        expect(
          controller.lastQueueAdjustment!.projectedAfter,
          lessThanOrEqualTo(const Duration(minutes: 3)),
        );
        // The next card took no time, so one trimmed review fits again.
        expect(controller.session.queued.map((card) => card.id), [
          'c09',
          'c10',
          'c11',
          'c02',
        ]);
      },
    );

    for (final (label, slowSeconds) in [
      ('two 60s cards', [60, 60]),
      ('one 100s card', [100]),
    ]) {
      for (final withWorkload in [true, false]) {
        test('reviews trimmed after $label return once the pace recovers '
            '(${withWorkload ? 'with' : 'without'} a workload)', () async {
          // Every due review is in the plan, so only trimmed cards can fill.
          final names = ids(16);
          final cards = names.map(testCard).toList();
          final schedules = {for (final id in names) id: dueReview(id)};
          final progress = MemoryProgressRepository(
            settings: const AppSettings(
              dailyStudyMinutes: 5,
              newKanjiPerDay: 0,
            ),
            schedules: schedules,
          );
          final workload = DailyWorkloadService(
            kanjiRepository: FakeKanjiRepository(cards),
            progressRepository: progress,
          );
          final plan = await workload.read(now: now);
          expect(plan.sessionCards, hasLength(16));
          var current = now;
          final controller = await open(
            progress: progress,
            cards: plan.sessionCards,
            schedules: schedules,
            clock: () => current,
            workloadService: withWorkload ? workload : null,
          );

          var trimmed = false;
          for (var i = 0; !controller.session.isComplete && i < 50; i++) {
            final seconds = i < slowSeconds.length ? slowSeconds[i] : 10;
            current = current.add(Duration(seconds: seconds));
            controller.submit();
            await controller.rate(ReviewResult.good);
            trimmed = trimmed || controller.session.droppedIds.isNotEmpty;
          }

          expect(trimmed, isTrue);
          expect(controller.session.isComplete, isTrue);
          expect(controller.session.reviewedCount, 16);
          expect(
            current.difference(now),
            lessThanOrEqualTo(const Duration(minutes: 5)),
          );
          expect(
            progress.history.map((entry) => entry.cardId).toSet(),
            names.toSet(),
          );
          expect(progress.history, hasLength(16));
        });
      }
    }

    test('undo puts a dropped review back into the sitting', () async {
      final names = ids(12);
      final schedules = {for (final id in names) id: dueReview(id)};
      var current = now;
      final progress = MemoryProgressRepository(
        settings: const AppSettings(dailyStudyMinutes: 3, newKanjiPerDay: 0),
        schedules: schedules,
      );
      final controller = await open(
        progress: progress,
        cards: names.map(testCard).toList(),
        schedules: schedules,
        clock: () => current,
      );

      current = now.add(const Duration(seconds: 60));
      controller.submit();
      expect(await controller.rate(ReviewResult.good), isNull);
      expect(controller.session.isDropped('c02'), isTrue);

      expect(await controller.undoLastAnswer(), isTrue);
      expect(controller.current?.id, 'c00');
      expect(controller.session.isDropped('c02'), isFalse);
      expect(controller.session.adjustmentsMade, 0);
      expect(controller.session.queued.map((card) => card.id), names);
      expect(controller.lastQueueAdjustment, isNull);
    });

    test(
      'new and learning cards stay while ordinary reviews can leave',
      () async {
        final reviewNames = ids(8);
        final schedules = {
          for (final id in reviewNames) id: dueReview(id),
          'learn': learning('learn'),
        };
        var current = now;
        final progress = MemoryProgressRepository(
          settings: const AppSettings(dailyStudyMinutes: 3, newKanjiPerDay: 2),
          schedules: schedules,
        );
        final cards = [
          testCard('fresh'),
          ...reviewNames.map(testCard),
          testCard('learn'),
          testCard('fresh-later'),
        ];
        final controller = await open(
          progress: progress,
          cards: cards,
          schedules: schedules,
          clock: () => current,
        );

        while (controller.phase != StudyPhase.learn) {
          current = current.add(const Duration(seconds: 40));
          controller.submit();
          expect(await controller.rate(ReviewResult.good), isNull);
        }
        current = current.add(const Duration(seconds: 40));
        controller.beginPractice();
        expect(await controller.completePractice(), isNull);

        final queued = controller.session.queued
            .map((card) => card.id)
            .toList();
        expect(queued, contains('fresh'));
        expect(queued, contains('fresh-later'));
        expect(queued, contains('learn'));
        expect(controller.session.isDropped('fresh'), isFalse);
        expect(controller.session.isDropped('learn'), isFalse);
        expect(controller.session.droppedIds, isNotEmpty);
      },
    );

    test(
      'Again protects that card even though it started as a review',
      () async {
        final names = ids(8);
        final schedules = {for (final id in names) id: dueReview(id)};
        var current = now;
        final progress = MemoryProgressRepository(
          settings: const AppSettings(dailyStudyMinutes: 3, newKanjiPerDay: 0),
          schedules: schedules,
        );
        final controller = await open(
          progress: progress,
          cards: names.map(testCard).toList(),
          schedules: schedules,
          clock: () => current,
        );

        current = now.add(const Duration(seconds: 60));
        controller.submit();
        expect(await controller.rate(ReviewResult.again), isNull);

        expect(controller.session.isRelearningProtected('c00'), isTrue);
        expect(
          controller.session.queued.map((card) => card.id),
          contains('c00'),
        );
        expect(progress.schedules['c00']!.state, CardLearningState.learning);
        expect(controller.session.isDropped('c00'), isFalse);
        expect(controller.session.droppedIds, isNotEmpty);
        expect(controller.current?.id, isNot('c00'));
      },
    );

    test('a missed review keeps its original time budget', () async {
      final schedules = {
        for (final id in ['missed', 'keep', 'extra']) id: dueReview(id),
      };
      final progress = MemoryProgressRepository(
        settings: const AppSettings(dailyStudyMinutes: 3, newKanjiPerDay: 0),
        schedules: schedules,
      );
      final controller = await open(
        progress: progress,
        cards: [testCard('missed'), testCard('keep'), testCard('extra')],
        schedules: schedules,
        startTime: now.subtract(const Duration(seconds: 100)),
        timeEstimator: const CardTimeEstimator(
          reviewCard: Duration(seconds: 40),
          learningCard: Duration(seconds: 5),
        ),
      );

      controller.submit();
      expect(await controller.rate(ReviewResult.again), isNull);

      expect(
        controller.lastQueueAdjustment?.estimatedRemainingBefore,
        const Duration(seconds: 160),
      );
      expect(
        controller.lastQueueAdjustment?.steps.map((step) => step.removedId),
        ['extra'],
      );
      expect(
        controller.session.againBudgetFor('missed'),
        const Duration(seconds: 40),
      );
      expect(
        controller.session.queued.map((card) => card.id),
        contains('missed'),
      );

      expect(await controller.undoLastAnswer(), isTrue);
      expect(controller.session.againBudgetFor('missed'), isNull);
      expect(controller.session.againSpentFor('missed'), isNull);
    });

    test(
      'a quick miss still reserves the rest of the original budget',
      () async {
        final names = ['missed', 'keep', 'mid', 'extra'];
        final schedules = {for (final id in names) id: dueReview(id)};
        final progress = MemoryProgressRepository(
          settings: const AppSettings(dailyStudyMinutes: 3, newKanjiPerDay: 0),
          schedules: schedules,
        );
        var current = now;
        final controller = await open(
          progress: progress,
          cards: names.map(testCard).toList(),
          schedules: schedules,
          clock: () => current,
          timeEstimator: const CardTimeEstimator(
            reviewCard: Duration(seconds: 40),
            learningCard: Duration(seconds: 5),
          ),
        );

        current = now.add(const Duration(seconds: 2));
        controller.submit();
        expect(await controller.rate(ReviewResult.again), isNull);

        expect(
          controller.session.againSpentFor('missed'),
          const Duration(seconds: 2),
        );
        expect(
          controller.session.againBudgetFor('missed'),
          const Duration(seconds: 40),
        );
        expect(controller.session.isDropped('missed'), isFalse);
        expect(controller.session.isDropped('extra'), isTrue);
        expect(
          controller.session.queued.map((card) => card.id),
          contains('keep'),
        );
      },
    );

    test(
      'a miss drops a later review instead of swapping in a slightly shorter leftover',
      () async {
        final names = ids(16);
        CardSchedule leftover(String id) {
          return CardSchedule(
            cardId: id,
            state: CardLearningState.review,
            reviewCount: 8,
            correctCount: 8,
            incorrectCount: 0,
            dueAt: now,
            interval: const Duration(days: 40),
            ease: 2.5,
            lastReviewedAt: now.subtract(const Duration(days: 40)),
            consecutiveGoodCount: 8,
          );
        }

        final leftoverIds = ['left-a', 'left-b', 'left-c'];
        final schedules = {
          for (final id in names) id: dueReview(id),
          for (final id in leftoverIds) id: leftover(id),
        };
        var current = now;
        final progress = MemoryProgressRepository(
          settings: const AppSettings(dailyStudyMinutes: 5, newKanjiPerDay: 0),
          schedules: schedules,
        );
        final controller = await open(
          progress: progress,
          cards: names.map(testCard).toList(),
          schedules: schedules,
          clock: () => current,
          extraDueReviews: leftoverIds.map(testCard).toList(),
          queueAdjuster: const AdaptiveSessionAdjuster(
            config: AdaptiveQueueConfig(priorityTolerance: 2),
          ),
        );

        current = now.add(const Duration(seconds: 18));
        controller.submit();
        expect(await controller.rate(ReviewResult.again), isNull);

        expect(controller.session.isDropped('c00'), isFalse);
        expect(
          controller.session.queued.map((card) => card.id),
          isNot(contains('left-a')),
        );
        expect(
          controller.session.queued.map((card) => card.id),
          isNot(contains('left-b')),
        );
        expect(controller.remainingToDraw, 15);
        expect(controller.session.droppedIds, isNotEmpty);
      },
    );

    test('a missed new kanji keeps both of its original showings', () async {
      final reviews = ['r1', 'r2', 'r3', 'keep', 'extra'];
      final schedules = {for (final id in reviews) id: dueReview(id)};
      final progress = MemoryProgressRepository(
        settings: const AppSettings(dailyStudyMinutes: 3, newKanjiPerDay: 5),
        schedules: schedules,
      );
      final controller = await open(
        progress: progress,
        cards: [testCard('fresh'), ...reviews.take(3).map(testCard)],
        schedules: schedules,
        startTime: now,
        timeEstimator: const CardTimeEstimator(
          newCard: Duration(seconds: 50),
          reviewCard: Duration(seconds: 20),
          learningCard: Duration(seconds: 5),
        ),
      );

      expect(controller.phase, StudyPhase.learn);
      controller.beginPractice();
      expect(await controller.completePractice(), isNull);
      // Two more reviews join behind the second pass.
      controller.session.applyAdaptiveSteps([
        for (final id in ['keep', 'extra'])
          AdaptiveQueueStep(replacement: testCard(id)),
      ]);
      for (final id in ['r1', 'r2', 'r3']) {
        expect(controller.current?.id, id);
        controller.submit();
        expect(await controller.rate(ReviewResult.good), isNull);
      }

      expect(controller.current?.id, 'fresh');
      expect(controller.phase, StudyPhase.recall);
      controller.submit();
      expect(await controller.rate(ReviewResult.again), isNull);

      expect(
        controller.session.againBudgetFor('fresh'),
        const Duration(seconds: 100),
      );
      expect(
        controller.lastQueueAdjustment?.estimatedRemainingBefore,
        const Duration(seconds: 240),
      );
      expect(
        controller.lastQueueAdjustment?.steps.map((step) => step.removedId),
        ['extra'],
      );
      expect(
        controller.session.queued.map((card) => card.id),
        containsAll(['keep', 'fresh']),
      );
      expect(controller.session.isDropped('fresh'), isFalse);
    });

    test('a long review can be replaced by a shorter due review', () async {
      final schedules = {
        'c00': dueReview('c00'),
        'c01': dueReview('c01'),
        'c02': dueReview('c02'),
        'short': CardSchedule(
          cardId: 'short',
          state: CardLearningState.review,
          reviewCount: 8,
          correctCount: 8,
          incorrectCount: 0,
          dueAt: now,
          interval: const Duration(days: 40),
          ease: 2.5,
          lastReviewedAt: now.subtract(const Duration(days: 40)),
          consecutiveGoodCount: 8,
        ),
      };
      final before = schedules['c02']!.toJson();
      final progress = MemoryProgressRepository(
        settings: const AppSettings(dailyStudyMinutes: 3, newKanjiPerDay: 0),
        schedules: schedules,
      );
      final controller = await open(
        progress: progress,
        cards: [testCard('c00'), testCard('c01'), testCard('c02')],
        schedules: schedules,
        startTime: now.subtract(const Duration(seconds: 120)),
        extraDueReviews: [testCard('short')],
        queueAdjuster: const AdaptiveSessionAdjuster(
          config: AdaptiveQueueConfig(priorityTolerance: 2),
        ),
        timeEstimator: const CardTimeEstimator(
          reviewCard: Duration(seconds: 40),
          matureCard: Duration(seconds: 8),
        ),
      );

      controller.submit();
      expect(await controller.rate(ReviewResult.good), isNull);

      expect(controller.session.queued.map((card) => card.id), [
        'c01',
        'short',
      ]);
      expect(controller.session.isDropped('c02'), isTrue);
      expect(progress.schedules['c02']!.toJson(), before);
      expect(progress.history.map((entry) => entry.cardId), ['c00']);
      expect(
        controller.session.queued,
        hasLength(controller.session.initialCount - 1),
      );
    });

    test('a protected-only sitting is allowed to pass the goal', () async {
      final names = ['l0', 'l1', 'l2', 'l3'];
      final schedules = {for (final id in names) id: learning(id)};
      final progress = MemoryProgressRepository(
        settings: const AppSettings(dailyStudyMinutes: 3, newKanjiPerDay: 0),
        schedules: schedules,
      );
      final controller = await open(
        progress: progress,
        cards: names.map(testCard).toList(),
        schedules: schedules,
        startTime: now.subtract(const Duration(minutes: 6)),
      );

      controller.submit();
      expect(await controller.rate(ReviewResult.good), isNull);

      expect(controller.lastQueueAdjustment, isNull);
      expect(controller.session.droppedIds, isEmpty);
      expect(controller.session.queued.map((card) => card.id), [
        'l1',
        'l2',
        'l3',
      ]);
    });

    test(
      'Study Anyway does not receive cards dropped from the assigned queue',
      () async {
        final names = ids(12);
        final schedules = {for (final id in names) id: dueReview(id)};
        final plan = DailySessionPlan(
          studyDate: DateTime(2026, 9, 2),
          budgetMinutes: 3,
          newKanjiPerDay: 0,
          dayType: StudyDayType.normal,
          cardIds: names,
        );
        var current = now;
        final progress = MemoryProgressRepository(
          settings: const AppSettings(dailyStudyMinutes: 3, newKanjiPerDay: 0),
          schedules: schedules,
          dailySessionPlan: plan,
        );
        final controller = await open(
          progress: progress,
          cards: names.map(testCard).toList(),
          schedules: schedules,
          clock: () => current,
        );

        current = now.add(const Duration(seconds: 60));
        controller.submit();
        expect(await controller.rate(ReviewResult.good), isNull);
        expect(controller.session.isDropped('c02'), isTrue);

        final workload = await DailyWorkloadService(
          kanjiRepository: FakeKanjiRepository(names.map(testCard).toList()),
          progressRepository: progress,
        ).read(now: current);

        expect(workload.studyAnywayAvailable, isFalse);
        expect(workload.overflowCards, isEmpty);
        expect(workload.dayType, StudyDayType.normal);
        expect(progress.dailySessionPlan.cardIds, names);
      },
    );

    test(
      'a reinforcement day still plans no new kanji and keeps learning cards',
      () async {
        final reviews = [
          for (var i = 0; i < 8; i++)
            testCard('r${i.toString().padLeft(2, '0')}'),
        ];
        final news = [testCard('n0'), testCard('n1')];
        final schedules = {
          for (final card in reviews)
            card.id: CardSchedule(
              cardId: card.id,
              state: CardLearningState.review,
              reviewCount: 4,
              correctCount: 4,
              incorrectCount: 0,
              dueAt: now,
              interval: const Duration(days: 10),
              ease: 2.5,
              lastReviewedAt: now.subtract(const Duration(days: 17)),
            ),
        };
        final progress = MemoryProgressRepository(
          settings: const AppSettings(dailyStudyMinutes: 30, newKanjiPerDay: 5),
          schedules: schedules,
        );
        final workload = await DailyWorkloadService(
          kanjiRepository: FakeKanjiRepository([...reviews, ...news]),
          progressRepository: progress,
        ).read(now: now);

        expect(workload.dayType, StudyDayType.reinforcement);
        expect(workload.allocation.newCards, 0);
        expect(
          workload.sessionCards.map((card) => card.id),
          isNot(contains('n0')),
        );

        final learningCard = card(
          'learning',
          priority: 0.2,
          seconds: 40,
          protected: true,
        );
        final queue = [
          card('now', priority: 1, seconds: 20, current: true),
          learningCard,
          for (final review in workload.sessionCards)
            card(review.id, priority: 1, seconds: 30),
        ];
        final decision = decide(
          elapsed: const Duration(minutes: 20),
          sittingGoal: const Duration(minutes: 5),
          queue: queue,
          replacements: [
            card('n0', priority: 5, seconds: 8, protected: true),
            card('shorter', priority: 2, seconds: 8),
          ],
        );

        expect(
          decision.steps.map((step) => step.removedId),
          isNot(contains('learning')),
        );
        expect(
          decision.steps.map((step) => step.replacementId),
          isNot(contains('n0')),
        );
        expect(progress.dailySessionPlan.dayType, StudyDayType.reinforcement);
        expect(progress.dailySessionPlan.cardIds, isNot(contains('n0')));
      },
    );
  });
}
