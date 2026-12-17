import 'dart:developer' as developer;

import '../core/models/curriculum_mode.dart';
import '../core/models/kanji_card.dart';
import '../core/models/placement.dart';
import 'placement_model.dart';

/// One answered placement question, kept for debug inspection.
class PlacementStep {
  const PlacementStep({
    required this.cardId,
    required this.difficulty,
    required this.correct,
    required this.mean,
    required this.standardDeviation,
  });

  final String cardId;
  final int difficulty;
  final bool correct;
  final double mean;
  final double standardDeviation;
}

/// Placement test over kanji the app does not already know.
///
/// Answers are noisy evidence about a position on the Learning Path,
/// scaled from 1 (first to study) to 100 (last).
/// The test keeps a probability distribution over that position and asks,
/// each time, the kanji whose answer is expected to shrink that distribution
/// the most. It stops once the estimate is tight, and never after more than
/// [questionCap] kanji. No single answer is treated as a hard cutoff.
/// A self-assessment, when one was chosen, is only a soft prior: it decides
/// where the first questions land, and answers can move the estimate, and
/// the questions, anywhere on the path.
/// A run is a pure function of the pool, the selection seed, the
/// self-assessment, and the answers so far, so a test interrupted by the
/// app closing is replayed.
class PlacementTestEngine {
  const PlacementTestEngine({
    this.maxQuestions = placementMaxQuestions,
    this.selectionSeed = 1,
    this.batchSize = 1,
    this.minQuestions = placementMinQuestions,
  });

  /// Several kanji per screen; the learner taps the ones they can write.
  ///
  /// Each screen is one "question" for [maxQuestions] and [minQuestions].
  const PlacementTestEngine.batched({
    this.selectionSeed = 1,
    this.batchSize = placementBatchSize,
    this.maxQuestions = placementBatchScreens,
    this.minQuestions = placementBatchScreens,
  });

  /// Hard ceiling for one test, in screens. [maxQuestions] cannot raise it.
  static const int questionCap = placementMaxQuestions;

  /// Most screens in one test.
  final int maxQuestions;

  /// Fewest screens before the test may stop on a tight estimate.
  final int minQuestions;

  /// Kanji shown together on one screen.
  final int batchSize;

  /// Mixes which kanji is chosen at a target position. The same seed and
  /// answers always reproduce the same question.
  final int selectionSeed;

  /// Same settings, different [selectionSeed].
  PlacementTestEngine withSeed(int seed) => PlacementTestEngine(
    maxQuestions: maxQuestions,
    selectionSeed: seed,
    batchSize: batchSize,
    minQuestions: minQuestions,
  );

  /// [batchSize] kept to at least one.
  int get screenSize => batchSize < 1 ? 1 : batchSize;

  /// [maxQuestions] clamped to [questionCap].
  int get questionLimit {
    final requested = maxQuestions < 1 ? 1 : maxQuestions;
    return requested < questionCap ? requested : questionCap;
  }

  /// Most kanji answered in one test.
  int get answerLimit => questionLimit * screenSize;

  /// The denominator behind the `1 / ~20` progress hint, in screens. A
  /// ceiling, not a prediction: finishing early reads as a bonus, finishing
  /// late would not.
  int estimatedQuestionCount(int poolSize) {
    if (poolSize <= 0) return 0;
    final screens = (poolSize + screenSize - 1) ~/ screenSize;
    return questionLimit < screens ? questionLimit : screens;
  }

