enum CardLearningState { newCard, learning, review }

/// Persistent SRS state for one card. Independent of content source.
class CardSchedule {
  const CardSchedule({
    required this.cardId,
    required this.state,
    required this.reviewCount,
    required this.correctCount,
    required this.incorrectCount,
    required this.dueAt,
    required this.interval,
    required this.ease,
    this.lastReviewedAt,
    this.consecutiveGoodCount = 0,
    this.introducedAsKnown = false,
  });

  factory CardSchedule.fresh(String cardId, DateTime now) {
    return CardSchedule(
      cardId: cardId,
      state: CardLearningState.newCard,
      reviewCount: 0,
      correctCount: 0,
      incorrectCount: 0,
      dueAt: now,
      interval: Duration.zero,
      ease: 2.5,
    );
  }

  final String cardId;
  final CardLearningState state;
  final int reviewCount;
  final int correctCount;
  final int incorrectCount;
  final DateTime dueAt;
  final Duration interval;
  final double ease;
  final DateTime? lastReviewedAt;
  final int consecutiveGoodCount;

  /// Entered review through Mark as Known or the placement test.
  ///
  /// Stays set after the first ratings so the known-kanji difficulty baseline
  /// can include the card. Again / Good do not read it.
  final bool introducedAsKnown;

  bool isDueAt(DateTime now) => !dueAt.isAfter(now);

  /// Marked known by hand or the placement test, and not yet rated.
  ///
  /// Mark as Known is the only way a card enters review with a zero count.
  /// The first Again, Hard, or Good stores a review and this stays false
  /// afterward. Opening a review does not change it.
  bool get awaitsFirstKnownReview {
    return state == CardLearningState.review &&
        reviewCount == 0 &&
        lastReviewedAt == null;
  }

  /// Learned through the app and not yet reviewed twice.
  ///
  /// The same-day retrieval is the first review. The next sitting must still
  /// show the card even when older reviews score higher. After the second
  /// review it competes on priority like any other card. Mark as Known and
  /// placement cards are excluded.
  bool get isYoungLearnFollowUp {
    if (introducedAsKnown) return false;
    if (state == CardLearningState.newCard) return false;
    if (reviewCount >= 2) return false;
    if (lastReviewedAt != null) return true;
    return state == CardLearningState.learning &&
        interval < const Duration(days: 1);
  }

  CardSchedule copyWith({
    CardLearningState? state,
    int? reviewCount,
    int? correctCount,
    int? incorrectCount,
    DateTime? dueAt,
    Duration? interval,
    double? ease,
    DateTime? lastReviewedAt,
    int? consecutiveGoodCount,
    bool? introducedAsKnown,
  }) {
    return CardSchedule(
      cardId: cardId,
      state: state ?? this.state,
      reviewCount: reviewCount ?? this.reviewCount,
      correctCount: correctCount ?? this.correctCount,
      incorrectCount: incorrectCount ?? this.incorrectCount,
      dueAt: dueAt ?? this.dueAt,
      interval: interval ?? this.interval,
      ease: ease ?? this.ease,
      lastReviewedAt: lastReviewedAt ?? this.lastReviewedAt,
      consecutiveGoodCount: consecutiveGoodCount ?? this.consecutiveGoodCount,
      introducedAsKnown: introducedAsKnown ?? this.introducedAsKnown,
    );
  }

  /// Same SRS state under a different id. Used when a catalog renumbering
  /// moves a character from one id to another.
  CardSchedule withCardId(String cardId) {
    if (cardId == this.cardId) return this;
    return CardSchedule(
      cardId: cardId,
      state: state,
      reviewCount: reviewCount,
      correctCount: correctCount,
      incorrectCount: incorrectCount,
      dueAt: dueAt,
      interval: interval,
      ease: ease,
      lastReviewedAt: lastReviewedAt,
      consecutiveGoodCount: consecutiveGoodCount,
      introducedAsKnown: introducedAsKnown,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'cardId': cardId,
      'state': state.name,
      'reviewCount': reviewCount,
      'correctCount': correctCount,
      'incorrectCount': incorrectCount,
      'dueAt': dueAt.toIso8601String(),
      'intervalSeconds': interval.inSeconds,
      'ease': ease,
      'lastReviewedAt': lastReviewedAt?.toIso8601String(),
      'consecutiveGoodCount': consecutiveGoodCount,
      'introducedAsKnown': introducedAsKnown,
    };
  }

  static CardSchedule? fromJson(Map<String, dynamic> json) {
    try {
      final cardId = json['cardId'] as String?;
      if (cardId == null || cardId.isEmpty) return null;
      return CardSchedule(
        cardId: cardId,
        state: _stateFromName(json['state'] as String?),
        reviewCount: (json['reviewCount'] as num?)?.toInt() ?? 0,
        correctCount: (json['correctCount'] as num?)?.toInt() ?? 0,
        incorrectCount: (json['incorrectCount'] as num?)?.toInt() ?? 0,
        dueAt: DateTime.parse(json['dueAt'] as String),
        interval: Duration(
          seconds: (json['intervalSeconds'] as num?)?.toInt() ?? 0,
        ),
        ease: (json['ease'] as num?)?.toDouble() ?? 2.5,
        lastReviewedAt: json['lastReviewedAt'] == null
            ? null
            : DateTime.parse(json['lastReviewedAt'] as String),
        consecutiveGoodCount:
            (json['consecutiveGoodCount'] as num?)?.toInt() ?? 0,
        introducedAsKnown: json['introducedAsKnown'] as bool? ?? false,
      );
    } catch (_) {
      return null;
    }
  }

  static CardLearningState _stateFromName(String? name) {
    return switch (name) {
      'learning' => CardLearningState.learning,
      'review' => CardLearningState.review,
      _ => CardLearningState.newCard,
    };
  }
}
