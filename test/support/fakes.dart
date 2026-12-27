import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/daily_session_plan.dart';
import 'package:fiveminutekanji/core/models/curriculum.dart';
import 'package:fiveminutekanji/core/models/kanji_card.dart';
import 'package:fiveminutekanji/core/models/onboarding.dart';
import 'package:fiveminutekanji/core/models/placement.dart';
import 'package:fiveminutekanji/core/models/progress.dart';
import 'package:fiveminutekanji/core/models/review_duration.dart';
import 'package:fiveminutekanji/repositories/kanji_repository.dart';
import 'package:fiveminutekanji/repositories/progress_repository.dart';

KanjiCard testCard(
  String id, {
  String? keyword,
  String? character,
  String? disambiguation,
  JlptLevel jlptLevel = JlptLevel.none,
  int difficulty = 0,
  int frequency = 0,
  List<String> components = const [],
}) {
  return KanjiCard(
    id: id,
    character: character ?? id,
    meaning: keyword ?? id,
    keyword: keyword ?? id,
    disambiguation: disambiguation,
    mnemonic: 'mnemonic $id',
    components: components,
    strokeCount: 1,
    jlptLevel: jlptLevel,
    difficulty: difficulty,
    frequency: frequency,
  );
}

/// Puts a repository in the state of a user who is past the first-launch
/// placement test.
Future<void> completePlacementTest(ProgressRepository progress) {
  return progress.savePlacement(const PlacementProgress(completed: true));
}

/// Puts a repository in the state of a user who is past onboarding, which is
/// where tests that pump the app root start from.
Future<void> completeOnboarding(ProgressRepository progress) async {
  await completePlacementTest(progress);
  await progress.saveOnboarding(
    const OnboardingProgress(stage: OnboardingStage.completed),
  );
}

/// Drops a repository straight into the placement step of onboarding.
Future<void> startPlacementStep(ProgressRepository progress) {
  return progress.saveOnboarding(
    const OnboardingProgress(stage: OnboardingStage.placementInProgress),
  );
}

/// Every tap from the welcome screen to the first lesson, for someone new.
const newLearnerTaps = [
  'Get Started',
  ...aboutYouTaps,
  "I'm new",
  'Continue',
  'Continue',
  'Begin',
];

/// The two questions and the screen that answers the second.
const aboutYouTaps = [
  "I'm going to Japan",
  'Continue',
  'My reviews piled up',
  'Continue',
  'Continue',
];

class FakeKanjiRepository implements KanjiRepository {
  FakeKanjiRepository(this.cards);

  final List<KanjiCard> cards;

  @override
  Future<List<KanjiCard>> getAll() async => List.unmodifiable(cards);

  @override
  Future<KanjiCard?> getById(String id) async {
    for (final card in cards) {
      if (card.id == id) return card;
    }
    return null;
  }

  @override
  Future<Curriculum?> getCurriculum(String id) async => null;
}

class MemoryProgressRepository implements ProgressRepository {
  MemoryProgressRepository({
    Map<String, CardSchedule>? schedules,
    this.settings = const AppSettings(),
    this.dailyNewKanji = DailyNewKanjiProgress.empty,
    this.dailyReviewTime = DailyReviewTime.empty,
    this.dailySessionPlan = DailySessionPlan.empty,
    ReviewDurationModel? reviewDurations,
  }) : schedules = schedules ?? {},
       reviewDurations = reviewDurations ?? ReviewDurationModel.empty;

  final Map<String, CardSchedule> schedules;
  final List<ReviewHistoryEntry> history = [];
  StreakInfo streak = StreakInfo.empty;
  AppSettings settings;
  DailyNewKanjiProgress dailyNewKanji;
  DailyReviewTime dailyReviewTime;
  DailySessionPlan dailySessionPlan;
  ReviewDurationModel reviewDurations;
  PlacementProgress placement = PlacementProgress.empty;
  OnboardingProgress onboarding = OnboardingProgress.empty;
  bool shakeUndoHintSeen = false;

  @override
  DateTime? openSessionStudyDate;

  @override
  Future<Map<String, CardSchedule>> getSchedules() async =>
      Map.unmodifiable(schedules);

  @override
  Future<CardSchedule?> getSchedule(String cardId) async => schedules[cardId];

  @override
  Future<void> saveSchedule(CardSchedule schedule) async {
    await saveSchedules([schedule]);
  }

  @override
  Future<void> saveSchedules(Iterable<CardSchedule> next) async {
    for (final schedule in next) {
      schedules[schedule.cardId] = schedule;
    }
  }

  @override
  Future<void> deleteSchedule(String cardId) async {
    schedules.remove(cardId);
  }

  @override
  Future<List<ReviewHistoryEntry>> getHistory() async =>
      List.unmodifiable(history);

  @override
  Future<void> addHistory(ReviewHistoryEntry entry) async {
    history.add(entry);
  }

  @override
  Future<bool> removeLastHistory(ReviewHistoryEntry entry) async {
    if (history.isEmpty || !history.last.sameAs(entry)) return false;
    history.removeLast();
    return true;
  }

  @override
  Future<bool> hasSeenShakeUndoHint() async => shakeUndoHintSeen;

  @override
  Future<void> markShakeUndoHintSeen() async {
    shakeUndoHintSeen = true;
  }

  @override
  Future<StreakInfo> getStreak() async => streak;

  @override
  Future<void> saveStreak(StreakInfo next) async {
    streak = next;
  }

  @override
  Future<AppSettings> getSettings() async => settings;

  @override
  Future<void> saveSettings(AppSettings next) async {
    settings = next;
  }

  @override
  Future<DailyNewKanjiProgress> getDailyNewKanji() async => dailyNewKanji;

  @override
  Future<void> saveDailyNewKanji(DailyNewKanjiProgress next) async {
    dailyNewKanji = next;
  }

  @override
  Future<DailyReviewTime> getDailyReviewTime() async => dailyReviewTime;

  @override
  Future<void> saveDailyReviewTime(DailyReviewTime next) async {
    dailyReviewTime = next;
  }

  @override
  Future<ReviewDurationModel> getReviewDurationModel() async => reviewDurations;

  @override
  Future<void> saveReviewDurationModel(ReviewDurationModel model) async {
    reviewDurations = model;
  }

  @override
  Future<DailySessionPlan> getDailySessionPlan() async => dailySessionPlan;

  @override
  Future<void> saveDailySessionPlan(DailySessionPlan plan) async {
    dailySessionPlan = plan;
  }

  @override
  Future<PlacementProgress> getPlacement() async => placement;

  @override
  Future<void> savePlacement(PlacementProgress next) async {
    placement = next;
  }

  @override
  Future<OnboardingProgress> getOnboarding() async => onboarding;

  @override
  Future<void> saveOnboarding(OnboardingProgress next) async {
    onboarding = next;
  }

  @override
  Future<void> seedIfNeeded(List<String> cardIds, {DateTime? now}) async {
    final timestamp = now ?? DateTime.now();
    for (final id in cardIds) {
      schedules.putIfAbsent(id, () => CardSchedule.fresh(id, timestamp));
    }
  }
}
