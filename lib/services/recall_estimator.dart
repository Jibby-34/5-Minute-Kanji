import '../core/models/card_schedule.dart';
import '../core/models/review.dart';
import 'fsrs_memory.dart';

/// Estimates the chance a card is recalled right now.
///
/// Reads FSRS retrievability from the card's memory state, so the session
/// planner, the priority scorer and Reinforcement Day use the same memory
/// model that schedules the card. Older saves are seeded from their interval
/// and ease (see [FsrsMemory.memoryOf]).
class RecallEstimator {
  const RecallEstimator();

  /// Probability in `0.0`–`1.0`. New cards have not been recalled yet.
  double probability({
    required CardSchedule? schedule,
    required DateTime now,
    required bool isNew,
  }) {
    if (isNew ||
        schedule == null ||
        schedule.state == CardLearningState.newCard) {
      return 0;
    }

    final recall =
        FsrsMemory.retrievabilityOf(schedule, now) ?? _unrated(schedule, now);
    return recall.clamp(0.0, 0.99);
  }

  /// A learning card with no answer yet (a Learn introduction, a placement
  /// guess or an imported learning card). FSRS has no memory state until the
  /// first rating, so read it as a first Good from when the interval began.
  double _unrated(CardSchedule schedule, DateTime now) {
    final start = schedule.dueAt.subtract(schedule.interval);
    return FsrsMemory.retrievability(
      stability: FsrsMemory.initialStability(
        FsrsMemory.ratingFor(ReviewResult.good),
      ),
      elapsed: now.difference(start),
    );
  }
}