  /// Rebuilds a run by feeding [answers] back through the same question
  /// stream that produced them.
  ///
  /// [corpus] is the full catalog used to turn a difficulty estimate into a
  /// place in the real list. It defaults to [pool].
  ///
  /// [studied] are the kanji the learner already has in their reviews. They
  /// lead the Learning Path and the learner is placed no earlier than the
  /// last of them: a learner who has studied 200 kanji in the app is past
  /// those 200, whatever the test then asks. [mode] is the learner's
  /// curriculum order, so the path ahead is the one the app will teach.
  PlacementRun replay(
    List<KanjiCard> pool,
    Iterable<PlacementAnswer> answers, {
    List<KanjiCard>? corpus,
    PlacementSelfAssessment? selfAssessment,
    Set<String> studied = const {},
    CurriculumMode mode = CurriculumMode.recommended,
  }) {
    final run = PlacementRun._(
      this,
      pool,
      PlacementCorpus(corpus ?? pool, studied: studied, mode: mode),
      selfAssessment,
      studied,
    );
    for (final answer in answers) {
      run.record(answer);
    }
    return run;
  }
}

/// One in-progress or finished placement test.
class PlacementRun {
  PlacementRun._(
    this._engine,
    List<KanjiCard> pool,
    this._corpus,
    PlacementSelfAssessment? selfAssessment,
    Set<String> studied,
  ) {
    for (final card in pool) {
      if (studied.contains(card.id)) continue;
      _byId[card.id] = card;
      if (_corpus.positions.containsKey(card.id)) {
        _eligible.add(card);
      }
    }
    _eligible.sort((a, b) {
      final byPosition = _position(a).compareTo(_position(b));
      if (byPosition != 0) return byPosition;
      return a.id.compareTo(b.id);
    });
    _applyAssessment(selfAssessment);
  }

  int _position(KanjiCard card) {
    return _corpus.positions[card.id] ?? placementMaxDifficulty;
  }

  final PlacementTestEngine _engine;
  final PlacementCorpus _corpus;
  final Map<String, KanjiCard> _byId = {};
  final List<KanjiCard> _eligible = [];
  final Map<String, bool> _responses = {};
  late final PlacementPosterior _posterior;
  final List<PlacementStep> _steps = [];

  int? _hardestAsked;
  int? _easiestAsked;

  /// The screen on display: chosen once, from the answers before it, and
  /// kept until every kanji on it is answered. Null when none is chosen yet.
  List<KanjiCard>? _screen;
  final Set<String> _screenPending = {};
  bool _screenChosen = false;
  int _screensAnswered = 0;

  int get answeredCount => _responses.length;

  int get questionsAsked => _steps.length;

  /// Screens fully answered. Equal to [answeredCount] for one kanji a screen.
  int get screensAnswered => _screensAnswered;

  /// Estimated length of the whole test in screens, for the progress
  /// indicator.
  int get estimatedTotal => _engine.estimatedQuestionCount(_eligible.length);

  bool get isFinished => currentScreen.isEmpty;

  /// The kanji on the current screen that still need an answer, in path
  /// order. Empty when the test is over.
  List<KanjiCard> get currentScreen {
    if (!_screenChosen) {
      _screen = _selectScreen();
      _screenPending
        ..clear()
        ..addAll(_screen!.map((card) => card.id));
      _screenChosen = true;
    }
    return [
      for (final card in _screen!)
        if (_screenPending.contains(card.id)) card,
    ];
  }

  double get estimatedDifficulty => _posterior.mean;

  double get standardDeviation => _posterior.standardDeviation;

  PlacementCredibleInterval get credibleInterval => _posterior.credibleInterval;

  List<PlacementStep> get steps => List.unmodifiable(_steps);

  /// P(the learner knows a kanji of [difficulty]), over the whole posterior.
  double knowledgeProbability(int difficulty) =>
      _posterior.probabilityFor(difficulty);

  /// The kanji to put on screen, or null when the test is over.
  /// The first kanji of [currentScreen].
  KanjiCard? get currentQuestion {
    final screen = currentScreen;
    return screen.isEmpty ? null : screen.first;
  }

