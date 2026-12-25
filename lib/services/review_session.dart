import '../core/models/kanji_card.dart';
import '../core/models/review.dart';
import 'adaptive_session_adjuster.dart';
import 'new_card_spacing.dart';

/// In-memory queue for one study sitting. Duration comes from [config], not a hardcoded 5.
class ReviewSession {
  ReviewSession({
    required this.config,
    required List<KanjiCard> cards,
    this.isPractice = false,
    DateTime? startTime,
  }) : startTime = startTime ?? DateTime.now(),
       initialCount = cards.length,
       _pool = List<KanjiCard>.from(cards),
       _queue = List<KanjiCard>.from(cards);

  static const requeueOffset = NewCardSpacing.secondPassGap;

  final ReviewSessionConfig config;
  final bool isPractice;
  final DateTime startTime;
  final int initialCount;
  final List<KanjiCard> _pool;
  final List<KanjiCard> _queue;
  final Set<String> _seenIds = {};
  final Set<String> _againIds = {};
  final Set<String> _droppedIds = {};
  final Set<String> _relearningProtected = {};

  /// Original planned cost of a card answered Again. The follow-up showing
  /// is budgeted at this amount, so the card costs about twice what the
  /// sitting planned.
  final Map<String, Duration> _againBudgets = {};

  /// Active time on the first Again. A fast miss still reserves the rest of
  /// [_againBudgets] on top of the clock.
  final Map<String, Duration> _againSpent = {};

  /// Showing number each follow-up waits for, by card id.
  final Map<String, int> _followUpAt = {};

  /// Cards finished in this sitting, counting repeats.
  int _shown = 0;

  /// [_shown] right after the last introduction.
  int _lastNewAt = 0;
  int _passedCount = 0;
  int _trimsMade = 0;
  int _additionsMade = 0;

  /// Cards originally selected for this sitting. Used to re-offer due cards.
  List<KanjiCard> get pool => List<KanjiCard>.unmodifiable(_pool);

  List<KanjiCard> get queued => List<KanjiCard>.unmodifiable(_queue);

  KanjiCard? get current => _queue.isEmpty ? null : _queue.first;

  bool get isComplete => _queue.isEmpty;

  bool hasReviewed(String cardId) => _seenIds.contains(cardId);

  int get remaining => _queue.length;

  int get reviewedCount => _seenIds.length;

  int get againCount => _againIds.length;

  int get successfulCount => reviewedCount - againCount;

  /// Reviews taken out of this sitting. They stay due for a later one.
  Set<String> get droppedIds => Set.unmodifiable(_droppedIds);

  /// Again answers from this sitting. The follow-up review stays in the queue.
  bool isRelearningProtected(String cardId) =>
      _relearningProtected.contains(cardId);

  /// Planned cost of [cardId] before it was answered Again. Null until then.
  ///
  /// A review stores one showing. A new kanji stores the introduction plus
  /// its retrieval. The follow-up is estimated at this same amount.
  Duration? againBudgetFor(String cardId) => _againBudgets[cardId];

  /// Active seconds on the first Again. Null until [rememberAgainBudget].
  Duration? againSpentFor(String cardId) => _againSpent[cardId];

  /// Keeps the first Again's budget. A later miss in the same sitting does
  /// not replace it with the shorter learning pace.
  void rememberAgainBudget(
    String cardId,
    Duration budget, {
    Duration spent = Duration.zero,
  }) {
    _againBudgets.putIfAbsent(cardId, () => budget);
    _againSpent.putIfAbsent(cardId, () => spent);
  }

  bool isDropped(String cardId) => _droppedIds.contains(cardId);

  /// Remove or swap steps already applied in this sitting.
  int get trimsMade => _trimsMade;

  /// Due reviews appended because this sitting was short.
  int get additionsMade => _additionsMade;

  /// Remove, swap, or add steps already applied in this sitting.
  int get adjustmentsMade => _trimsMade + _additionsMade;

  /// 1-based index shown as `n / total`. Requeued cards cap at [initialCount].
  int get displayIndex {
    if (initialCount == 0) return 0;
    return (_passedCount + 1).clamp(1, initialCount);
  }

  Duration elapsedAt(DateTime now) {
    final value = now.difference(startTime);
    return value.isNegative ? Duration.zero : value;
  }

  /// Finish the Learn flow: drop the current card without an immediate review.
  KanjiCard? completeIntroduction() {
    if (_queue.isEmpty) return null;
    final card = _queue.removeAt(0);
    _seenIds.add(card.id);
    _shown++;
    _lastNewAt = _shown;
    _passedCount++;
    return card;
  }

