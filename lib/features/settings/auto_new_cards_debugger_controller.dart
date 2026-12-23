import 'package:flutter/foundation.dart';

import '../../core/models/daily_session_plan.dart';
import '../../core/models/progress.dart';
import '../../core/utils/clock.dart';
import '../../repositories/kanji_repository.dart';
import '../../repositories/progress_repository.dart';
import '../../services/analytics/analytics_service.dart';
import '../../services/auto_new_cards.dart';
import '../../services/auto_new_cards_scenarios.dart';
import '../../services/daily_workload.dart';

/// One value the debugger can tune, with the range it accepts.
enum AutoNewCardKnob {
  horizonDays('Days to look ahead', 14, 180, whole: true),
  settleDays('First days ignored', 0, 13, whole: true),
  toleratedBacklogRatio('Tolerated backlog (× daily goal)', 0, 10),
  pauseBacklogRatio('Pause new kanji at (× daily goal)', 0.1, 20),
  maxNewShare('Most of today\'s goal for new kanji', 0.05, 1),
  minNewShare('Least of today\'s goal for new kanji', 0, 1),
  priorReviews('Average reviews mixed into recall', 1, 1000);

  const AutoNewCardKnob(this.label, this.min, this.max, {this.whole = false});

  final String label;
  final double min;
  final double max;
  final bool whole;

  String get rangeError =>
      'Enter a ${whole ? 'whole number' : 'value'} from ${_text(min)} to '
      '${_text(max)}.';

  double read(AutoNewCardConfig config) => switch (this) {
    horizonDays => config.horizonDays.toDouble(),
    settleDays => config.settleDays.toDouble(),
    toleratedBacklogRatio => config.toleratedBacklogRatio,
    pauseBacklogRatio => config.pauseBacklogRatio,
    maxNewShare => config.maxNewShare,
    minNewShare => config.minNewShare,
    priorReviews => config.priorReviews,
  };

  String textIn(AutoNewCardConfig config) => _text(read(config));

  AutoNewCardConfig write(AutoNewCardConfig config, double value) =>
      switch (this) {
        horizonDays => config.copyWith(horizonDays: value.round()),
        settleDays => config.copyWith(settleDays: value.round()),
        toleratedBacklogRatio => config.copyWith(toleratedBacklogRatio: value),
        pauseBacklogRatio => config.copyWith(pauseBacklogRatio: value),
        maxNewShare => config.copyWith(maxNewShare: value),
        minNewShare => config.copyWith(minNewShare: value),
        priorReviews => config.copyWith(priorReviews: value),
      };

  /// The number in [text], or null when it is outside the range.
  double? parse(String text) {
    final value = double.tryParse(text.trim());
    if (value == null || !value.isFinite) return null;
    if (value < min || value > max) return null;
    if (whole && value != value.roundToDouble()) return null;
    return value;
  }

  static String _text(double value) => value == value.roundToDouble()
      ? '${value.round()}'
      : value.toStringAsFixed(2);
}

/// In-memory tuning of the automatic new-kanji count.
///
/// [diagnostic] and [goalMinutes] start at what the app uses and are never
/// saved. [rebuildSavedPlan] is the one write, and it uses the production
/// values.
class AutoNewCardsDebuggerController extends ChangeNotifier {
  AutoNewCardsDebuggerController({
    required this.kanjiRepository,
    required this.progressRepository,
    AnalyticsService? analytics,
    Clock? clock,
  }) : workload = DailyWorkloadService(
         kanjiRepository: kanjiRepository,
         progressRepository: progressRepository,
         analytics: analytics,
       ),
       clock = clock ?? DateTime.now;

  final KanjiRepository kanjiRepository;
  final ProgressRepository progressRepository;
  final DailyWorkloadService workload;
  final Clock clock;

  AutoNewCardConfig diagnostic = AutoNewCardConfig.production;
  AutoNewCardScenario scenario = AutoNewCardScenario.live;
  AppSettings settings = const AppSettings();
  DailySessionPlan savedPlan = DailySessionPlan.empty;

  /// Null until the device has been read once.
  AutoNewCardPlan? plan;
  int goalMinutes = AppSettings.defaultDailyStudyMinutes;
  bool rebuilding = false;
  String? rebuildNote;

  AutoNewCardInputs? _live;

  bool get usingProductionValues =>
      diagnostic == AutoNewCardConfig.production &&
      goalMinutes == settings.dailyStudyMinutes;

  Future<void> load() async {
    final inputs = await workload.autoNewCardInputs(now: clock());
    settings = await progressRepository.getSettings();
    savedPlan = await progressRepository.getDailySessionPlan();
    if (_live == null) goalMinutes = settings.dailyStudyMinutes;
    _live = inputs;
    _calculate();
  }

  void selectScenario(AutoNewCardScenario next) {
    scenario = next;
    _calculate();
  }

  /// False when [text] is not a value [knob] accepts, or when it would put
  /// the pause at or below the tolerated backlog.
  bool apply(AutoNewCardKnob knob, String text) {
    final value = knob.parse(text);
    if (value == null) return false;
    final next = knob.write(diagnostic, value);
    if (next.pauseBacklogRatio <= next.toleratedBacklogRatio) return false;
    diagnostic = next;
    _calculate();
    return true;
  }

  /// False when [text] is not a study time Settings could hold.
  bool applyGoal(String text) {
    final value = int.tryParse(text.trim());
    if (value == null || value != AppSettings.clampDailyStudyMinutes(value)) {
      return false;
    }
    goalMinutes = value;
    _calculate();
    return true;
  }

  void reset() {
    diagnostic = AutoNewCardConfig.production;
    goalMinutes = settings.dailyStudyMinutes;
    _calculate();
  }

  /// Builds today's saved queue again with the production values.
  Future<void> rebuildSavedPlan() async {
    if (rebuilding) return;
    rebuilding = true;
    rebuildNote = null;
    notifyListeners();
    try {
      await progressRepository.saveDailySessionPlan(DailySessionPlan.empty);
      await workload.read(now: clock());
      rebuildNote =
          "Today's saved plan was built again with the production values.";
    } catch (_) {
      rebuildNote = 'The saved plan could not be rebuilt.';
    } finally {
      rebuilding = false;
      notifyListeners();
    }
    await load();
  }

  void _calculate() {
    final live = _live;
    if (live != null) {
      final sample = scenario != AutoNewCardScenario.live;
      plan = AutoNewCardPolicy(config: diagnostic).plan(
        AutoNewCardInputs(
          schedules: sample ? scenario.schedules(live.now) : live.schedules,
          now: live.now,
          startOfDay: live.startOfDay,
          dailyGoal: Duration(minutes: goalMinutes),
          estimator: live.estimator,
          history: sample ? const [] : live.history,
          daysSinceNewKanji: sample ? null : live.daysSinceNewKanji,
        ),
      );
    }
    notifyListeners();
  }
}