  /// Applies one answer. Answers for kanji outside the pool are ignored so a
  /// replay survives a pool that has changed since the test began.
  ///
  /// A screen's answers are recorded one at a time, and the next screen is
  /// chosen only once all of them are in.
  void record(PlacementAnswer answer) {
    final card = _byId[answer.cardId];
    if (card == null || _responses.containsKey(answer.cardId)) return;
    if (answeredCount >= _engine.answerLimit) return;
    // Fix the screen from the answers before this one, so a replay sees
    // the same screen the learner did.
    currentScreen;
    _responses[answer.cardId] = answer.known;
    if (_screenPending.remove(answer.cardId) && _screenPending.isEmpty) {
      _screensAnswered++;
      _screenChosen = false;
    }
    final position = _position(card);
    if (placementDifficultyIsValid(position)) {
      _posterior.observe(difficulty: position, correct: answer.known);
      if (_hardestAsked == null || position > _hardestAsked!) {
        _hardestAsked = position;
      }
      if (_easiestAsked == null || position < _easiestAsked!) {
        _easiestAsked = position;
      }
    }
    final step = PlacementStep(
      cardId: card.id,
      difficulty: position,
      correct: answer.known,
      mean: estimatedDifficulty,
      standardDeviation: standardDeviation,
    );
    _steps.add(step);
    assert(() {
      developer.log(
        'asked=${step.cardId} difficulty=${step.difficulty} '
        'correct=${step.correct} mean=${step.mean.toStringAsFixed(1)} '
        'sd=${step.standardDeviation.toStringAsFixed(1)} n=$answeredCount',
        name: 'placement',
      );
      return true;
    }());
  }

  /// Whether the test is over. Only meaningful between screens.
  bool shouldStop() {
    if (_eligible.isEmpty) return true;
    if (_screensDone >= _engine.questionLimit) return true;
    if (answeredCount >= _engine.answerLimit) return true;
    if (_unasked.isEmpty) return true;
    if (_screensDone < _minimumScreens) return false;
    if (standardDeviation > placementEarlyStopDeviation) return false;
    // All hits or all misses have not found the edge yet.
    return _levelBracketed;
  }

  /// Screens behind us. A replayed answer that was not on a chosen screen
  /// still counts toward the length, at [PlacementTestEngine.screenSize]
  /// answers a screen.
  int get _screensDone {
    final byAnswers = answeredCount ~/ _engine.screenSize;
    return _screensAnswered > byAnswers ? _screensAnswered : byAnswers;
  }

  /// How many screens are required before an early stop is even considered.
  int get _minimumScreens {
    final cap = _engine.questionLimit;
    final requested = _engine.minQuestions;
    final floor = requested < cap ? requested : cap;
    final pool = _engine.estimatedQuestionCount(_eligible.length);
    return floor < pool ? floor : pool;
  }

  /// The easiest place the learner could be: the start of the path, or the
  /// last kanji they already study.
  int get _lowestPosition => _corpus.studiedFloor ?? placementMinDifficulty;

  bool get _hasHit => _steps.any((step) => step.correct);

  bool get _hasMiss => _steps.any((step) => !step.correct);

  /// True once a hit and a miss bracket the level, or the questions have
  /// walked into the easiest or hardest kanji without finding the other side.
  bool get _levelBracketed {
    if (_hasHit && _hasMiss) return true;
    final easiest = _easiestAsked;
    if (!_hasHit &&
        easiest != null &&
        easiest <= _lowestPosition + placementEdgeMargin) {
      return true;
    }
    final hardest = _hardestAsked;
    if (!_hasMiss &&
        hardest != null &&
        hardest >= placementMaxDifficulty - placementEdgeMargin) {
      return true;
    }
    return false;
  }

