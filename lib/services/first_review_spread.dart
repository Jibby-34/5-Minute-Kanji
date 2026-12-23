import '../core/models/card_schedule.dart';
import '../core/models/start_of_day.dart';
import '../core/utils/clock.dart';
import '../repositories/progress_repository.dart';
import 'card_time_estimator.dart';
import 'fsrs_memory.dart';
import 'review_load_forecast.dart' show calendarDaysBetween;

/// Most of the daily goal that first reviews of known kanji may take on one
/// day. The rest is left for the reviews they lead to, and for new kanji.
const double firstReviewGoalShare = 0.3;

/// Furthest study day a first review is moved to make room.
///
/// If every day up to here is full, the quietest one takes the kanji.
const int firstReviewHorizonDays = 730;

/// Spreads the first reviews of known kanji over days that have time for them.
///
/// Each kanji has a preferred day, from its own memory estimate. It gets the
/// first day from there on whose first reviews still fit in
/// [firstReviewGoalShare] of the daily goal. Kanji that prefer an earlier day,
/// the harder ones, are placed first, so the easiest wait the longest.
///
/// Only the due date moves. A longer wait is not evidence of a stronger
/// memory, so FSRS stability keeps the original estimate.
class FirstReviewSpread {
  FirstReviewSpread({
    required this.dailyGoal,
    this.estimator = const CardTimeEstimator(),
  });

  final Duration dailyGoal;
  final CardTimeEstimator estimator;
  final Map<int, int> _seconds = {};

  late final double _budget = dailyGoal.inSeconds * firstReviewGoalShare;

  /// Counts a first review that is already on [day] and stays there.
  void reserve(int day) {
    _seconds[day] = (_seconds[day] ?? 0) + _cost(day);
  }

  /// Chosen day for every id in [preferred], in days from today.
  Map<String, int> assign(Map<String, int> preferred) {
    final order = preferred.entries.toList()
      ..sort((a, b) {
        final byDay = a.value.compareTo(b.value);
        return byDay != 0 ? byDay : a.key.compareTo(b.key);
      });
    // A day found full stays full, so the search never restarts behind it.
    var from = 1;
    final result = <String, int>{};
    for (final entry in order) {
      final wanted = entry.value < 1 ? 1 : entry.value;
      if (wanted > from) from = wanted;
      while (from <= firstReviewHorizonDays && !_fits(from)) {
        from++;
      }
      final day = from <= firstReviewHorizonDays ? from : _quietest(wanted);
      reserve(day);
      result[entry.key] = day;
    }
    return result;
  }

  /// An empty day always takes one, however short the goal is.
  bool _fits(int day) {
    final used = _seconds[day] ?? 0;
    return used == 0 || used + _cost(day) <= _budget;
  }

  int _quietest(int from) {
    var best = from;
    for (var day = from + 1; day <= firstReviewHorizonDays; day++) {
      if ((_seconds[day] ?? 0) < (_seconds[best] ?? 0)) best = day;
    }
    return best;
  }

  final Map<int, int> _costs = {};

  /// Expected seconds for a first review after a wait of [day] days.
  int _cost(int day) => _costs[day] ??= estimator
      .estimate(
        CardSchedule.fresh('', DateTime(2000)).copyWith(
          state: CardLearningState.review,
          interval: Duration(days: day),
        ),
        isNew: false,
      )
      .inSeconds;
}

/// Reads the learner's goal, pace and waiting known kanji for
/// [FirstReviewSpread].
class FirstReviewSpreadService {
  const FirstReviewSpreadService({
    required this.progressRepository,
    Clock? clock,
  }) : clock = clock ?? DateTime.now;

  final ProgressRepository progressRepository;
  final Clock clock;

  /// Days to wait for kanji being marked known now, given the wait each one's
  /// memory estimate asks for.
  Future<Map<String, int>> waitsFor(
    Map<String, int> preferredDays, {
    required DateTime now,
    required Map<String, CardSchedule> existing,
  }) async {
    final startOfDay = (await progressRepository.getSettings()).startOfDay;
    final spread = await _spread();
    final today = startOfDay.studyDate(now);
    for (final schedule in existing.values) {
      if (!schedule.awaitsFirstKnownReview || schedule.isTricky) continue;
      if (preferredDays.containsKey(schedule.cardId)) continue;
      spread.reserve(_dayOf(schedule.dueAt, today, startOfDay));
    }
    return spread.assign(preferredDays);
  }

  /// Fits first reviews that are still ahead to the current daily goal.
  ///
  /// Onboarding asks for the goal after the placement test, and Settings can
  /// change it later. Reviews due today or overdue stay where they are, as do
  /// imported kanji, whose dates come from the other app.
  Future<void> respread() async {
    final now = clock();
    final startOfDay = (await progressRepository.getSettings()).startOfDay;
    final today = startOfDay.studyDate(now);
    final spread = await _spread();
    final waiting = <String, CardSchedule>{};
    final preferred = <String, int>{};
    for (final schedule in (await progressRepository.getSchedules()).values) {
      if (!schedule.awaitsFirstKnownReview || schedule.isTricky) continue;
      final day = _dayOf(schedule.dueAt, today, startOfDay);
      final memory = FsrsMemory.memoryOf(schedule);
      if (schedule.imported || day < 1 || memory == null) {
        spread.reserve(day);
        continue;
      }
      final markedAt = schedule.dueAt.subtract(schedule.interval);
      waiting[schedule.cardId] = schedule;
      preferred[schedule.cardId] = _dayOf(
        markedAt.add(Duration(days: memory.stability.round())),
        today,
        startOfDay,
      );
    }
    if (waiting.isEmpty) return;

    final moved = <CardSchedule>[];
    spread.assign(preferred).forEach((id, day) {
      final schedule = waiting[id]!;
      final shift = Duration(
        days: day - _dayOf(schedule.dueAt, today, startOfDay),
      );
      if (shift == Duration.zero) return;
      final memory = FsrsMemory.memoryOf(schedule)!;
      moved.add(
        schedule.copyWith(
          dueAt: schedule.dueAt.add(shift),
          // Still counted from the moment the kanji was marked.
          interval: schedule.interval + shift,
          // Older saves derive these from the interval that just changed.
          stability: memory.stability,
          difficulty: memory.difficulty,
        ),
      );
    });
    if (moved.isEmpty) return;
    await progressRepository.saveSchedules(moved);
  }

  Future<FirstReviewSpread> _spread() async {
    final settings = await progressRepository.getSettings();
    return FirstReviewSpread(
      dailyGoal: Duration(minutes: settings.dailyStudyMinutes),
      estimator: const CardTimeEstimator().withModel(
        await progressRepository.getReviewDurationModel(),
      ),
    );
  }

  static int _dayOf(DateTime at, DateTime today, StartOfDay startOfDay) =>
      calendarDaysBetween(today, startOfDay.studyDate(at));
}
