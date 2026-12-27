import '../core/models/card_schedule.dart';
import '../core/models/daily_goal.dart';
import '../core/models/onboarding.dart';
import '../repositories/progress_repository.dart';
import 'auto_new_cards.dart';
import 'first_review_spread.dart';

/// Owns where the user is in the first-launch flow.
///
/// Reads and writes the app's existing progress store; the stage is the only
/// new state, and it never moves backwards.
class OnboardingService {
  OnboardingService({required this.progressRepository});

  final ProgressRepository progressRepository;

  Future<OnboardingProgress> progress() => progressRepository.getOnboarding();

  /// The stage to resume at, reconciled with what the rest of the app already
  /// knows.
  ///
  /// Installs that predate onboarding have no stage recorded, so a completed
  /// placement test or a single finished session is read as "already past it".
  /// A failure here sends the user to the normal app rather than trapping them
  /// in a flow we cannot persist.
  Future<OnboardingStage> resolveStage() async {
    try {
      final onboarding = await progressRepository.getOnboarding();
      if (onboarding.isComplete) return OnboardingStage.completed;

      final hasStudied =
          (await progressRepository.getStreak()).lastStudyDate != null;

      if (onboarding.stage == OnboardingStage.notStarted) {
        final placed = (await progressRepository.getPlacement()).completed;
        if (placed || hasStudied) {
          return _save(onboarding.atLeast(OnboardingStage.completed));
        }
        return OnboardingStage.notStarted;
      }

      // A session finished outside the onboarding flow still counts as the
      // first one: there is no second Day 1.
      if (hasStudied &&
          !onboarding.stage.isAtLeast(OnboardingStage.firstSessionCompleted)) {
        return _save(onboarding.atLeast(OnboardingStage.firstSessionCompleted));
      }

      return onboarding.stage;
    } catch (_) {
      return OnboardingStage.completed;
    }
  }

  Future<OnboardingStage> advanceTo(OnboardingStage stage) async {
    final onboarding = await progressRepository.getOnboarding();
    return _save(onboarding.atLeast(stage));
  }

  Future<void> saveReason(LearningReason reason) async {
    final onboarding = await progressRepository.getOnboarding();
    await progressRepository.saveOnboarding(
      onboarding.copyWith(reason: reason),
    );
  }

  Future<void> saveObstacle(StudyObstacle obstacle) async {
    final onboarding = await progressRepository.getOnboarding();
    await progressRepository.saveOnboarding(
      onboarding.copyWith(obstacle: obstacle),
    );
  }

  /// Kanji the learner arrived with. [known] includes what the placement test
  /// marked; [imported] is only what came from WaniKani or Anki. Zero when it
  /// cannot be read: it only shapes wording.
  Future<({int known, int imported})> startingKanji() async {
    try {
      final schedules = (await progressRepository.getSchedules()).values;
      return (
        known: schedules
            .where((schedule) => schedule.state != CardLearningState.newCard)
            .length,
        imported: schedules.where((schedule) => schedule.imported).length,
      );
    } catch (_) {
      return (known: 0, imported: 0);
    }
  }

  /// Records the time budget. New kanji are then chosen to fit it, and so are
  /// the first reviews of kanji the placement test already marked known.
  Future<void> selectDailyGoal(DailyGoal goal) async {
    final settings = await progressRepository.getSettings();
    await progressRepository.saveSettings(
      settings.copyWith(dailyStudyMinutes: goal.minutes, useAutoNewKanji: true),
    );
    try {
      await FirstReviewSpreadService(
        progressRepository: progressRepository,
      ).respread();
    } catch (_) {
      // The dates from the placement test still work, just less evenly.
    }
    await advanceTo(OnboardingStage.dailyGoalSelected);
  }

  /// New kanji a day someone starting out with [goal] would be given.
  int newKanjiPerDayFor(DailyGoal goal) =>
      const AutoNewCardPolicy().startingTarget(goal.minutes);

  Future<bool> hasSeenHint(OnboardingHint hint) async {
    try {
      return (await progressRepository.getOnboarding()).hasSeen(hint);
    } catch (_) {
      return true;
    }
  }

  Future<void> markHintSeen(OnboardingHint hint) => markHintsSeen([hint]);

  /// Stored in one write: two hints marked separately can overwrite each
  /// other, since the whole record is saved at once.
  Future<void> markHintsSeen(Iterable<OnboardingHint> hints) async {
    try {
      final onboarding = await progressRepository.getOnboarding();
      var next = onboarding;
      for (final hint in hints) {
        next = next.withHintSeen(hint);
      }
      if (next.seenHints.length == onboarding.seenHints.length) return;
      await progressRepository.saveOnboarding(next);
    } catch (_) {
      // A hint that cannot be remembered is not worth an error.
    }
  }

  Future<OnboardingStage> _save(OnboardingProgress next) async {
    await progressRepository.saveOnboarding(next);
    return next.stage;
  }
}