  /// Learning-path position below which an untested kanji is treated as known.
  ///
  /// Uses the median of the estimate, and never passes a kanji the
  /// learner said they can't write, unless that miss is outvoted by kanji
  /// later on the path that they could write: one slip on an easy kanji should
  /// not erase hundreds of kanji the rest of the test showed they know.
  double get _knownCutoff {
    var cutoff = _posterior.quantile(placementKnownQuantile).toDouble();
    final miss = _lowestTrustedMiss;
    if (miss == null) return cutoff;
    // Between the last kanji they could write and the first they couldn't,
    // nothing was shown, so nothing there is granted.
    var cap = miss - 1;
    var highestHitBelow = -1;
    for (final step in _steps) {
      if (step.correct &&
          step.difficulty < miss &&
          step.difficulty > highestHitBelow) {
        highestHitBelow = step.difficulty;
      }
    }
    if (highestHitBelow >= placementMinDifficulty) cap = highestHitBelow;
    if (cap < cutoff) cutoff = cap.toDouble();
    return cutoff;
  }

  /// The easiest missed position that fewer than
  /// [placementSlipOutvoteCount] later hits contradict, or null.
  int? get _lowestTrustedMiss {
    int? lowest;
    for (final step in _steps) {
      if (step.correct) continue;
      final laterHits = _steps
          .where((other) => other.correct && other.difficulty > step.difficulty)
          .length;
      if (laterHits >= placementSlipOutvoteCount) continue;
      if (lowest == null || step.difficulty < lowest) lowest = step.difficulty;
    }
    return lowest;
  }

  /// What the test concluded.
  ///
  /// A tested kanji keeps the answer the learner gave. An untested kanji is
  /// marked known only when it sits clearly earlier on the Learning Path.
  /// Raw difficulty and JLPT level are not granted in bulk.
  PlacementOutcome outcome() {
    if (_eligible.isEmpty && _responses.isEmpty) {
      return PlacementOutcome(
        knownCardIds: const [],
        answeredCount: answeredCount,
        nothingToPlace: true,
      );
    }

    final cutoff = _knownCutoff;
    // Nothing past the studied kanji is granted unless the test itself showed
    // the learner beyond them. The kanji sharing that last studied position
    // were never shown.
    final floor = _corpus.studiedFloor;
    final grantUpTo = floor != null && cutoff <= floor ? floor - 1.0 : cutoff;
    final known = <String>[];
    for (final card in _byId.values) {
      final answered = _responses[card.id];
      if (answered == false) continue;
      if (answered == true || _position(card) <= grantUpTo) {
        known.add(card.id);
      }
    }

    final interval = credibleInterval;
    final describedAt = floor != null && cutoff < floor
        ? floor.toDouble()
        : cutoff < placementMinDifficulty
        ? estimatedDifficulty
        : cutoff;
    final description = _corpus.describe(
      estimatedDifficulty: describedAt,
      intervalHigh: interval.high,
    );
    final result = PlacementOutcome(
      knownCardIds: known,
      confirmCardIds: const [],
      answeredCount: answeredCount,
      estimatedDifficulty: estimatedDifficulty,
      intervalLow: interval.low,
      intervalHigh: interval.high,
      corpusPosition: _corpus.positionFor(describedAt),
      headline: description.headline,
      detail: description.detail,
      nothingToPlace: description.nothingToPlace,
    );
    assert(() {
      developer.log(
        'final mean=${result.estimatedDifficulty.toStringAsFixed(1)} '
        'interval=${result.intervalLow}–${result.intervalHigh} '
        'position=${result.corpusPosition} '
        'questions=${result.answeredCount} '
        'headline=${result.headline}',
        name: 'placement',
      );
      return true;
    }());
    return result;
  }

  void _applyAssessment(PlacementSelfAssessment? assessment) {
    final band = placementBandForRanked(_corpus.ranked, assessment);
    if (band == null) {
      _posterior = PlacementPosterior();
    } else {
      final spread = placementSelfAssessmentSpreadFor(band);
      _posterior = PlacementPosterior.centered(
        placementPriorMode(targetMean: band.center, spread: spread),
        spread: spread,
      );
    }
    final floor = _corpus.studiedFloor;
    if (floor != null) _posterior.floorAt(floor);
  }

