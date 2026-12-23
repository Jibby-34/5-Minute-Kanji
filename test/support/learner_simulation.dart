import 'dart:math' as math;

import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/curriculum_mode.dart';
import 'package:fiveminutekanji/core/models/kanji_card.dart';
import 'package:fiveminutekanji/core/models/progress.dart';
import 'package:fiveminutekanji/core/models/review.dart';
import 'package:fiveminutekanji/core/models/review_duration.dart';
import 'package:fiveminutekanji/core/models/study_day_type.dart';
import 'package:fiveminutekanji/services/daily_workload.dart';
import 'package:fiveminutekanji/services/fsrs_memory.dart';
import 'package:fiveminutekanji/services/mark_as_known.dart';
import 'package:fiveminutekanji/services/srs_engine.dart';
import 'package:fiveminutekanji/services/streak_service.dart';

import 'fakes.dart';

/// One study day as the learner lived it.
class SimulatedDay {
  const SimulatedDay({
    required this.day,
    required this.newKanji,
    required this.reviews,
    required this.planned,
    required this.backlog,
    required this.dayType,
    required this.remaining,
  });

  final int day;
  final int newKanji;
  final int reviews;

  /// Time the plan reserved for the sitting.
  final Duration planned;

  /// Due reviews the sitting left behind.
  final int backlog;
  final StudyDayType dayType;

  /// Kanji not introduced yet when the day began.
  final int remaining;
}

/// Plays a learner through the app's real planner and scheduler, one study
/// day at a time. Answers are drawn from a seeded generator, so a run always
/// repeats exactly.
class LearnerSimulation {
  LearnerSimulation({
    int catalogSize = 2000,
    int minutes = 5,
    int? fixedNewKanji,
    this.memory = 1,
    double pace = 1,
    this.finishesExtra = false,
    int seed = 7,
  }) : _random = math.Random(seed),
       cards = [
         for (var i = 0; i < catalogSize; i++)
           testCard(
             'k${i.toString().padLeft(4, '0')}',
             difficulty: 1 + i * 99 ~/ catalogSize,
             frequency: i + 1,
           ),
       ],
       progress = MemoryProgressRepository(
         settings: AppSettings(
           dailyStudyMinutes: minutes,
           newKanjiPerDay: fixedNewKanji,
           curriculumMode: CurriculumMode.frequency,
         ),
         reviewDurations: pace == 1 ? null : _paceModel(pace),
       );

  static final DateTime start = DateTime(2026, 1, 5, 18);
  static const engine = SrsEngine();

  /// Recall is FSRS retrievability to this power. Above 1 forgets faster.
  final double memory;

  /// Takes the optional reviews offered after every sitting.
  final bool finishesExtra;

  final List<KanjiCard> cards;
  final MemoryProgressRepository progress;
  final math.Random _random;

  /// Kanji that were marked known although the learner does not know them.
  final Set<String> bluffed = {};
  final List<SimulatedDay> days = [];

  late final DailyWorkloadService workload = DailyWorkloadService(
    kanjiRepository: FakeKanjiRepository(cards),
    progressRepository: progress,
  );

  static ReviewDurationModel _paceModel(double pace) {
    PaceStats stats(int seconds) =>
        PaceStats(ewmaMs: (seconds * 1000 * pace).round(), count: 50);
    return ReviewDurationModel(
      global: stats(17),
      newCards: stats(26),
      young: stats(18),
      mature: stats(13),
    );
  }

  DateTime at(int day) =>
      DateTime(start.year, start.month, start.day + day, 18);

  /// Marks the first [count] kanji known, as a placement test does.
  Future<void> place(int count, {double bluff = 0}) async {
    final ids = [for (final card in cards.take(count)) card.id];
    await MarkAsKnownService(
      progressRepository: progress,
      srsEngine: engine,
      kanjiRepository: FakeKanjiRepository(cards),
      clock: () => start,
    ).markKanjiAsKnownAll(ids, proficiencyEstimate: 100 * count / cards.length);
    bluffed.addAll(ids.where((_) => _random.nextDouble() < bluff));
  }

  /// Studies on every day in [from, to) that [when] allows.
  Future<void> run(int from, int to, {bool Function(int day)? when}) async {
    for (var day = from; day < to; day++) {
      if (when != null && !when(day)) continue;
      await _study(day);
    }
  }

