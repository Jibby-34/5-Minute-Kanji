import '../core/models/card_schedule.dart';
import '../core/models/kanji_card.dart';
import '../core/models/start_of_day.dart';
import 'new_card_spacing.dart';

/// JLPT section order, then card id.
///
/// Placement uses this inside a level. Study sessions order new kanji with
/// the curriculum priority service instead.
int compareKanjiLearnOrder(KanjiCard a, KanjiCard b) {
  final aLevel = JlptLevel.sectionOrder.indexOf(a.jlptLevel);
  final bLevel = JlptLevel.sectionOrder.indexOf(b.jlptLevel);
  final levelCompare = aLevel.compareTo(bLevel);
  if (levelCompare != 0) return levelCompare;
  return a.id.compareTo(b.id);
}

/// Picks cards for a sitting. SRS [CardSchedule.dueAt] is the ideal review
/// time; this class decides daily availability for today's study window.
class DueCardSelector {
  const DueCardSelector();

  bool isNew(CardSchedule? schedule) {
    return schedule == null || schedule.state == CardLearningState.newCard;
  }

  bool isPaused(CardSchedule? schedule) => schedule?.isTricky ?? false;

  /// Encountered cards that belong to today's study window.
  bool isEncounteredDue(
    CardSchedule? schedule,
    DateTime now, {
    StartOfDay startOfDay = StartOfDay.defaults,
  }) {
    return !isPaused(schedule) &&
        !isNew(schedule) &&
        isAvailableToday(schedule!, now, startOfDay: startOfDay);
  }

  bool isDue(
    CardSchedule? schedule,
    DateTime now, {
    StartOfDay startOfDay = StartOfDay.defaults,
  }) {
    if (isPaused(schedule)) return false;
    return isNew(schedule) ||
        isAvailableToday(schedule!, now, startOfDay: startOfDay);
  }

  /// True when [schedule] can be shown in today's sitting.
  ///
  /// Overdue cards and cards due later today are included. Cards due
  /// tomorrow or later are not. Does not change SRS intervals.
  bool isAvailableToday(
    CardSchedule schedule,
    DateTime now, {
    StartOfDay startOfDay = StartOfDay.defaults,
  }) {
    return schedule.dueAt.isBefore(startOfDay.startOfNextStudyDay(now));
  }

  List<KanjiCard> select({
    required List<KanjiCard> cards,
    required Map<String, CardSchedule> schedules,
    required DateTime now,
    required int limit,
    int? maxNewCards,
    StartOfDay startOfDay = StartOfDay.defaults,
  }) {
    if (limit <= 0) return const [];

    final learningDue = <KanjiCard>[];
    final reviewDue = <KanjiCard>[];
    final news = <KanjiCard>[];

    for (final card in cards) {
      final schedule = schedules[card.id];
      if (isPaused(schedule)) continue;
      if (isNew(schedule)) {
        news.add(card);
      } else if (isAvailableToday(schedule!, now, startOfDay: startOfDay)) {
        if (schedule.state == CardLearningState.learning) {
          learningDue.add(card);
        } else {
          reviewDue.add(card);
        }
      }
    }

    _sortByDueThenId(learningDue, schedules, now);
    _sortByDueThenId(reviewDue, schedules, now);
    news.sort(compareKanjiLearnOrder);

    final existingAvailable = learningDue.length + reviewDue.length;
    final int newTakeCount;
    final int existingTakeCount;
    if (maxNewCards == null) {
      existingTakeCount = existingAvailable < limit ? existingAvailable : limit;
      final leftover = limit - existingTakeCount;
      newTakeCount = news.length < leftover ? news.length : leftover;
    } else {
      final cappedNew = maxNewCards < 0 ? 0 : maxNewCards;
      newTakeCount = [
        cappedNew,
        news.length,
        limit,
      ].reduce((a, b) => a < b ? a : b);
      final leftover = limit - newTakeCount;
      existingTakeCount = existingAvailable < leftover
          ? existingAvailable
          : leftover;
    }

    final newTake = news.take(newTakeCount).toList();
    final existing = [
      ...learningDue,
      ...reviewDue,
    ].take(existingTakeCount).toList();

    return arrangeSession(existing: existing, news: newTake);
  }

  /// Spreads new cards through reviews for a sitting that was already chosen.
  /// See [NewCardSpacing].
  List<KanjiCard> arrangeSession({
    required List<KanjiCard> existing,
    required List<KanjiCard> news,
  }) {
    return const NewCardSpacing().arrange(reviews: existing, news: news).order;
  }

  int countDue({
    required List<KanjiCard> cards,
    required Map<String, CardSchedule> schedules,
    required DateTime now,
    StartOfDay startOfDay = StartOfDay.defaults,
  }) {
    var due = 0;
    for (final card in cards) {
      if (isEncounteredDue(schedules[card.id], now, startOfDay: startOfDay)) {
        due++;
      }
    }
    return due;
  }

  int countNew({
    required List<KanjiCard> cards,
    required Map<String, CardSchedule> schedules,
  }) {
    var n = 0;
    for (final card in cards) {
      if (isNew(schedules[card.id])) n++;
    }
    return n;
  }

  DateTime? nextFutureDue({
    required List<KanjiCard> cards,
    required Map<String, CardSchedule> schedules,
    required DateTime now,
    StartOfDay startOfDay = StartOfDay.defaults,
  }) {
    DateTime? next;
    for (final card in cards) {
      final schedule = schedules[card.id];
      if (schedule == null ||
          isPaused(schedule) ||
          isNew(schedule) ||
          isAvailableToday(schedule, now, startOfDay: startOfDay)) {
        continue;
      }
      if (next == null || schedule.dueAt.isBefore(next)) {
        next = schedule.dueAt;
      }
    }
    return next;
  }

  void _sortByDueThenId(
    List<KanjiCard> cards,
    Map<String, CardSchedule> schedules,
    DateTime now,
  ) {
    cards.sort((a, b) {
      final aDue = schedules[a.id]?.dueAt ?? now;
      final bDue = schedules[b.id]?.dueAt ?? now;
      final dueCompare = aDue.compareTo(bDue);
      if (dueCompare != 0) return dueCompare;
      return a.id.compareTo(b.id);
    });
  }
}
