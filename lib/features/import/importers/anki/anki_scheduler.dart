import '../../models/imported_kanji.dart';
import '../../models/import_source.dart';

/// One Anki card's scheduling columns, already copied off the database row.
class AnkiScheduleCard {
  const AnkiScheduleCard({
    required this.id,
    required this.deckId,
    required this.type,
    required this.queue,
    required this.due,
    required this.intervalDays,
    required this.reps,
    required this.lapses,
    required this.modSeconds,
    this.lastReviewedAt,
  });

  final String id;
  final String deckId;

  /// 0 new, 1 learning, 2 review, 3 relearning.
  final int type;

  /// 0 new, 1 learning, 2 review, 3 day learning, negative suspended or buried.
  final int queue;

  /// Queue position, unix seconds, or a day count. The queue decides which.
  final int due;

  /// Positive values are days. Negative values are seconds. Zero is unset.
  final int intervalDays;
  final int reps;
  final int lapses;
  final int modSeconds;
  final DateTime? lastReviewedAt;
}

/// Due date and interval taken from Anki's own columns.
///
/// Review due dates are day counts from the collection creation instant.
/// Learning due dates are unix seconds. A new card's due position is not a
/// date and does not become an interval.
class AnkiScheduler {
  const AnkiScheduler();

  /// Kept out of the study queue. Not an interval and not a burn.
  static final DateTime notInQueue = DateTime.utc(9999, 1, 1);

  ImportedKanji toImported({
    required String character,
    required String noteId,
    required String deckName,
    required AnkiScheduleCard card,
    required int collectionCreatedSeconds,
  }) {
    final held = _held(card.queue);
    final dueAt = _dueAt(card, collectionCreatedSeconds);
    final interval = _interval(card);
    final reviewed = card.lastReviewedAt?.toUtc();
    final updated = card.modSeconds > 0
        ? DateTime.fromMillisecondsSinceEpoch(
            card.modSeconds * 1000,
            isUtc: true,
          )
        : null;
    final metadata = <String, String>{
      'stage_label': _label(card, held),
      'anki_note_id': noteId,
      'anki_card_id': card.id,
      'anki_deck': deckName,
      'anki_type': '${card.type}',
      'anki_queue': '${card.queue}',
      'held': ?held,
      'updated_at': ?updated?.toIso8601String(),
      'last_reviewed_at': ?reviewed?.toIso8601String(),
      if (card.lapses > 0) 'lapses': '${card.lapses}',
    };

    return ImportedKanji(
      character: character,
      source: ImportSource.anki,
      sourceSubjectId: noteId,
      interval: interval,
      dueAt: dueAt,
      reviewCount: card.reps > 0 ? card.reps : null,
      isLearning: card.type == 1,
      isRelearning: card.type == 3,
      metadata: Map.unmodifiable(metadata),
    );
  }

  /// The card whose progress should stand for this kanji.
  ///
  /// Review counts and intervals are not added together. One card wins.
  AnkiScheduleCard prefer(AnkiScheduleCard next, AnkiScheduleCard current) {
    final nextRank = _rank(next);
    final currentRank = _rank(current);
    if (nextRank != currentRank) return nextRank > currentRank ? next : current;
    final nextInterval = _interval(next) ?? Duration.zero;
    final currentInterval = _interval(current) ?? Duration.zero;
    if (nextInterval != currentInterval) {
      return nextInterval > currentInterval ? next : current;
    }
    final nextStamp = _stamp(next);
    final currentStamp = _stamp(current);
    if (nextStamp != null &&
        currentStamp != null &&
        !nextStamp.isAtSameMomentAs(currentStamp)) {
      return nextStamp.isAfter(currentStamp) ? next : current;
    }
    if (next.reps != current.reps) {
      return next.reps > current.reps ? next : current;
    }
    return current;
  }
}

const int _unixSecondsFloor = 1000000000;

DateTime? _dueAt(AnkiScheduleCard card, int createdSeconds) {
  if (card.queue < 0) {
    if (card.type == 0 && card.intervalDays == 0 && card.reps == 0) return null;
    // Burying only hides a card until the next day, so it keeps its own due
    // date. Suspending has no end.
    final due = _held(card.queue) == 'buried'
        ? _buriedDueAt(card, createdSeconds)
        : null;
    return due ?? AnkiScheduler.notInQueue;
  }
  return _queuedDueAt(card, card.queue, createdSeconds);
}

/// A buried card's own due date. Its queue no longer says how to read
/// [AnkiScheduleCard.due], so the card type and the size of the number do.
DateTime? _buriedDueAt(AnkiScheduleCard card, int createdSeconds) {
  if (card.type == 0) return null;
  final queue = card.type != 2 && card.due >= _unixSecondsFloor ? 1 : 2;
  return _queuedDueAt(card, queue, createdSeconds);
}

DateTime? _queuedDueAt(AnkiScheduleCard card, int queue, int createdSeconds) {
  switch (queue) {
    case 1:
    case 4:
      if (card.due < _unixSecondsFloor) return null;
      return DateTime.fromMillisecondsSinceEpoch(card.due * 1000, isUtc: true);
    case 2:
    case 3:
      if (createdSeconds <= 0) return null;
      if (card.due < -36500 || card.due > 36500) return null;
      return DateTime.fromMillisecondsSinceEpoch(
        createdSeconds * 1000,
        isUtc: true,
      ).add(Duration(days: card.due));
    default:
      return null;
  }
}

Duration? _interval(AnkiScheduleCard card) {
  if (card.type == 0) return null;
  if (card.intervalDays < 0) {
    final seconds = -card.intervalDays;
    if (seconds <= 0 || seconds > 86400 * 21) return null;
    return Duration(seconds: seconds);
  }
  if (card.intervalDays == 0) return null;
  if (card.intervalDays > 36500) return null;
  return Duration(days: card.intervalDays);
}

String? _held(int queue) {
  if (queue == -1) return 'suspended';
  if (queue == -2 || queue == -3) return 'buried';
  return null;
}

String _label(AnkiScheduleCard card, String? held) {
  if (held == 'suspended') return 'Suspended';
  if (held == 'buried') return 'Buried';
  return switch (card.type) {
    1 => 'Learning',
    2 => 'Review',
    3 => 'Relearning',
    _ => 'New',
  };
}

int _rank(AnkiScheduleCard card) {
  var score = 0;
  if (_dueAt(card, 1) != null || (card.queue >= 2 && card.intervalDays > 0)) {
    score += 16;
  }
  if (card.queue >= 0) score += 8;
  if (card.type == 2 && card.intervalDays > 0) score += 4;
  if (card.type == 3) score += 2;
  if (card.type == 1) score += 1;
  return score;
}

DateTime? _stamp(AnkiScheduleCard card) {
  final reviewed = card.lastReviewedAt;
  final updated = card.modSeconds > 0
      ? DateTime.fromMillisecondsSinceEpoch(card.modSeconds * 1000, isUtc: true)
      : null;
  if (reviewed == null) return updated;
  if (updated == null) return reviewed;
  return reviewed.isAfter(updated) ? reviewed : updated;
}