  Future<void> _study(int day) async {
    final now = at(day);
    final before = await workload.read(now: now);
    final remaining = cards.where((card) => _isNew(card.id)).length;
    var fresh = 0;
    var reviews = 0;
    final streak = const StreakService().recordCompletion(progress.streak, now);
    if (before.sessionCards.isNotEmpty) await progress.saveStreak(streak);
    for (final card in before.sessionCards) {
      if (_isNew(card.id)) {
        final returning =
            progress.schedules[card.id]?.returningFromTricky ?? false;
        _introduce(card.id, now);
        if (!returning) {
          fresh++;
          progress.dailyNewKanji = progress.dailyNewKanji
              .forDay(now)
              .increment();
        }
      } else {
        reviews++;
      }
      _answer(card.id, now);
    }
    await progress.saveDailySessionPlan(
      progress.dailySessionPlan.copyWith(completed: true),
    );
    if (finishesExtra) {
      for (final card in (await workload.read(now: now)).overflowCards) {
        if (_isNew(card.id)) continue;
        _answer(card.id, now);
        reviews++;
      }
    }
    final after = await workload.read(now: now);
    days.add(
      SimulatedDay(
        day: day,
        newKanji: fresh,
        reviews: reviews,
        planned: Duration(seconds: before.allocation.totalSeconds),
        backlog: after.dueCount,
        dayType: before.dayType,
        remaining: remaining,
      ),
    );
  }

  bool _isNew(String id) =>
      (progress.schedules[id]?.state ?? CardLearningState.newCard) ==
      CardLearningState.newCard;

  void _introduce(String id, DateTime now) {
    progress.schedules[id] = engine.introduce(
      current: progress.schedules[id] ?? CardSchedule.fresh(id, now),
      now: now,
    );
  }

  /// Answers until the card is passed or rested, like a real sitting.
  void _answer(String id, DateTime now) {
    var showings = 0;
    while (true) {
      final current = progress.schedules[id]!;
      final recall = FsrsMemory.retrievabilityOf(current, now) ?? 0.9;
      final chance = bluffed.contains(id)
          ? 0.05
          : showings > 0
          ? 0.9
          : math.pow(recall, memory).toDouble();
      final result = _random.nextDouble() < chance
          ? ReviewResult.good
          : ReviewResult.again;
      bluffed.remove(id);
      progress.schedules[id] = engine.schedule(
        current: current,
        result: result,
        now: now,
        studyDays: progress.streak.studyDays,
      );
      progress.history.add(
        ReviewHistoryEntry(
          cardId: id,
          rating: result,
          timestamp: now,
          timeOnCard: const Duration(seconds: 15),
        ),
      );
      // The app keeps the newest 500 answers.
      if (progress.history.length > 500) progress.history.removeAt(0);
      showings++;
      if (result != ReviewResult.again) return;
      if (progress.schedules[id]!.isTricky) return;
    }
  }

  // --- Results ----------------------------------------------------------

  int get newKanji => days.fold(0, (total, day) => total + day.newKanji);

  /// Most study days in a row without a new kanji while some were left.
  int get longestDrySpell {
    var longest = 0;
    var current = 0;
    for (final day in days) {
      current = day.newKanji == 0 && day.remaining > 0 ? current + 1 : 0;
      longest = math.max(longest, current);
    }
    return longest;
  }

  double get longestSittingMinutes => days
      .map((day) => day.planned.inSeconds / 60)
      .fold(0, (a, b) => math.max(a, b));

  double get averageSittingMinutes =>
      days.fold(0, (total, day) => total + day.planned.inSeconds) /
      60 /
      math.max(1, days.length);

  int get emptyDays =>
      days.where((day) => day.newKanji + day.reviews == 0).length;

  int get largestBacklog =>
      days.fold(0, (most, day) => math.max(most, day.backlog));

  int get reinforcementDays =>
      days.where((day) => day.dayType == StudyDayType.reinforcement).length;

  String report(String name) =>
      '${name.padRight(34)} days ${'${days.length}'.padLeft(3)}'
      ' new ${'$newKanji'.padLeft(4)} dry ${'$longestDrySpell'.padLeft(3)}'
      ' empty ${'$emptyDays'.padLeft(3)}'
      ' reinf ${'$reinforcementDays'.padLeft(3)}'
      ' min avg ${averageSittingMinutes.toStringAsFixed(1)}'
      ' max ${longestSittingMinutes.toStringAsFixed(1)}'
      ' backlog max $largestBacklog end ${days.last.backlog}'
      ' tricky ${progress.schedules.values.where((s) => s.isTricky).length}';
}
