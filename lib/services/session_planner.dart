import 'dart:math' as math;

import '../core/models/kanji_card.dart';
import 'due_card_selector.dart';

/// One eligible card, already scored and timed by the scheduling layer.
class SessionCandidate {
  const SessionCandidate({
    required this.card,
    required this.priority,
    required this.estimated,
    required this.isNew,
    this.mustInclude = false,
  });

  final KanjiCard card;
  final double priority;

  /// Expected time for one showing.
  final Duration estimated;
  final bool isNew;

  /// Protected cards that always join the sitting: cards in their FSRS
  /// learning or relearning steps ([CardSchedule.isLearningProtected]), and
  /// kanji returning after a rest as new cards.
  ///
  /// They are selected even when that pushes the sitting past the time
  /// budget or the new-kanji cap, up to [SessionPlanner.followUpLimit]. Once FSRS graduates a card to review it
  /// drops this flag and competes on priority with other mature reviews.
  final bool mustInclude;

  /// Not deferred for the time budget: new kanji and [mustInclude] cards.
  bool get isProtected => isNew || mustInclude;

  /// Seconds reserved in the sitting. A new kanji is introduced and then
  /// retrieved before the sitting ends, so its one-showing estimate counts
  /// twice. A non-positive estimate still reserves one second per showing.
  int get reservedSeconds {
    final showing = math.max(1, estimated.inSeconds);
    return isNew ? showing * 2 : showing;
  }
}

/// The recommended sitting and the eligible cards that did not fit.
class PlannedSession {
  const PlannedSession({
    required this.selected,
    required this.overflow,
    required this.estimated,
    this.extension = Duration.zero,
  });

  static const empty = PlannedSession(
    selected: [],
    overflow: [],
    estimated: Duration.zero,
  );

  /// Study order for the normal session. New cards are spread through reviews.
  final List<SessionCandidate> selected;

  /// Eligible cards that did not fit, highest priority first.
  final List<SessionCandidate> overflow;

  final Duration estimated;

  /// Time past the budget reviews could fill. See
  /// [SessionPlanner.extensionFor].
  final Duration extension;
}

/// Picks cards for a time budget.
///
/// Protected cards are reserved first and are never dropped for time:
/// every new kanji allowed today, cards in their learning or relearning
/// steps, and kanji returning from a rest. Each new kanji reserves two
/// showings — the introduction and the retrieval later in the same
/// sitting. Mature reviews then fill whatever time is left, highest
/// priority first.
///
/// When protected cards are in the sitting and still fit inside the budget,
/// the budget stretches by up to [protectedGrace] (never by more than the
/// protected cards themselves cost), so a day with new or relearning kanji
/// does not squeeze out the reviews that would otherwise just fit. When the
/// protected cards alone pass the budget they are still included and mature
/// reviews wait for a later sitting.
///
/// Learning and relearning cards stop at [followUpLimit]. One long catch-up
/// day can send a hundred missed cards back at once, and the next sitting
/// must not become an hour because of it. The rest stay due and protected,
/// and come back over the following days.
///
/// Greedy and deterministic: ties break on card id, so the same inputs give
/// the same sitting. A review is skipped when it would push the sitting
/// past the cap, unless it is the only card and leaving it out would drop an
/// important review forever. Scoring stays outside this class.
class SessionPlanner {
  const SessionPlanner({
    this.upperTolerance = 1.0,
    this.protectedGrace = defaultProtectedGrace,
    this.arranger = const DueCardSelector(),
  });

  /// Soft extension of the daily budget for sittings with protected cards.
  static const Duration defaultProtectedGrace = Duration(seconds: 45);

  /// Learning and relearning time one sitting may hold: twice the budget,
  /// and never less than [minimumFollowUpLimit].
  static Duration followUpLimit(Duration budget) {
    final doubled = budget * 2;
    return doubled > minimumFollowUpLimit ? doubled : minimumFollowUpLimit;
  }

  static const Duration minimumFollowUpLimit = Duration(minutes: 5);

  /// How far past [budget] mature reviews may fill because the sitting
  /// holds [protectedTime] of protected cards: the smaller of that time and
  /// [grace].
  ///
  /// Zero when the protected cards alone already pass the budget. They are
  /// the overrun then, and mature reviews wait instead of adding to it.
  static Duration extensionFor(
    Duration protectedTime, {
    required Duration budget,
    Duration grace = defaultProtectedGrace,
  }) {
    if (protectedTime <= Duration.zero || grace <= Duration.zero) {
      return Duration.zero;
    }
    if (protectedTime > budget) return Duration.zero;
    return protectedTime < grace ? protectedTime : grace;
  }

  /// Reviews stop at the budget. 1.0 is a hard cap; new kanji may still
  /// push the sitting past it because every allowed new card is included.
  final double upperTolerance;

  /// See [defaultProtectedGrace]. Zero turns the soft extension off.
  final Duration protectedGrace;
  final DueCardSelector arranger;