  /// The unasked kanji at the path position whose answer is expected to
  /// leave the estimate tightest.
  ///
  /// This is a noisy binary search: early questions split the remaining
  /// probability in half, later ones sit on the learner's boundary, and an
  /// answer that contradicts the estimate pulls the next question toward it.
  List<KanjiCard> _selectScreen() {
    if (shouldStop()) return const [];
    final size = _engine.screenSize;
    if (size == 1) {
      final single = _select();
      return single == null ? const [] : [single];
    }
    final room = _engine.answerLimit - answeredCount;
    final count = size < room ? size : room;
    final byPosition = <int, List<KanjiCard>>{};
    for (final card in _unasked) {
      (byPosition[_position(card)] ??= []).add(card);
    }
    final taken = <String>{};
    final screen = <KanjiCard>[];
    for (var slot = 0; slot < count; slot++) {
      // Spread the screen across the likely range: evenly spaced quantiles
      // of the estimate, pulled toward its middle by [placementBatchSpread].
      final fraction =
          0.5 + placementBatchSpread * ((slot + 0.5) / count - 0.5);
      final target = _posterior.quantile(fraction);
      final card = _nearestUnasked(byPosition, target, taken, slot);
      if (card == null) break;
      taken.add(card.id);
      screen.add(card);
    }
    // Shown in a mixed order, so the screen does not read as a ramp.
    screen.sort((a, b) => _mixKey(a.id).compareTo(_mixKey(b.id)));
    return screen;
  }

  /// An unasked kanji at [target], or the closest position that has one.
  KanjiCard? _nearestUnasked(
    Map<int, List<KanjiCard>> byPosition,
    int target,
    Set<String> taken,
    int slot,
  ) {
    for (var gap = 0; gap <= placementMaxDifficulty; gap++) {
      for (final position
          in gap == 0 ? [target] : [target - gap, target + gap]) {
        final group = [
          for (final card in byPosition[position] ?? const <KanjiCard>[])
            if (!taken.contains(card.id)) card,
        ];
        if (group.isEmpty) continue;
        return group[_mixIndex(group.length, position + slot * 101.0)];
      }
    }
    return null;
  }

  int _mixKey(String id) {
    var hash = 2166136261 ^ (_engine.selectionSeed & 0x7fffffff);
    for (final unit in id.codeUnits) {
      hash ^= unit;
      hash = (hash * 16777619) & 0x7fffffff;
    }
    return hash;
  }

  KanjiCard? _select() {
    final byPosition = <int, List<KanjiCard>>{};
    for (final card in _unasked) {
      (byPosition[_position(card)] ??= []).add(card);
    }
    if (byPosition.isEmpty) return null;

    final scores = <int, double>{};
    var bestScore = double.infinity;
    for (final position in byPosition.keys) {
      if (!placementDifficultyIsValid(position)) continue;
      final score = _posterior.expectedVarianceAfter(position);
      scores[position] = score;
      if (score < bestScore) bestScore = score;
    }
    if (scores.isEmpty) {
      final waiting = _unasked;
      return waiting[_mixIndex(waiting.length, 0)];
    }
    // Positions that teach almost as much as the best are interchangeable.
    // Mixing among them keeps a retake from replaying the same path.
    final tolerance = bestScore * placementSelectionTolerance + 1e-9;
    final near = [
      for (final entry in scores.entries)
        if (entry.value <= bestScore + tolerance) entry.key,
    ]..sort();
    final position = near[_mixIndex(near.length, bestScore)];
    final group = byPosition[position]!;
    return group[_mixIndex(group.length, position.toDouble())];
  }

  List<KanjiCard> get _unasked => [
    for (final card in _eligible)
      if (!_responses.containsKey(card.id)) card,
  ];

  int _mixIndex(int length, double target) {
    var state = _engine.selectionSeed & 0x7fffffff;
    state = (state * 33 + target.round()) & 0x7fffffff;
    state = (state * 33 + answeredCount) & 0x7fffffff;
    state = (state * 1103515245 + 12345) & 0x7fffffff;
    if (length <= 1) return 0;
    return state % length;
  }
}
