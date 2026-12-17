import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:fiveminutekanji/core/models/kanji_card.dart';
import 'package:fiveminutekanji/core/models/placement.dart';
import 'package:fiveminutekanji/data/hardcoded_kanji_repository.dart';
import 'package:fiveminutekanji/services/placement_model.dart';
import 'package:fiveminutekanji/services/placement_test_engine.dart';

import 'support/fakes.dart';

void main() {
  List<KanjiCard> ladder() {
    return [
      for (var difficulty = 1; difficulty <= 100; difficulty++)
        testCard(
          'd-${difficulty.toString().padLeft(3, '0')}',
          difficulty: difficulty,
          jlptLevel: _levelFor(difficulty),
          character: '$difficulty',
        ),
    ];
  }

  PlacementRun answerAll(
    List<KanjiCard> cards,
    bool Function(KanjiCard card) knows, {
    int seed = 1,
    PlacementSelfAssessment? assessment,
  }) {
    final run = PlacementTestEngine(
      selectionSeed: seed,
    ).replay(cards, const [], selfAssessment: assessment);
    var guard = 0;
    while (run.currentQuestion != null) {
      final question = run.currentQuestion!;
      run.record(PlacementAnswer(cardId: question.id, known: knows(question)));
      guard++;
      expect(guard, lessThanOrEqualTo(placementMaxQuestions));
    }
    return run;
  }

  test('the prior is uniform and the curve is soft at the boundary', () {
    final posterior = PlacementPosterior();
    expect(posterior.mean, closeTo(50.5, 0.001));
    expect(posterior.credibleInterval.low, 10);
    expect(posterior.credibleInterval.high, 90);
    expect(placementProbabilityCorrect(50, 50), closeTo(0.5, 0.001));
  });

  test('one answer moves the estimate without pinning it', () {
    final cards = ladder();
    final hard = cards.firstWhere((card) => card.difficulty == 95);
    final easy = cards.firstWhere((card) => card.difficulty == 8);

    final raised = PlacementTestEngine().replay(cards, [
      PlacementAnswer(cardId: hard.id, known: true),
    ]);
    expect(raised.estimatedDifficulty, greaterThan(50.5));
    expect(raised.estimatedDifficulty, lessThan(80));

    final lowered = PlacementTestEngine().replay(cards, [
      PlacementAnswer(cardId: easy.id, known: false),
    ]);
    expect(lowered.estimatedDifficulty, lessThan(50.5));
    expect(lowered.estimatedDifficulty, greaterThan(25));
  });

  test('a beginner stays low and hard kanji are not marked known', () {
    final cards = ladder();
    final run = answerAll(cards, (card) => card.difficulty <= 25);
    final outcome = run.outcome();

    expect(run.answeredCount, inInclusiveRange(1, placementMaxQuestions));
    expect(outcome.estimatedDifficulty, lessThan(45));
    expect(outcome.estimatedDifficulty, greaterThan(8));
    expect(outcome.intervalLow, lessThanOrEqualTo(outcome.intervalHigh));
    expect(outcome.headline, anyOf(contains('N5'), contains('N4')));
    expect(outcome.headline, isNot(contains('N1')));

    final hardest = cards.last;
    expect(outcome.knownCardIds, isNot(contains(hardest.id)));
    expect(outcome.confirmCardIds, isEmpty);
    for (final id in outcome.knownCardIds) {
      final card = cards.firstWhere((card) => card.id == id);
      expect(card.difficulty, lessThanOrEqualTo(25));
    }
  });

  test('an intermediate estimate stays in the middle of the scale', () {
    final cards = ladder();
    final run = answerAll(cards, (card) {
      if (card.difficulty <= 35) return true;
      if (card.difficulty >= 65) return false;
      return card.difficulty.isEven;
    });
    final outcome = run.outcome();

    expect(outcome.estimatedDifficulty, inInclusiveRange(30, 70));
    expect(outcome.intervalHigh - outcome.intervalLow, greaterThan(5));
    expect(outcome.headline, isNot(contains('N1')));
    expect(outcome.headline, isNot(contains('N5')));
  });

  test('an advanced learner is not placed by a single hard success', () {
    final cards = ladder();
    final onlyHard = PlacementTestEngine().replay(cards, [
      PlacementAnswer(
        cardId: cards.firstWhere((card) => card.difficulty == 98).id,
        known: true,
      ),
    ]);
    expect(onlyHard.estimatedDifficulty, lessThan(80));

    final run = answerAll(cards, (card) => card.difficulty <= 80);
    expect(run.estimatedDifficulty, greaterThan(60));
    expect(run.estimatedDifficulty, lessThan(100));
    // On this ladder, difficulty 80 is the end of N2. The label follows
    // the kanji we are willing to skip, which stays inside that level.
    expect(run.outcome().headline, contains('N2'));
    for (final card in cards.where((card) => card.jlptLevel == JlptLevel.n1)) {
      expect(run.outcome().knownCardIds, isNot(contains(card.id)));
    }
  });

  test('mixed answers move the estimate without erasing tested kanji', () {
    final cards = ladder();
    final missed = cards.firstWhere((card) => card.difficulty == 6);
    final claimed = cards.firstWhere((card) => card.difficulty == 92);
    final run = PlacementTestEngine().replay(cards, [
      for (final difficulty in [5, 12, 18, 40, 55])
        PlacementAnswer(
          cardId: cards.firstWhere((card) => card.difficulty == difficulty).id,
          known: true,
        ),
      PlacementAnswer(cardId: missed.id, known: false),
      for (final difficulty in [45, 70, 88])
        PlacementAnswer(
          cardId: cards.firstWhere((card) => card.difficulty == difficulty).id,
          known: false,
        ),
      PlacementAnswer(cardId: claimed.id, known: true),
    ]);
    final outcome = run.outcome();

    expect(outcome.estimatedDifficulty, inInclusiveRange(20, 80));
    expect(outcome.knownCardIds, contains(claimed.id));
    expect(outcome.knownCardIds, isNot(contains(missed.id)));
    expect(outcome.knownCardIds, isNot(contains(cards.last.id)));
  });

  test('the known set follows the learning path, not raw difficulty', () {
    final cards = [
      testCard(
        'frequent-hard',
        difficulty: 90,
        frequency: 1,
        jlptLevel: JlptLevel.n5,
      ),
      testCard(
        'rare-easy',
        difficulty: 1,
        frequency: 4000,
        jlptLevel: JlptLevel.n1,
      ),
    ];
    final ranked = placementRanked(cards);
    expect(ranked.first.id, 'frequent-hard');
    expect(ranked.last.id, 'rare-easy');

    final run = PlacementTestEngine().replay(cards, [
      PlacementAnswer(cardId: 'frequent-hard', known: true),
      PlacementAnswer(cardId: 'rare-easy', known: false),
    ]);
    final known = run.outcome().knownCardIds;
    expect(known, contains('frequent-hard'));
    expect(known, isNot(contains('rare-easy')));
  });

  test('the test never asks a 21st question', () {
    final cards = ladder();
    final run = answerAll(cards, (card) => card.difficulty.isEven);
    expect(run.answeredCount, lessThanOrEqualTo(20));
    expect(run.currentQuestion, isNull);

    final extra = cards.firstWhere(
      (card) => run.steps.every((step) => step.cardId != card.id),
    );
    run.record(PlacementAnswer(cardId: extra.id, known: true));
    expect(run.answeredCount, lessThanOrEqualTo(20));
    expect(run.steps, hasLength(run.answeredCount));
  });

  test('a higher maxQuestions still cannot exceed 20', () {
    final cards = ladder();
    final run = PlacementTestEngine(maxQuestions: 100).replay(cards, const []);
    var asked = 0;
    while (run.currentQuestion != null) {
      run.record(
        PlacementAnswer(cardId: run.currentQuestion!.id, known: false),
      );
      asked++;
    }
    expect(asked, lessThanOrEqualTo(placementMaxQuestions));
    expect(
      PlacementTestEngine(
        maxQuestions: 100,
      ).estimatedQuestionCount(cards.length),
      placementMaxQuestions,
    );
  });

  test('the same seed resumes on the same kanji', () {
    final cards = ladder();
    const engine = PlacementTestEngine(selectionSeed: 7);
    final first = engine.replay(cards, const []);
    final answers = <PlacementAnswer>[];
    for (var i = 0; i < 4; i++) {
      final question = first.currentQuestion!;
      final answer = PlacementAnswer(cardId: question.id, known: true);
      answers.add(answer);
      first.record(answer);
    }
    final pending = first.currentQuestion!;

    final resumed = engine.replay(cards, answers);
    expect(resumed.currentQuestion?.id, pending.id);
    expect(
      resumed.estimatedDifficulty,
      closeTo(first.estimatedDifficulty, 0.001),
    );
    expect(resumed.steps, hasLength(4));
  });

  test('different seeds can choose different kanji near a target', () {
    final cards = [
      for (var copy = 0; copy < 6; copy++)
        testCard('near-$copy', difficulty: 10, jlptLevel: JlptLevel.n5),
    ];
    final firstIds = {
      for (var seed = 1; seed <= 12; seed++)
        PlacementTestEngine(
          selectionSeed: seed,
        ).replay(cards, const []).currentQuestion?.id,
    };
    expect(firstIds.length, greaterThan(1));
  });

  test('a kanji with no difficulty is still on the learning path', () {
    final cards = [
      testCard('blank', difficulty: 0),
      testCard('easy', difficulty: 4, jlptLevel: JlptLevel.n5),
    ];
    expect(placementRanked(cards).map((card) => card.id), ['easy', 'blank']);
    final run = PlacementTestEngine().replay(cards, const []);
    final asked = <String>[];
    while (run.currentQuestion != null) {
      asked.add(run.currentQuestion!.id);
      run.record(
        PlacementAnswer(cardId: run.currentQuestion!.id, known: false),
      );
    }
    expect(asked, ['easy', 'blank']);
  });

  test('an empty pool is finished before it starts', () {
    final run = PlacementTestEngine().replay(const [], const []);
    expect(run.isFinished, isTrue);
    expect(run.outcome().nothingToPlace, isTrue);
    expect(run.outcome().knownCardIds, isEmpty);
  });

  test('the label follows the catalog, not equal JLPT slices', () {
    final cards = [
      for (var difficulty = 1; difficulty <= 8; difficulty++)
        testCard(
          'n5-$difficulty',
          difficulty: difficulty,
          jlptLevel: JlptLevel.n5,
        ),
      for (var difficulty = 9; difficulty <= 16; difficulty++)
        testCard(
          'n4-$difficulty',
          difficulty: difficulty,
          jlptLevel: JlptLevel.n4,
        ),
    ];
    final corpus = PlacementCorpus(cards);
    final fourth = corpus.positions['n5-4']!.toDouble();
    final ninth = corpus.positions['n4-9']!.toDouble();
    expect(corpus.positionFor(fourth), 4);
    expect(
      corpus
          .describe(estimatedDifficulty: fourth, intervalHigh: fourth.toInt())
          .headline,
      "You're roughly mid N5",
    );
    expect(
      corpus
          .describe(estimatedDifficulty: ninth, intervalHigh: ninth.toInt())
          .headline,
      "You're roughly early N4",
    );
    expect(
      corpus
          .describe(estimatedDifficulty: fourth, intervalHigh: ninth.toInt())
          .detail,
      contains('N4'),
    );
  });

  test('the self-assessment slices overlap by position, not raw thirds', () {
    final cards = ladder();
    final beginner = placementBandFor(cards, PlacementSelfAssessment.beginner)!;
    final intermediate = placementBandFor(
      cards,
      PlacementSelfAssessment.intermediate,
    )!;
    final expert = placementBandFor(cards, PlacementSelfAssessment.expert)!;

    expect(beginner.high, greaterThanOrEqualTo(intermediate.low));
    expect(intermediate.high, greaterThanOrEqualTo(expert.low));
    expect(beginner.center, lessThan(intermediate.center));
    expect(intermediate.center, lessThan(expert.center));
    expect(placementBandFor(cards, PlacementSelfAssessment.newUser), isNull);

    // Four kanji. 35% of the learning path is the second card's path
    // position, not its difficulty and not the number 35.
    final gapped = [
      testCard('a', difficulty: 1),
      testCard('b', difficulty: 2),
      testCard('c', difficulty: 3),
      testCard('d', difficulty: 100),
    ];
    final ranked = placementRanked(gapped);
    final positions = placementPathPositions(ranked);
    final early = placementBandFor(gapped, PlacementSelfAssessment.beginner)!;
    expect(early.low, positions[ranked.first.id]);
    expect(early.high, positions[ranked[1].id]);
    expect(early.high, isNot(35));
    expect(early.high, isNot(ranked[1].difficulty));
  });

  test('the starting bell sits in the slice and still has a tail', () {
    final cards = ladder();
    for (final assessment in [
      PlacementSelfAssessment.beginner,
      PlacementSelfAssessment.intermediate,
      PlacementSelfAssessment.expert,
    ]) {
      final band = placementBandFor(cards, assessment)!;
      final posterior = PlacementPosterior.centered(
        band.center,
        spread: placementSelfAssessmentSpreadFor(band),
      );
      var inside = 0.0;
      var outside = 0.0;
      final weights = posterior.weights;
      for (var index = 0; index < weights.length; index++) {
        final position = index + placementMinDifficulty;
        if (position >= band.low && position <= band.high) {
          inside += weights[index];
        } else {
          outside += weights[index];
        }
      }
      expect(inside, greaterThan(outside));
      expect(outside, greaterThan(0.05));
      expect(posterior.mean, closeTo(band.center, 12));
    }

    final beginner = PlacementTestEngine().replay(
      cards,
      const [],
      selfAssessment: PlacementSelfAssessment.beginner,
    );
    final intermediate = PlacementTestEngine().replay(
      cards,
      const [],
      selfAssessment: PlacementSelfAssessment.intermediate,
    );
    final expert = PlacementTestEngine().replay(
      cards,
      const [],
      selfAssessment: PlacementSelfAssessment.expert,
    );
    expect(
      beginner.estimatedDifficulty,
      lessThan(intermediate.estimatedDifficulty),
    );
    expect(
      intermediate.estimatedDifficulty,
      lessThan(expert.estimatedDifficulty),
    );
  });

  test('opening questions come from the selected slice', () {
    final cards = ladder();
    final cases = {
      PlacementSelfAssessment.beginner: placementBandFor(
        cards,
        PlacementSelfAssessment.beginner,
      )!,
      PlacementSelfAssessment.intermediate: placementBandFor(
        cards,
        PlacementSelfAssessment.intermediate,
      )!,
      PlacementSelfAssessment.expert: placementBandFor(
        cards,
        PlacementSelfAssessment.expert,
      )!,
    };

    for (final entry in cases.entries) {
      final run = PlacementTestEngine(
        selectionSeed: 4,
      ).replay(cards, const [], selfAssessment: entry.key);
      final opening = <int>[];
      for (var n = 0; n < 2; n++) {
        final question = run.currentQuestion!;
        opening.add(question.difficulty);
        run.record(PlacementAnswer(cardId: question.id, known: false));
      }
      for (final difficulty in opening) {
        expect(difficulty, greaterThanOrEqualTo(entry.value.low));
        expect(difficulty, lessThanOrEqualTo(entry.value.high));
      }
    }

    // Two misses in a high slice abandon the rest of the opening spread
    // and step downward, instead of asking something harder.
    final expertRun = PlacementTestEngine(
      selectionSeed: 4,
    ).replay(cards, const [], selfAssessment: PlacementSelfAssessment.expert);
    final expertBand = cases[PlacementSelfAssessment.expert]!;
    expertRun.record(
      PlacementAnswer(cardId: expertRun.currentQuestion!.id, known: false),
    );
    expertRun.record(
      PlacementAnswer(cardId: expertRun.currentQuestion!.id, known: false),
    );
    expect(expertRun.currentQuestion!.difficulty, lessThan(expertBand.center));

    final beginner = cases[PlacementSelfAssessment.beginner]!;
    expect(beginner.high, lessThan(50));
    final expert = cases[PlacementSelfAssessment.expert]!;
    expect(expert.low, greaterThan(40));
  });

  test('a strong performance can leave the starting slice', () {
    final cards = ladder();
    final beginner = placementBandFor(cards, PlacementSelfAssessment.beginner)!;
    final climbed = answerAll(
      cards,
      (card) => true,
      assessment: PlacementSelfAssessment.beginner,
    );
    expect(climbed.answeredCount, lessThanOrEqualTo(placementMaxQuestions));
    expect(
      climbed.steps.any((step) => step.difficulty > beginner.high),
      isTrue,
    );
    expect(climbed.estimatedDifficulty, greaterThan(beginner.high + 15));

    final intermediate = placementBandFor(
      cards,
      PlacementSelfAssessment.intermediate,
    )!;
    final rose = answerAll(
      cards,
      (card) => true,
      assessment: PlacementSelfAssessment.intermediate,
    );
    expect(rose.estimatedDifficulty, greaterThan(intermediate.center + 15));
    expect(
      rose.steps.any((step) => step.difficulty > intermediate.high),
      isTrue,
    );
  });

  test('a weak performance can fall below the starting slice', () {
    final cards = ladder();
    final expert = placementBandFor(cards, PlacementSelfAssessment.expert)!;
    final fell = answerAll(
      cards,
      (card) => false,
      assessment: PlacementSelfAssessment.expert,
    );
    expect(fell.answeredCount, lessThanOrEqualTo(placementMaxQuestions));
    expect(fell.steps.any((step) => step.difficulty < expert.low), isTrue);
    expect(fell.estimatedDifficulty, lessThan(expert.low - 10));
    expect(fell.outcome().knownCardIds, isNot(contains(cards.last.id)));

    final intermediate = placementBandFor(
      cards,
      PlacementSelfAssessment.intermediate,
    )!;
    final dropped = answerAll(
      cards,
      (card) => false,
      assessment: PlacementSelfAssessment.intermediate,
    );
    expect(dropped.estimatedDifficulty, lessThan(intermediate.center - 10));
    expect(
      dropped.steps.any((step) => step.difficulty < intermediate.low),
      isTrue,
    );

    final excelled = answerAll(
      cards,
      (card) => true,
      assessment: PlacementSelfAssessment.intermediate,
    );
    expect(
      dropped.estimatedDifficulty,
      lessThan(excelled.estimatedDifficulty - 25),
    );
    expect(
      dropped.outcome().knownCardIds.length,
      lessThan(excelled.outcome().knownCardIds.length),
    );
    for (final step in dropped.steps) {
      expect(dropped.outcome().knownCardIds, isNot(contains(step.cardId)));
    }
  });

  test('the real catalog opens inside each slice and can leave it', () async {
    final cards = await const HardcodedKanjiRepository().getAll();
    for (final assessment in const [
      PlacementSelfAssessment.beginner,
      PlacementSelfAssessment.intermediate,
      PlacementSelfAssessment.expert,
    ]) {
      final band = placementBandFor(cards, assessment)!;
      final opening = PlacementTestEngine(
        selectionSeed: 3,
      ).replay(cards, const [], selfAssessment: assessment);
      final question = opening.currentQuestion!;
      final path = PlacementCorpus(cards);
      expect(
        path.positions[question.id],
        inInclusiveRange(band.low, band.high),
      );
    }

    final beginner = placementBandFor(cards, PlacementSelfAssessment.beginner)!;
    final climbed = answerAll(
      cards,
      (card) => true,
      assessment: PlacementSelfAssessment.beginner,
    );
    expect(climbed.answeredCount, lessThanOrEqualTo(placementMaxQuestions));
    expect(
      climbed.steps.any((step) => step.difficulty > beginner.high),
      isTrue,
    );
    expect(climbed.estimatedDifficulty, greaterThan(beginner.center + 10));

    final expert = placementBandFor(cards, PlacementSelfAssessment.expert)!;
    final fell = answerAll(
      cards,
      (card) => false,
      assessment: PlacementSelfAssessment.expert,
    );
    expect(fell.steps.any((step) => step.difficulty < expert.low), isTrue);
    expect(fell.estimatedDifficulty, lessThan(expert.center - 10));
    final hardest = placementRanked(cards).last;
    expect(fell.outcome().knownCardIds, isNot(contains(hardest.id)));
  });

  test('a high self-assessment with mixed answers does not stop early', () {
    final cards = ladder();
    final run = answerAll(
      cards,
      (card) => card.difficulty <= 30,
      assessment: PlacementSelfAssessment.expert,
    );
    expect(run.answeredCount, greaterThanOrEqualTo(placementMinQuestions));
    expect(run.answeredCount, lessThanOrEqualTo(placementMaxQuestions));
    expect(run.steps.where((step) => !step.correct).length, greaterThan(1));
    expect(run.steps.where((step) => step.correct).length, greaterThan(0));
  });

  test(
    'the known set does not skip kanji above the demonstrated level',
    () async {
      final cards = await const HardcodedKanjiRepository().getAll();
      final positions = PlacementCorpus(cards).positions;
      final cases = <(int, PlacementSelfAssessment)>[
        (10, PlacementSelfAssessment.beginner),
        (35, PlacementSelfAssessment.intermediate),
        (80, PlacementSelfAssessment.expert),
      ];
      for (final (truth, assessment) in cases) {
        final run = answerAll(
          cards,
          (card) => (positions[card.id] ?? placementMaxDifficulty) <= truth,
          assessment: assessment,
        );
        final known = run.outcome().knownCardIds.toSet();
        expect(known, isNotEmpty);
        var lowestMiss = placementMaxDifficulty + 1;
        for (final step in run.steps) {
          if (step.correct) {
            expect(known, contains(step.cardId));
          } else {
            expect(known, isNot(contains(step.cardId)));
            if (step.difficulty < lowestMiss) lowestMiss = step.difficulty;
          }
        }
        for (final card in cards) {
          if (!known.contains(card.id)) continue;
          final claimed = run.steps.any(
            (step) => step.cardId == card.id && step.correct,
          );
          if (claimed) continue;
          expect(positions[card.id], lessThan(lowestMiss));
          expect(positions[card.id], lessThanOrEqualTo(truth));
        }
      }

      final overclaimed = answerAll(
        cards,
        (card) => (positions[card.id] ?? placementMaxDifficulty) <= 10,
        assessment: PlacementSelfAssessment.expert,
      );
      final extra = cards.where(
        (card) =>
            overclaimed.outcome().knownCardIds.contains(card.id) &&
            (positions[card.id] ?? 0) > 10,
      );
      expect(extra.length, lessThan(80));
    },
  );

  test('the same self-assessment resumes on the same kanji', () {
    final cards = ladder();
    const engine = PlacementTestEngine(selectionSeed: 7);
    final first = engine.replay(
      cards,
      const [],
      selfAssessment: PlacementSelfAssessment.beginner,
    );
    final answers = <PlacementAnswer>[];
    for (var i = 0; i < 4; i++) {
      final question = first.currentQuestion!;
      final answer = PlacementAnswer(cardId: question.id, known: true);
      answers.add(answer);
      first.record(answer);
    }
    final pending = first.currentQuestion!;
    final resumed = engine.replay(
      cards,
      answers,
      selfAssessment: PlacementSelfAssessment.beginner,
    );
    expect(resumed.currentQuestion?.id, pending.id);
    expect(
      resumed.estimatedDifficulty,
      closeTo(first.estimatedDifficulty, 0.001),
    );
  });

  test('one slip on an easy kanji does not cap the known set', () {
    final cards = ladder();
    PlacementAnswer at(int difficulty, bool known) => PlacementAnswer(
      cardId: cards.firstWhere((card) => card.difficulty == difficulty).id,
      known: known,
    );
    final run = PlacementTestEngine().replay(cards, [
      at(8, false),
      for (final difficulty in [20, 30, 40, 50, 55, 60]) at(difficulty, true),
      for (final difficulty in [70, 75, 85]) at(difficulty, false),
    ]);
    final known = run.outcome().knownCardIds.toSet();
    final slipped = cards.firstWhere((card) => card.difficulty == 8);
    expect(known, isNot(contains(slipped.id)));
    // Untested kanji past the slip are still granted.
    final untested = cards.firstWhere((card) => card.difficulty == 25);
    expect(known, contains(untested.id));

    // A miss that no later answer contradicts still caps the set.
    final gap = PlacementTestEngine().replay(cards, [
      at(8, false),
      at(20, true),
      for (final difficulty in [30, 40, 50]) at(difficulty, false),
    ]);
    for (final id in gap.outcome().knownCardIds) {
      if (id == cards.firstWhere((card) => card.difficulty == 20).id) continue;
      expect(cards.firstWhere((card) => card.id == id).difficulty, lessThan(8));
    }
  });

  test('each question is the one that narrows the estimate most', () {
    final cards = ladder();
    final run = PlacementTestEngine().replay(cards, const []);
    // A uniform prior is split down the middle.
    expect(run.currentQuestion!.difficulty, inInclusiveRange(45, 56));
    run.record(PlacementAnswer(cardId: run.currentQuestion!.id, known: true));
    expect(run.currentQuestion!.difficulty, greaterThan(56));
  });

  test(
    'retakes by the same learner land close together on the real catalog',
    () async {
      final cards = await const HardcodedKanjiRepository().getAll();
      final ranked = placementRanked(cards);
      final rank = {for (var i = 0; i < ranked.length; i++) ranked[i].id: i};
      // A learner who knows about the first 800 kanji on the path, with a
      // fuzzy edge and the odd slip or lucky guess either side of it.
      const truth = 800;
      var noise = 12345;
      double nextRandom() {
        noise = (noise * 1103515245 + 12345) & 0x7fffffff;
        return noise / 0x7fffffff;
      }

      final counts = <int>[];
      for (var seed = 1; seed <= 30; seed++) {
        final run = PlacementTestEngine(selectionSeed: seed * 7919).replay(
          cards,
          const [],
          selfAssessment: PlacementSelfAssessment.intermediate,
        );
        while (run.currentQuestion != null) {
          final question = run.currentQuestion!;
          final distance = (rank[question.id]! - truth) / 80;
          final knows = 0.03 + 0.94 / (1 + math.exp(distance));
          run.record(
            PlacementAnswer(cardId: question.id, known: nextRandom() < knows),
          );
        }
        expect(run.answeredCount, lessThanOrEqualTo(placementMinQuestions + 2));
        counts.add(run.outcome().knownCardIds.length);
      }
      counts.sort();
      final spread = counts[26] - counts[3];
      expect(spread, lessThan(220));
      expect(counts[15], inInclusiveRange(truth - 200, truth + 50));
    },
  );

  group('kanji already in reviews', () {
    test('lead the path and set a floor under the estimate', () {
      final cards = ladder();
      final studied = {
        for (final card in cards)
          if (card.difficulty <= 30) card.id,
      };
      final corpus = PlacementCorpus(cards, studied: studied);
      expect(corpus.ranked.take(30).map((card) => card.id).toSet(), studied);
      expect(corpus.studiedCount, 30);

      final pool = [
        for (final card in cards)
          if (!studied.contains(card.id)) card,
      ];
      // Says no to everything the test shows.
      final run = const PlacementTestEngine.batched().replay(
        pool,
        const [],
        corpus: cards,
        studied: studied,
        selfAssessment: PlacementSelfAssessment.beginner,
      );
      while (!run.isFinished) {
        for (final card in run.currentScreen) {
          run.record(PlacementAnswer(cardId: card.id, known: false));
        }
      }
      expect(run.estimatedDifficulty, greaterThanOrEqualTo(30));
      expect(run.outcome().knownCardIds, isEmpty);
      expect(run.outcome().corpusPosition, greaterThanOrEqualTo(30));
    });

    test('a long-time learner is placed past what they study', () async {
      final cards = await const HardcodedKanjiRepository().getAll();
      // Studies the first 200 kanji of the path and can write 60 more.
      final path = placementRanked(cards);
      final studied = path.take(200).map((card) => card.id).toSet();
      final pool = [
        for (final card in cards)
          if (!studied.contains(card.id)) card,
      ];
      final ahead = PlacementCorpus(cards, studied: studied).ranked;
      final writes = ahead.take(260).map((card) => card.id).toSet();
      final found = <int>[];
      for (var seed = 1; seed <= 6; seed++) {
        final run = PlacementTestEngine.batched(selectionSeed: seed).replay(
          pool,
          const [],
          corpus: cards,
          studied: studied,
          selfAssessment: PlacementSelfAssessment.beginner,
        );
        while (!run.isFinished) {
          for (final card in run.currentScreen) {
            run.record(
              PlacementAnswer(cardId: card.id, known: writes.contains(card.id)),
            );
          }
        }
        final outcome = run.outcome();
        expect(outcome.corpusPosition, inInclusiveRange(200, 280));
        found.add(outcome.knownCardIds.length);
      }
      for (final count in found) {
        expect(count, inInclusiveRange(30, 70));
      }
    });
  });

  group('batched screens', () {
    test('a screen holds several new kanji and replays the same', () {
      final cards = ladder();
      const engine = PlacementTestEngine.batched(selectionSeed: 5);
      final run = engine.replay(cards, const []);
      final first = run.currentScreen;
      expect(first, hasLength(placementBatchSize));
      expect(first.map((card) => card.id).toSet(), hasLength(first.length));

      final answers = [
        for (final card in first)
          PlacementAnswer(cardId: card.id, known: card.difficulty < 50),
      ];
      // The screen does not change while it is being answered.
      run.record(answers.first);
      expect(
        run.currentScreen.map((card) => card.id),
        first.skip(1).map((card) => card.id),
      );
      for (final answer in answers.skip(1)) {
        run.record(answer);
      }
      expect(run.screensAnswered, 1);
      final second = run.currentScreen.map((card) => card.id).toList();
      expect(
        second.toSet().intersection(first.map((c) => c.id).toSet()),
        isEmpty,
      );

      final resumed = engine.replay(cards, answers);
      expect(resumed.currentScreen.map((card) => card.id).toList(), second);
    });

    test('the test ends after the set number of screens', () {
      final cards = ladder();
      final run = const PlacementTestEngine.batched().replay(cards, const []);
      var screens = 0;
      while (!run.isFinished) {
        for (final card in run.currentScreen) {
          run.record(
            PlacementAnswer(cardId: card.id, known: card.difficulty <= 40),
          );
        }
        screens++;
      }
      expect(screens, placementBatchScreens);
      expect(run.answeredCount, placementBatchScreens * placementBatchSize);
      expect(run.estimatedDifficulty, inInclusiveRange(30, 50));
      expect(
        const PlacementTestEngine.batched().estimatedQuestionCount(
          cards.length,
        ),
        placementBatchScreens,
      );
    });

    test('a tiny pool fills a short last screen', () {
      final cards = [
        for (var i = 1; i <= 7; i++) testCard('k$i', difficulty: i * 10),
      ];
      final run = const PlacementTestEngine.batched().replay(cards, const []);
      final seen = <String>{};
      while (!run.isFinished) {
        for (final card in run.currentScreen) {
          seen.add(card.id);
          run.record(PlacementAnswer(cardId: card.id, known: false));
        }
      }
      expect(seen, hasLength(7));
    });

    test('retakes land closer together than with single questions', () async {
      final cards = await const HardcodedKanjiRepository().getAll();
      final ranked = placementRanked(cards);
      final rank = {for (var i = 0; i < ranked.length; i++) ranked[i].id: i};
      const truth = 800;
      var noise = 12345;
      double nextRandom() {
        noise = (noise * 1103515245 + 12345) & 0x7fffffff;
        return noise / 0x7fffffff;
      }

      final counts = <int>[];
      for (var seed = 1; seed <= 30; seed++) {
        final run = PlacementTestEngine.batched(selectionSeed: seed * 7919)
            .replay(
              cards,
              const [],
              selfAssessment: PlacementSelfAssessment.intermediate,
            );
        while (!run.isFinished) {
          for (final card in run.currentScreen) {
            final distance = (rank[card.id]! - truth) / 80;
            final knows = 0.03 + 0.94 / (1 + math.exp(distance));
            run.record(
              PlacementAnswer(cardId: card.id, known: nextRandom() < knows),
            );
          }
        }
        counts.add(run.outcome().knownCardIds.length);
      }
      counts.sort();
      expect(counts[26] - counts[3], lessThan(160));
      expect(counts[15], inInclusiveRange(truth - 120, truth + 50));
    });
  });
}

JlptLevel _levelFor(int difficulty) {
  if (difficulty <= 20) return JlptLevel.n5;
  if (difficulty <= 40) return JlptLevel.n4;
  if (difficulty <= 60) return JlptLevel.n3;
  if (difficulty <= 80) return JlptLevel.n2;
  return JlptLevel.n1;
}