  /// Drop the current card without learning it or counting it as reviewed.
  ///
  /// Used when the free trial blocks a new kanji that is already queued.
  /// Removing it from the pool keeps the due-card pass from offering it again
  /// in this sitting.
  void discardCurrent() {
    if (_queue.isEmpty) return;
    final card = _queue.removeAt(0);
    _pool.removeWhere((pooled) => pooled.id == card.id);
  }

  /// Queues the optional practice once the sitting's queue has emptied.
  ///
  /// A card the time budget trimmed from this sitting is taken back.
  void addPractice(Iterable<KanjiCard> cards) {
    for (final card in cards) {
      if (_seenIds.contains(card.id)) continue;
      if (_queue.any((queued) => queued.id == card.id)) continue;
      _droppedIds.remove(card.id);
      if (!_pool.any((pooled) => pooled.id == card.id)) _pool.add(card);
      _queue.add(card);
    }
  }

  /// Put due session cards back in play. Missing cards keep [dueCards] order
  /// and are mixed a few places later, so a just-learned card does not jump
  /// ahead of the remaining reviews and new cards.
  void offerDue(List<KanjiCard> dueCards) {
    if (dueCards.isEmpty) return;
    final queuedIds = _queue.map((card) => card.id).toSet();
    final missing = dueCards
        .where(
          (card) =>
              !queuedIds.contains(card.id) && !_droppedIds.contains(card.id),
        )
        .toList();
    if (missing.isEmpty) return;
    final insertAt = requeueOffset.clamp(0, _queue.length);
    _queue.insertAll(insertAt, missing);
    for (final card in missing) {
      _followUpAt[card.id] = _shown + requeueOffset;
    }
  }

  /// Lays out the rest of the queue so new kanji and their second passes keep
  /// their distance. See [NewCardSpacing].
  ///
  /// Call this whenever the queue changes, before the next card is shown.
  /// Reviews and new kanji each keep their own order.
  void spaceNewCards({required bool Function(KanjiCard card) isNew}) {
    final split = _split(isNew);
    final spaced = const NewCardSpacing().arrange(
      reviews: split.reviews,
      news: split.news,
      followUps: split.followUps,
      sinceNew: _shown - _lastNewAt,
    );
    _queue
      ..clear()
      ..addAll(spaced.order);
  }

  /// How many queued reviews must stay for new kanji to keep their spacing.
  int reviewsNeededForSpacing({
    required bool Function(KanjiCard card) isNew,
    required bool Function(KanjiCard card) awaitsSecondPass,
  }) {
    final split = _split(isNew, awaitsSecondPass: awaitsSecondPass);
    return const NewCardSpacing().reviewsNeeded(
      reviewCount: split.reviews.length,
      newCount: split.news.length,
      followUps: split.followUps,
      sinceNew: _shown - _lastNewAt,
    );
  }

  /// Whether [cardId] is queued for another showing in this sitting.
  bool isFollowUp(String cardId) => _followUpAt.containsKey(cardId);

  ({
    List<KanjiCard> reviews,
    List<KanjiCard> news,
    List<SpacedFollowUp<KanjiCard>> followUps,
  })
  _split(
    bool Function(KanjiCard card) isNew, {
    bool Function(KanjiCard card)? awaitsSecondPass,
  }) {
    final reviews = <KanjiCard>[];
    final news = <KanjiCard>[];
    final followUps = <SpacedFollowUp<KanjiCard>>[];
    for (final card in _queue) {
      final showAt = _followUpAt[card.id];
      if (isNew(card)) {
        news.add(card);
      } else if (showAt != null) {
        followUps.add(
          SpacedFollowUp(
            card,
            dueIn: showAt - _shown,
            isNew: awaitsSecondPass?.call(card) ?? false,
          ),
        );
      } else {
        reviews.add(card);
      }
    }
    return (reviews: reviews, news: news, followUps: followUps);
  }

  /// Apply a rating to the current card. Returns the card just rated.
  KanjiCard? recordRating(ReviewResult result, {bool requeueOnAgain = true}) {
    if (_queue.isEmpty) return null;
    final card = _queue.removeAt(0);
    _seenIds.add(card.id);
    _shown++;
    _followUpAt.remove(card.id);

    if (result == ReviewResult.again) {
      _againIds.add(card.id);
      _relearningProtected.add(card.id);
      if (requeueOnAgain) {
        final insertAt = requeueOffset.clamp(0, _queue.length);
        _queue.insert(insertAt, card);
        _followUpAt[card.id] = _shown + requeueOffset;
      }
    } else {
      _passedCount++;
    }
    return card;
  }

