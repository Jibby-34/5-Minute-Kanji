import 'package:fsrs/fsrs.dart' as fsrs;

import '../core/models/card_schedule.dart';
import '../core/models/review.dart';
import 'fsrs_memory.dart';
import 'initial_known_card_schedule.dart';
import 'srs_scheduler.dart';

/// The app's SRS scheduler. Ratings go through FSRS ([FsrsMemory]); this
/// class keeps the app-specific rules around it: the Learn introduction,
/// Mark as Known, and resting kanji that are missed too often (tricky).
///
/// Deterministic: FSRS fuzzing is off, so the same card, answer and time
/// always give the same schedule.
class SrsEngine implements SrsScheduler {
  const SrsEngine();

  /// Legacy ease for new saves. FSRS does not read or change it.
  static const double defaultEase = 2.5;

  /// First learning/relearning step: the same-sitting retry after Again.
  static const Duration againInterval = FsrsMemory.sameSittingStep;

  /// Second learning/relearning step: after a first Good the card is shown
  /// again a day later, before FSRS graduates it to review.
  static const Duration graduatingInterval = FsrsMemory.nextDayStep;

  /// Delay after Learn before the card is eligible for retrieval.
  /// Tune independently of Again / Hard / Good intervals.
  static const Duration newLearnInterval = Duration(minutes: 10);

  /// Nominal center of the legacy first Mark-as-Known interval (~30 days).
  ///
  /// Mark as Known passes a proficiency-adjusted interval instead. This
  /// default is only used when that interval is omitted. Again / Good do
  /// not use it.
  static const Duration knownInterval = Duration(days: 30);

  /// Misses (Again) before a card is pulled from reviews.
  static const int incorrectsToBecomeTricky = 8;

  /// Study days the card sits out before returning as new.
  static const int trickyRestStudyDays = 7;

  @override
  CardSchedule introduce({
    required CardSchedule current,
    required DateTime now,
  }) {
    if (current.state != CardLearningState.newCard) return current;
    // FSRS learning step 0. Learn is an introduction, not a rating, so
    // stability and difficulty come from the first answer.
    return current.copyWith(
      state: CardLearningState.learning,
      interval: newLearnInterval,
      dueAt: now.add(newLearnInterval),
      returningFromTricky: false,
      learningStep: 0,
      relearning: false,
    );
  }

  @override
  CardSchedule markAsKnown({
    required CardSchedule current,
    required DateTime now,
    Duration? interval,
    Duration? firstReviewIn,
  }) {
    if (current.state != CardLearningState.newCard) return current;
    final initial =
        interval ?? calculateInitialKnownCardSchedule(current.cardId);
    // Seeded the same way as older saves: the chosen first interval is the
    // stability that FSRS would schedule one interval ahead.
    final seeded = current.copyWith(
      state: CardLearningState.review,
      interval: initial,
      dueAt: now.add(initial),
      introducedAsKnown: true,
      clearLearningStep: true,
      relearning: false,
    );
    // FSRS counts elapsed time from one interval before the due date, so the
    // interval has to be the real wait. Stability keeps the estimate.
    final wait = firstReviewIn ?? initial;
    return seeded.copyWith(
      interval: wait,
      dueAt: now.add(wait),
      stability: FsrsMemory.seedStability(seeded),
      difficulty: FsrsMemory.seedDifficulty(seeded.ease),
    );
  }

  @override
  CardSchedule schedule({
    required CardSchedule current,
    required ReviewResult result,
    required DateTime now,
    int studyDays = 0,
  }) {
    final before = FsrsMemory.toCard(current);
    final after = FsrsMemory.review(current, result, now);
    final lapsed =
        before.state == fsrs.State.review && result == ReviewResult.again;
    final inReview = after.state == fsrs.State.review;
    final dueAt = now.isUtc ? after.due : after.due.toLocal();

    final again = result == ReviewResult.again;
    final incorrect = current.incorrectCount + (again ? 1 : 0);
    final becomesTricky =
        again && !current.isTricky && incorrect >= incorrectsToBecomeTricky;

    return CardSchedule(
      cardId: current.cardId,
      state: inReview ? CardLearningState.review : CardLearningState.learning,
      reviewCount: current.reviewCount + 1,
      correctCount: current.correctCount + (again ? 0 : 1),
      incorrectCount: incorrect,
      dueAt: dueAt,
      interval: dueAt.difference(now),
      ease: current.ease,
      lastReviewedAt: now,
      consecutiveGoodCount: result == ReviewResult.good
          ? current.consecutiveGoodCount + 1
          : 0,
      introducedAsKnown: current.introducedAsKnown,
      trickyAtStudyDay: becomesTricky ? studyDays : current.trickyAtStudyDay,
      returningFromTricky: current.returningFromTricky,
      imported: current.imported,
      importUpdatedAt: current.importUpdatedAt,
      stability: after.stability,
      difficulty: after.difficulty,
      learningStep: inReview ? null : after.step,
      relearning: after.state == fsrs.State.relearning,
      lapses: current.lapses + (lapsed ? 1 : 0),
    );
  }

