import 'package:flutter/foundation.dart';

import '../../core/models/curriculum_mode.dart';
import '../../core/models/kanji_card.dart';
import '../../core/models/placement.dart';
import '../../services/analytics/analytics_service.dart';
import '../../services/analytics/onboarding_completion.dart';
import '../../services/placement_service.dart';
import '../../services/placement_test_engine.dart';

enum PlacementPhase { loading, selfAssessment, intro, asking, saving, results }

class PlacementController extends ChangeNotifier {
  PlacementController({
    required this.service,
    this.engine = const PlacementTestEngine.batched(),
    AnalyticsService? analytics,
    this.onNewLearner,
  }) : analytics = analytics ?? AnalyticsService();

  final PlacementService service;
  final PlacementTestEngine engine;
  final AnalyticsService analytics;

  /// Called instead of showing results when the learner said they are new.
  /// There is no estimate to show them. Null keeps the results screen.
  final VoidCallback? onNewLearner;
  bool _reportedStart = false;
  bool _reportedCompletion = false;

  PlacementPhase phase = PlacementPhase.loading;
  PlacementSummary? summary;

  List<KanjiCard> _pool = const [];
  List<KanjiCard> _catalog = const [];
  Set<String> _studied = const {};
  CurriculumMode _mode = CurriculumMode.defaultMode;
  List<PlacementAnswer> _answers = const [];
  PlacementRun? _run;

  List<PlacementAnswer>? _pendingSave;
  bool _saving = false;

  KanjiCard? get question => _run?.currentQuestion;

  /// Every kanji on the current screen. One for the single-kanji test.
  List<KanjiCard> get screen => _run?.currentScreen ?? const [];

  /// 1-based number of the screen on display.
  int get screenNumber => (_run?.screensAnswered ?? 0) + 1;

  int get answeredCount => _answers.length;

  /// Approximate length of the test, for the progress indicator.
  int get estimatedTotal => _run?.estimatedTotal ?? 0;

  double get progress {
    final total = estimatedTotal;
    if (total <= 0) return 0;
    return ((screenNumber - 1) / total).clamp(0.0, 1.0);
  }

  /// True when a previous run was interrupted and can be picked up.
  bool get isResuming => answeredCount > 0;

  Future<void> load() async {
    phase = PlacementPhase.loading;
    notifyListeners();

    PlacementSelfAssessment? assessment;
    try {
      _catalog = await service.catalog();
      _pool = await service.candidates();
      _studied = await service.studiedIds();
      _mode = await service.curriculumMode();
      final saved = await service.progress();
      _answers = saved.answers;
      assessment = saved.selfAssessment;
    } catch (_) {
      _catalog = const [];
      _pool = const [];
      _studied = const {};
      _mode = CurriculumMode.defaultMode;
      _answers = const [];
      assessment = null;
    }

    // Nothing left to ask: finish straight away, without the self-assessment.
    final probe = engine.replay(
      _pool,
      const [],
      corpus: _catalog,
      studied: _studied,
      mode: _mode,
    );
    if (probe.isFinished) {
      _run = probe;
      await _finish();
      return;
    }

    if (assessment == null) {
      phase = PlacementPhase.selfAssessment;
      notifyListeners();
      return;
    }
    if (assessment == PlacementSelfAssessment.newUser) {
      await _finishFromStart();
      return;
    }
    await _openRun(assessment);
  }

  /// Records the starting guess. [PlacementSelfAssessment.newUser] skips the
  /// kanji questions and leaves every card new.
  Future<void> choose(PlacementSelfAssessment assessment) async {
    if (phase != PlacementPhase.selfAssessment) return;
    // The results of a retake from Settings are not onboarding.
    if (onNewLearner != null) {
      analytics.onboardingLevelSelected(
        level: OnboardingCompletion.levelName(assessment),
      );
    }
    try {
      await service.saveSelfAssessment(assessment);
    } catch (_) {
      // The guess can still shape this sitting if saving the preference fails.
    }
    if (assessment == PlacementSelfAssessment.newUser) {
      await _finishFromStart();
      return;
    }
    await _openRun(assessment);
  }

