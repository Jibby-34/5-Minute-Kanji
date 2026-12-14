import '../core/models/card_schedule.dart';
import '../core/models/kanji_card.dart';
import '../core/models/practice_offer.dart';
import '../core/models/review.dart';
import '../core/models/start_of_day.dart';
import 'card_time_estimator.dart';
import 'recall_estimator.dart';
import 'srs_scheduler.dart';

/// Sizes the optional practice and predicts what it is worth.
///
/// Both predictions come from [RecallEstimator] and the app's own scheduler.
/// Nothing is saved.
class PracticeOfferBuilder {
  const PracticeOfferBuilder({
    required this.scheduler,
    this.recall = const RecallEstimator(),
  });

  /// When recall is compared. Right after a review every card reads close to
  /// 100%, so the comparison is made a day later.
  static const Duration recallHorizon = Duration(days: 1);

  final SrsScheduler scheduler;
  final RecallEstimator recall;

  /// Takes cards from [ranked] until their estimates cover [remaining], the
  /// time left in today's goal. The last card may run past it.
  ///
  /// [ranked] must already hold only reviews that can be studied now. Returns
  /// null when there is nothing to offer.
  PracticeOffer? build({
    required List<KanjiCard> ranked,
    required Map<String, CardSchedule> schedules,
    required Duration remaining,
    required DateTime now,
    required StartOfDay startOfDay,
    required CardTimeEstimator estimator,
    int studyDays = 0,
  }) {
    final todayStart = startOfDay.startOfStudyDate(startOfDay.studyDate(now));
    final later = now.add(recallHorizon);
    final cards = <KanjiCard>[];
    var estimated = Duration.zero;
    var overdue = 0;
    var stopped = 0.0;
    var practiced = 0.0;
    var predicted = 0;

    for (final card in ranked) {
      if (estimated >= remaining) break;
      final schedule = schedules[card.id];
      if (schedule == null || schedule.state == CardLearningState.newCard) {
        continue;
      }
      cards.add(card);
      estimated += estimator.estimate(schedule, isNew: false);
      if (schedule.dueAt.isBefore(todayStart)) overdue++;

      // The answer is not known yet. Weigh a Good and an Again by how likely
      // the card is to be remembered right now.
      final chance = _recallAt(schedule, now);
      double after(ReviewResult result) => _recallAt(
        scheduler.schedule(
          current: schedule,
          result: result,
          now: now,
          studyDays: studyDays,
        ),
        later,
      );
      final without = _recallAt(schedule, later);
      final with_ =
          chance * after(ReviewResult.good) +
          (1 - chance) * after(ReviewResult.again);
      if (!without.isFinite || !with_.isFinite) continue;
      stopped += without;
      practiced += with_;
      predicted++;
    }

    if (cards.isEmpty) return null;
    // An average over only some of the cards would misdescribe the offer.
    final complete = predicted == cards.length;
    return PracticeOffer(
      cards: List.unmodifiable(cards),
      estimated: estimated,
      recallIfStopped: complete ? stopped / predicted : null,
      recallIfPracticed: complete ? practiced / predicted : null,
      overdueCount: overdue,
    );
  }

  double _recallAt(CardSchedule schedule, DateTime when) {
    return recall.probability(schedule: schedule, now: when, isNew: false);
  }
}