  /// The one tricky card, if any, that comes back now.
  ///
  /// Several cards can finish their rest together. Only the one that has
  /// been waiting longest returns. The next waits until a later day, and
  /// none return when [alreadyReturnedToday] is set.
  List<CardSchedule> reviveDueTricky({
    required Iterable<CardSchedule> schedules,
    required int studyDays,
    required DateTime now,
    bool alreadyReturnedToday = false,
  }) {
    if (alreadyReturnedToday) return const [];
    final nextId =
        _returnOffsets(
              schedules: schedules,
              studyDays: studyDays,
              alreadyReturnedToday: false,
            ).entries
            .where((entry) => entry.value == 0)
            .map((entry) => entry.key)
            .firstOrNull;
    if (nextId == null) return const [];
    CardSchedule? current;
    for (final schedule in schedules) {
      if (schedule.cardId == nextId) {
        current = schedule;
        break;
      }
    }
    final next = current == null
        ? null
        : reviveIfReady(current, studyDays: studyDays, now: now);
    if (next == null) return const [];
    return [next];
  }

  /// Days until [current] comes back, including the one-per-day line.
  int daysUntilTrickyReturn(
    CardSchedule current, {
    required Iterable<CardSchedule> schedules,
    required int studyDays,
    bool alreadyReturnedToday = false,
  }) {
    if (!current.isTricky) return 0;
    return _returnOffsets(
          schedules: schedules,
          studyDays: studyDays,
          alreadyReturnedToday: alreadyReturnedToday,
        )[current.cardId] ??
        studyDaysRemaining(current, studyDays);
  }

  /// Waiting tricky cards in the order they come back.
  Map<String, int> _returnOffsets({
    required Iterable<CardSchedule> schedules,
    required int studyDays,
    required bool alreadyReturnedToday,
  }) {
    final waiting = schedules.where((schedule) => schedule.isTricky).toList()
      ..sort((a, b) {
        // A pile of imported ones must not hold up kanji missed here.
        final byOrigin = (_missedElsewhere(a) ? 1 : 0).compareTo(
          _missedElsewhere(b) ? 1 : 0,
        );
        if (byOrigin != 0) return byOrigin;
        final byStamp = (a.trickyAtStudyDay ?? 0).compareTo(
          b.trickyAtStudyDay ?? 0,
        );
        if (byStamp != 0) return byStamp;
        return a.cardId.compareTo(b.cardId);
      });
    final offsets = <String, int>{};
    var cursor = alreadyReturnedToday ? 1 : 0;
    for (final card in waiting) {
      final rest = studyDaysRemaining(card, studyDays);
      final offset = rest > cursor ? rest : cursor;
      offsets[card.cardId] = offset;
      cursor = offset + 1;
    }
    return offsets;
  }

  bool _missedElsewhere(CardSchedule card) =>
      card.imported && card.incorrectCount == 0;

  /// Ends a tricky kanji's rest by hand and keeps its progress.
  ///
  /// Unlike [reviveIfReady], the card does not start over as new: it goes
  /// back to reviews in the state it was pulled in, due now. The miss count
  /// restarts, so one more Again does not send it straight back.
  CardSchedule restoreTricky({
    required CardSchedule current,
    required DateTime now,
  }) {
    if (!current.isTricky) return current;
    return current.copyWith(
      clearTricky: true,
      incorrectCount: 0,
      dueAt: current.dueAt.isAfter(now) ? now : current.dueAt,
    );
  }

  CardSchedule? reviveIfReady(
    CardSchedule current, {
    required int studyDays,
    required DateTime now,
  }) {
    if (!current.isTricky) return null;
    if (studyDaysRemaining(current, studyDays) > 0) return null;
    return CardSchedule.fresh(current.cardId, now).copyWith(
      returningFromTricky: true,
      // Still not a kanji first learned in this app.
      imported: current.imported,
      importUpdatedAt: current.importUpdatedAt,
    );
  }

  int studyDaysRemaining(CardSchedule current, int studyDays) {
    final stamped = current.trickyAtStudyDay;
    if (stamped == null) return 0;
    final left = trickyRestStudyDays - (studyDays - stamped);
    return left < 0 ? 0 : left;
  }
}
