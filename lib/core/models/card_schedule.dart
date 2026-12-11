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
    this.stability,
    this.difficulty,
    this.learningStep,
    this.relearning = false,
    this.lapses = 0,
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

  /// Scheduled gap between the last answer and [dueAt].
  final Duration interval;

  /// Legacy ease factor. Kept so older saves round-trip and to seed FSRS
  /// difficulty for them. FSRS uses [difficulty] and no longer changes it.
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

  /// FSRS stability in days: how long until recall drops to 90%.
  ///
  /// Null on cards saved before FSRS and on cards not yet answered. Those are
  /// seeded from [interval] and [ease] when FSRS first reads them, so older
  /// progress keeps its due date and is never reset to new.
  final double? stability;

  /// FSRS difficulty, 1 (easy) to 10 (hard). Null until FSRS writes it.
  final double? difficulty;

  /// FSRS learning or relearning step. Null in review, and on learning
  /// cards that entered learning without the Learn flow (placement, import).
  final int? learningStep;

  /// In learning because a review card was missed (FSRS relearning).
  final bool relearning;

  /// Times a review card was missed and sent to relearning.
  ///
  /// Counted from the FSRS switch on; older saves start at zero.
  final int lapses;

  bool get isRelearning => state == CardLearningState.learning && relearning;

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

  /// In a protected early stage that the time budget never pushes out.
  ///
  /// Covers the FSRS learning and relearning steps: a kanji introduced
  /// through Learn, its same-sitting retrieval and next-day follow-up, and a
  /// missed review card working back through the same two steps. Once FSRS
  /// graduates the card to review it competes on priority like any other.
  ///
  /// Placement guesses and imported learning cards are not protected until
  /// the learner answers them here. Saves from before FSRS are read by their
  /// old signs: a sub-day learning interval, or [isYoungLearnFollowUp].
  bool get isLearningProtected {
    if (isTricky) return false;
    if (state == CardLearningState.learning) {
      if (learningStep != null) return true;
      if (imported) return false;
      return interval < const Duration(days: 1);
    }
    return isYoungLearnFollowUp;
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
    double? stability,
    double? difficulty,
    int? learningStep,
    bool clearLearningStep = false,
    bool? relearning,
    int? lapses,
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
      stability: stability ?? this.stability,
      difficulty: difficulty ?? this.difficulty,
      learningStep: clearLearningStep
          ? null
          : (learningStep ?? this.learningStep),
      relearning: relearning ?? this.relearning,
      lapses: lapses ?? this.lapses,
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
      stability: stability,
      difficulty: difficulty,
      learningStep: learningStep,
      relearning: relearning,
      lapses: lapses,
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
      if (stability != null) 'stability': stability,
      if (difficulty != null) 'difficulty': difficulty,
      if (learningStep != null) 'learningStep': learningStep,
      if (relearning) 'relearning': true,
      if (lapses != 0) 'lapses': lapses,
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
        stability: _positiveDouble(json['stability']),
        difficulty: _positiveDouble(json['difficulty']),
        learningStep: (json['learningStep'] as num?)?.toInt(),
        relearning: json['relearning'] as bool? ?? false,
        lapses: (json['lapses'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  /// A finite positive number, or null so FSRS reseeds a damaged value.
  static double? _positiveDouble(Object? raw) {
    if (raw is! num) return null;
    final value = raw.toDouble();
    if (!value.isFinite || value <= 0) return null;
    return value;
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