  Future<void> _openRun(PlacementSelfAssessment assessment) async {
    final seed = _pool.isEmpty ? engine.selectionSeed : await _selectionSeed();
    _run = engine
        .withSeed(seed)
        .replay(
          _pool,
          _answers,
          corpus: _catalog,
          selfAssessment: assessment,
          studied: _studied,
          mode: _mode,
        );

    if (_run!.isFinished) {
      await _finish();
      return;
    }

    phase = PlacementPhase.intro;
    notifyListeners();
  }

  /// A new learner starts at the beginning. No kanji is marked known.
  Future<void> _finishFromStart() async {
    phase = PlacementPhase.saving;
    notifyListeners();
    try {
      summary = await service.complete(
        const PlacementOutcome(knownCardIds: [], answeredCount: 0),
      );
    } catch (_) {
      summary = const PlacementSummary(
        knownCount: 0,
        headline: 'Your starting point is ready.',
      );
    }
    if (onNewLearner case final done?) {
      // Stays on the saving spinner for the frame before the next step.
      done();
      return;
    }
    phase = PlacementPhase.results;
    notifyListeners();
  }

  void start() {
    if (phase != PlacementPhase.intro) return;
    if (!_reportedStart && _answers.isEmpty) {
      _reportedStart = true;
      analytics.placementTestStarted();
    }
    phase = PlacementPhase.asking;
    notifyListeners();
  }

  /// Answers a whole screen at once: [knownIds] are the kanji the learner
  /// tapped; everything else on the screen is "not yet".
  Future<void> answerScreen(Set<String> knownIds) async {
    final run = _run;
    final cards = run?.currentScreen ?? const <KanjiCard>[];
    if (phase != PlacementPhase.asking || run == null || cards.isEmpty) return;

    final answers = [
      for (final card in cards)
        PlacementAnswer(cardId: card.id, known: knownIds.contains(card.id)),
    ];
    _answers = [..._answers, ...answers];
    for (final answer in answers) {
      run.record(answer);
    }

    final finished = run.isFinished;
    if (finished) phase = PlacementPhase.saving;
    notifyListeners();

    await _persistAnswers();
    if (finished) await _finish();
  }

  Future<void> answer({required bool known}) async {
    final run = _run;
    final card = run?.currentQuestion;
    if (phase != PlacementPhase.asking || run == null || card == null) return;

    _answers = [..._answers, PlacementAnswer(cardId: card.id, known: known)];
    run.record(PlacementAnswer(cardId: card.id, known: known));

    // The next kanji goes up before anything is written to disk; a calibration
    // tap should never wait on storage.
    final finished = run.isFinished;
    if (finished) phase = PlacementPhase.saving;
    notifyListeners();

    await _persistAnswers();
    if (finished) await _finish();
  }

  Future<void> _finish() async {
    final run = _run;
    phase = PlacementPhase.saving;
    notifyListeners();

    try {
      summary = await service.complete(
        run?.outcome() ?? PlacementOutcome.empty,
      );
    } catch (_) {
      summary = const PlacementSummary(
        knownCount: 0,
        headline: 'Your starting point is ready.',
      );
    }
    phase = PlacementPhase.results;
    _reportCompletion(run?.outcome());
    notifyListeners();
  }

  void _reportCompletion(PlacementOutcome? outcome) {
    if (_reportedCompletion || outcome == null) return;
    if (outcome.answeredCount <= 0) return;
    _reportedCompletion = true;
    final level = outcome.estimatedDifficulty.round();
    analytics.placementTestCompleted(
      questionsAnswered: outcome.answeredCount,
      estimatedLevel: level > 0 ? level : null,
    );
  }

  Future<int> _selectionSeed() async {
    try {
      return await service.ensureSelectionSeed();
    } catch (_) {
      return engine.selectionSeed == 0 ? 1 : engine.selectionSeed;
    }
  }

  /// Serialises writes so two quick taps cannot persist out of order.
  Future<void> _persistAnswers() async {
    _pendingSave = _answers;
    if (_saving) return;
    _saving = true;
    try {
      while (_pendingSave != null) {
        final snapshot = _pendingSave!;
        _pendingSave = null;
        await service.saveAnswers(snapshot);
      }
    } catch (_) {
      // An unsaved answer only costs the user that question on a resume.
    } finally {
      _saving = false;
    }
  }
}
