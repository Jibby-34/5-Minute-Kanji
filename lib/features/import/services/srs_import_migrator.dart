import '../../../core/models/card_schedule.dart';
import '../../../services/kanji_status_resolver.dart';
import '../../../services/srs_engine.dart';
import '../models/imported_kanji.dart';

/// Turns [ImportedKanji] into the app's [CardSchedule].
///
/// The due date is the export's own timestamp. The interval is copied only
/// when the export stated one. After this write, reviews go through the
/// existing scheduler; this class does not score, cap, or reschedule them.
class SrsImportMigrator {
  const SrsImportMigrator();

  /// Far due date for a burned card that has no next review.
  ///
  /// This is not an interval. It only keeps a finished card out of today's
  /// queue, which is what a burn means. The stored interval stays empty
  /// unless the export included one.
  static final DateTime burnedNotDue = DateTime.utc(9999, 1, 1);

  /// Whether [incoming] should replace [existing].
  ///
  /// A blank card, an unreviewed Mark as Known, and an untouched placement
  /// confirmation give way to a real export. A card the learner has already
  /// reviewed here stays unless the export was recorded after that review.
  /// Repeating the same file does not refresh a card it already wrote.
  bool shouldReplace(CardSchedule? existing, ImportedKanji incoming) {
    if (!incoming.hasUsableScheduling) return false;
    if (existing == null || _isBlank(existing)) return true;
    if (!existing.imported && _isUntouchedGuess(existing)) return true;

    final stamp = incoming.progressStamp;
    final reviewed = existing.lastReviewedAt;
    if (reviewed != null) {
      return stamp != null && stamp.isAfter(reviewed);
    }
    if (existing.imported) {
      if (stamp == null) return false;
      final previous = existing.importUpdatedAt;
      if (previous != null && !stamp.isAfter(previous)) return false;
      return true;
    }
    return false;
  }

  /// The schedule to store, or null when the export cannot place the card.
  CardSchedule? scheduleFor({
    required String cardId,
    required ImportedKanji incoming,
  }) {
    if (!incoming.hasUsableScheduling || cardId.isEmpty) return null;

    final burned = incoming.isBurned;
    final dueAt = burned ? burnedNotDue : incoming.dueAt;
    if (dueAt == null) return null;

    final stage = incoming.srsStage;
    // A source with no stage number is a review card when it states an
    // interval and is not still in learning. WaniKani always sets a stage,
    // so this does not change those imports.
    final statedReview =
        stage == null &&
        !burned &&
        !incoming.isLearning &&
        (incoming.interval ?? Duration.zero) > Duration.zero;
    final passed =
        burned ||
        statedReview ||
        (stage != null && stage >= 5) ||
        (incoming.metadata.containsKey('passed_at') &&
            (stage == null || stage >= 5));

    final interval = incoming.interval ?? Duration.zero;
    // Without a stated interval, a mature card would be read as one learned
    // two days ago and come back far too often.
    final gap = passed && !burned && interval == Duration.zero
        ? incoming.stageGap
        : null;

    return CardSchedule(
      cardId: cardId,
      state: passed ? CardLearningState.review : CardLearningState.learning,
      reviewCount: incoming.reviewCount ?? 0,
      correctCount: 0,
      incorrectCount: 0,
      dueAt: dueAt,
      interval: interval,
      ease: 2.5,
      lastReviewedAt: _metadataDate(incoming, 'last_reviewed_at'),
      consecutiveGoodCount: burned
          ? KanjiStatusResolver.masteredConsecutiveGoods
          : 0,
      introducedAsKnown: true,
      imported: true,
      importUpdatedAt: incoming.progressStamp,
      stability: gap == null ? null : gap.inSeconds / Duration.secondsPerDay,
      // Rests with the other tricky kanji and comes back one a day.
      trickyAtStudyDay: _isLeech(incoming) ? 0 : null,
    );
  }
}

bool _isBlank(CardSchedule schedule) {
  return schedule.state == CardLearningState.newCard &&
      schedule.reviewCount == 0 &&
      schedule.lastReviewedAt == null &&
      !schedule.isTricky &&
      !schedule.returningFromTricky;
}

/// Mark as Known waiting for its first review, or a placement confirmation
/// that has not been studied. Both are guesses, not a review history.
bool _isUntouchedGuess(CardSchedule schedule) {
  if (schedule.lastReviewedAt != null || schedule.reviewCount != 0) {
    return false;
  }
  if (schedule.awaitsFirstKnownReview) return true;
  return schedule.state == CardLearningState.learning &&
      schedule.interval >= const Duration(days: 1);
}

/// Suspended after as many misses as make a kanji tricky here. Anki does this
/// by itself, so the learner may not know the kanji went missing.
bool _isLeech(ImportedKanji item) {
  if (item.metadata['held'] != 'suspended') return false;
  final lapses = int.tryParse(item.metadata['lapses'] ?? '') ?? 0;
  return lapses >= SrsEngine.incorrectsToBecomeTricky;
}

DateTime? _metadataDate(ImportedKanji item, String key) {
  final raw = item.metadata[key];
  if (raw == null || raw.isEmpty) return null;
  return DateTime.tryParse(raw);
}