  /// Drops, replaces, or appends future cards. The card on screen stays.
  ///
  /// An appended card that was dropped earlier in this sitting is taken back.
  ///
  /// A dropped card remains in the pool, so a later sitting can still draw
  /// it, and leaves SRS, due dates, and history untouched. Any other added
  /// card is a due review that was not in this sitting. [steps] come from the
  /// adaptive queue adjuster.
  void applyAdaptiveSteps(List<AdaptiveQueueStep> steps) {
    for (final step in steps) {
      if (step.isAddition) {
        final added = step.replacement;
        if (added == null) continue;
        if (_seenIds.contains(added.id)) continue;
        if (_queue.any((card) => card.id == added.id)) continue;
        _droppedIds.remove(added.id);
        if (!_pool.any((card) => card.id == added.id)) {
          _pool.add(added);
        }
        _queue.add(added);
        _additionsMade++;
        continue;
      }
      final removedId = step.removedId;
      if (removedId == null) continue;
      if (_queue.isEmpty || removedId == _queue.first.id) continue;
      final index = _queue.indexWhere((card) => card.id == removedId);
      if (index <= 0) continue;
      _droppedIds.add(removedId);
      final replacement = step.replacement;
      if (replacement == null ||
          _droppedIds.contains(replacement.id) ||
          _queue.any((card) => card.id == replacement.id)) {
        _queue.removeAt(index);
      } else {
        _queue[index] = replacement;
        if (!_pool.any((card) => card.id == replacement.id)) {
          _pool.add(replacement);
        }
      }
      _trimsMade++;
    }
  }

  /// Queue, pool, and counts as they are right now.
  ReviewSessionCheckpoint checkpoint() {
    return ReviewSessionCheckpoint(
      pool: List<KanjiCard>.from(_pool),
      queue: List<KanjiCard>.from(_queue),
      seenIds: Set<String>.from(_seenIds),
      againIds: Set<String>.from(_againIds),
      droppedIds: Set<String>.from(_droppedIds),
      relearningProtectedIds: Set<String>.from(_relearningProtected),
      againBudgets: Map<String, Duration>.from(_againBudgets),
      againSpent: Map<String, Duration>.from(_againSpent),
      followUpAt: Map<String, int>.from(_followUpAt),
      shown: _shown,
      lastNewAt: _lastNewAt,
      passedCount: _passedCount,
      trimsMade: _trimsMade,
      additionsMade: _additionsMade,
    );
  }

  /// Puts a previous [checkpoint] back. Later queue edits are discarded.
  void restore(ReviewSessionCheckpoint checkpoint) {
    _pool
      ..clear()
      ..addAll(checkpoint.pool);
    _queue
      ..clear()
      ..addAll(checkpoint.queue);
    _seenIds
      ..clear()
      ..addAll(checkpoint.seenIds);
    _againIds
      ..clear()
      ..addAll(checkpoint.againIds);
    _droppedIds
      ..clear()
      ..addAll(checkpoint.droppedIds);
    _relearningProtected
      ..clear()
      ..addAll(checkpoint.relearningProtectedIds);
    _againBudgets
      ..clear()
      ..addAll(checkpoint.againBudgets);
    _againSpent
      ..clear()
      ..addAll(checkpoint.againSpent);
    _followUpAt
      ..clear()
      ..addAll(checkpoint.followUpAt);
    _shown = checkpoint.shown;
    _lastNewAt = checkpoint.lastNewAt;
    _passedCount = checkpoint.passedCount;
    _trimsMade = checkpoint.trimsMade;
    _additionsMade = checkpoint.additionsMade;
  }

  SessionSummary toSummary({
    required DateTime now,
    DateTime? nextReviewAt,
    Duration? duration,
  }) {
    return SessionSummary(
      duration: duration ?? elapsedAt(now),
      reviewedCount: reviewedCount,
      successfulCount: successfulCount < 0 ? 0 : successfulCount,
      againCount: againCount,
      nextReviewAt: nextReviewAt,
    );
  }
}

/// In-memory copy of a [ReviewSession], used to undo one answer.
class ReviewSessionCheckpoint {
  const ReviewSessionCheckpoint({
    required this.pool,
    required this.queue,
    required this.seenIds,
    required this.againIds,
    required this.droppedIds,
    required this.relearningProtectedIds,
    required this.againBudgets,
    required this.againSpent,
    required this.followUpAt,
    required this.shown,
    required this.lastNewAt,
    required this.passedCount,
    required this.trimsMade,
    required this.additionsMade,
  });

  final List<KanjiCard> pool;
  final List<KanjiCard> queue;
  final Set<String> seenIds;
  final Set<String> againIds;
  final Set<String> droppedIds;
  final Set<String> relearningProtectedIds;
  final Map<String, Duration> againBudgets;
  final Map<String, Duration> againSpent;
  final Map<String, int> followUpAt;
  final int shown;
  final int lastNewAt;
  final int passedCount;
  final int trimsMade;
  final int additionsMade;
}
