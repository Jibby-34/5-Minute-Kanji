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
    this.trickyAtStudyDay,
    this.returningFromTricky = false,
    this.imported = false,
    this.importUpdatedAt,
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

  /// Study-day index when this card was pulled from reviews for being missed
  /// too often. Null when the card is in the normal queue.
  final int? trickyAtStudyDay;

  /// True after a rest, until Learn introduces the card again as new.
  final bool returningFromTricky;

  /// Progress was brought in from another study app.
  ///
  /// The normal scheduler still updates the card afterward. The flag only
  /// keeps the free-trial count from treating the import as a new lesson,
  /// and lets a later import tell a guess from progress it already wrote.
  final bool imported;

  /// When the imported source last recorded this card, if the export said.
  ///
  /// Compared with a repeat import so an older file cannot rewind a newer
  /// one. Null when the export had no such timestamp. Not a review time.
  final DateTime? importUpdatedAt;

  bool get isTricky => trickyAtStudyDay != null;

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
    if (isTricky) return false;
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
    int? trickyAtStudyDay,
    bool clearTricky = false,
    bool? returningFromTricky,
    bool? imported,
    DateTime? importUpdatedAt,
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
      trickyAtStudyDay: clearTricky
          ? null
          : (trickyAtStudyDay ?? this.trickyAtStudyDay),
      returningFromTricky: returningFromTricky ?? this.returningFromTricky,
      imported: imported ?? this.imported,
      importUpdatedAt: importUpdatedAt ?? this.importUpdatedAt,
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
      trickyAtStudyDay: trickyAtStudyDay,
      returningFromTricky: returningFromTricky,
      imported: imported,
      importUpdatedAt: importUpdatedAt,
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
      'trickyAtStudyDay': trickyAtStudyDay,
      'returningFromTricky': returningFromTricky,
      'imported': imported,
      if (importUpdatedAt != null)
        'importUpdatedAt': importUpdatedAt!.toIso8601String(),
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
        trickyAtStudyDay: (json['trickyAtStudyDay'] as num?)?.toInt(),
        returningFromTricky: json['returningFromTricky'] as bool? ?? false,
        imported: json['imported'] as bool? ?? false,
        importUpdatedAt: _optionalDate(json['importUpdatedAt']),
      );
    } catch (_) {
      return null;
    }
  }

  static DateTime? _optionalDate(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  static CardLearningState _stateFromName(String? name) {
    return switch (name) {
      'learning' => CardLearningState.learning,
      'review' => CardLearningState.review,
      _ => CardLearningState.newCard,
    };
  }
}