  PlannedSession plan({
    required List<SessionCandidate> candidates,
    required Duration budget,
    required int maxNewCards,
    int Function(KanjiCard a, KanjiCard b) compareNewCards =
        compareKanjiLearnOrder,
  }) {
    if (budget.inSeconds <= 0 || candidates.isEmpty) {
      return PlannedSession.empty;
    }

    final capped = _capNewCards(candidates, maxNewCards, compareNewCards);
    if (capped.isEmpty) return PlannedSession.empty;

    final news = capped.where((candidate) => candidate.isNew).toList();
    final followUps =
        capped
            .where((candidate) => !candidate.isNew && candidate.mustInclude)
            .toList()
          ..sort(_byPriority);
    final reviews =
        capped
            .where((candidate) => !candidate.isNew && !candidate.mustInclude)
            .toList()
          ..sort(_byPriority);
    final chosen = <SessionCandidate>[];
    var used = 0;

    // 1. Reserve the protected cards, whatever the budget says.
    for (final candidate in news) {
      chosen.add(candidate);
      used += candidate.reservedSeconds;
    }
    final followUpCap = followUpLimit(budget).inSeconds;
    var followUpSeconds = 0;
    for (final candidate in followUps) {
      if (followUpSeconds + candidate.reservedSeconds > followUpCap) break;
      chosen.add(candidate);
      followUpSeconds += candidate.reservedSeconds;
    }
    used += followUpSeconds;

    // 2. Mature reviews fill what is left of the budget plus the soft
    //    extension the protected cards earned.
    final extension = extensionFor(
      Duration(seconds: used),
      budget: Duration(seconds: _upperSeconds(budget)),
      grace: protectedGrace,
    );
    final upper = _upperSeconds(budget) + extension.inSeconds;

    for (final candidate in reviews) {
      final seconds = candidate.reservedSeconds;
      if (chosen.isEmpty && seconds > upper) {
        chosen.add(candidate);
        used += seconds;
        break;
      }
      if (used + seconds <= upper) {
        chosen.add(candidate);
        used += seconds;
      }
    }

    final selectedIds = chosen.map((candidate) => candidate.card.id).toSet();
    final overflow =
        capped
            .where((candidate) => !selectedIds.contains(candidate.card.id))
            .toList()
          ..sort(_byPriority);

    return PlannedSession(
      selected: _arrange(chosen, compareNewCards),
      overflow: overflow,
      estimated: _sum(chosen),
      extension: extension,
    );
  }

  int _upperSeconds(Duration budget) {
    final scaled = (budget.inSeconds * upperTolerance).round();
    return scaled < budget.inSeconds ? budget.inSeconds : scaled;
  }

  List<SessionCandidate> _capNewCards(
    List<SessionCandidate> candidates,
    int maxNewCards,
    int Function(KanjiCard a, KanjiCard b) compareNewCards,
  ) {
    final limit = maxNewCards < 0 ? 0 : maxNewCards;
    final news = candidates.where((candidate) => candidate.isNew).toList()
      ..sort((a, b) {
        if (a.mustInclude != b.mustInclude) {
          return a.mustInclude ? -1 : 1;
        }
        return compareNewCards(a.card, b.card);
      });
    final returning = news.where((candidate) => candidate.mustInclude);
    final regular = news.where((candidate) => !candidate.mustInclude);
    final allowed = {
      for (final candidate in returning) candidate.card.id,
      for (final candidate in regular.take(limit)) candidate.card.id,
    };
    return candidates
        .where(
          (candidate) =>
              !candidate.isNew || allowed.contains(candidate.card.id),
        )
        .toList();
  }

  List<SessionCandidate> _arrange(
    List<SessionCandidate> chosen,
    int Function(KanjiCard a, KanjiCard b) compareNewCards,
  ) {
    final byId = {for (final candidate in chosen) candidate.card.id: candidate};
    final existing = chosen.where((candidate) => !candidate.isNew).toList()
      ..sort(_byPriority);
    final news = chosen.where((candidate) => candidate.isNew).toList()
      ..sort((a, b) => compareNewCards(a.card, b.card));
    final ordered = arranger.arrangeSession(
      existing: existing.map((candidate) => candidate.card).toList(),
      news: news.map((candidate) => candidate.card).toList(),
    );
    return [
      for (final card in ordered)
        if (byId[card.id] != null) byId[card.id]!,
    ];
  }

  Duration _sum(List<SessionCandidate> chosen) {
    var seconds = 0;
    for (final candidate in chosen) {
      seconds += candidate.reservedSeconds;
    }
    return Duration(seconds: seconds);
  }

  static int _byPriority(SessionCandidate a, SessionCandidate b) {
    final byScore = b.priority.compareTo(a.priority);
    if (byScore != 0) return byScore;
    return a.card.id.compareTo(b.card.id);
  }
}
