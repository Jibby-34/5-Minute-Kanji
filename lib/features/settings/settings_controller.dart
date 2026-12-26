import 'package:flutter/foundation.dart';

import '../../core/models/daily_goal.dart';
import '../../core/models/daily_session_plan.dart';
import '../../core/models/notification_settings.dart';
import '../../core/models/progress.dart';
import '../../core/models/start_of_day.dart';
import '../../core/models/study_day_type.dart';
import '../../core/utils/clock.dart';
import '../../repositories/progress_repository.dart';
import '../../services/analytics/analytics_service.dart';
import '../../services/daily_workload_estimator.dart';
import '../../services/first_review_spread.dart';
import '../../services/notification_gateway.dart';
import '../../services/reminder_scheduler.dart';

class SettingsController extends ChangeNotifier {
  SettingsController({
    required this.progressRepository,
    this.reminderScheduler,
    this.estimator = const DailyWorkloadEstimator(),
    AnalyticsService? analytics,
    Clock? clock,
  }) : analytics = analytics ?? AnalyticsService(),
       clock = clock ?? DateTime.now;

  final ProgressRepository progressRepository;

  /// Absent in tests and on platforms without notifications.
  final ReminderScheduler? reminderScheduler;
  final DailyWorkloadEstimator estimator;
  final AnalyticsService analytics;
  final Clock clock;

  bool loading = true;
  bool replanning = false;

  /// True after today's saved queue has been cleared in this visit.
  bool replanDone = false;
  AppSettings settings = const AppSettings();
  DailyWorkloadEstimate estimate = const DailyWorkloadEstimate(
    minMinutes: 0,
    maxMinutes: 0,
  );
  NotificationPermission notificationPermission =
      NotificationPermission.granted;

  /// Whether the OS prompt has already been shown this session. Once it has,
  /// the only way back is system settings.
  bool permissionRequested = false;

  int get newKanjiPerDay => settings.newKanjiPerDay;

  /// The app chooses how many new kanji each day brings.
  bool get autoNewKanji => settings.autoNewKanji;

  /// New kanji the app chose for today. Null until today has been planned.
  int? autoNewKanjiToday;

  int get dailyStudyMinutes => settings.dailyStudyMinutes;
  bool get offerExtraPractice => settings.offerExtraPractice;

  StartOfDay get startOfDay => settings.startOfDay;

  NotificationSettings get notifications => settings.notifications;

  bool get dailyReminderEnabled => notifications.dailyReminderEnabled;

  ReminderTime get reminderTime => notifications.reminderTime;

  /// True when reminders are on but the OS will not deliver them.
  bool get remindersBlockedBySystem =>
      dailyReminderEnabled &&
      notificationPermission != NotificationPermission.granted;

  /// Whether the block can still be cleared with an in-app prompt. Once the OS
  /// has been asked, only system settings can turn notifications back on.
  bool get canRequestPermission =>
      !permissionRequested &&
      notificationPermission != NotificationPermission.granted;

  Future<void> load() async {
    loading = true;
    notifyListeners();

    try {
      settings = await progressRepository.getSettings();
      _refreshEstimate();
      await _refreshAutoNewKanjiToday();
    } catch (_) {
      settings = const AppSettings();
      _refreshEstimate();
    }

    await _refreshPermission();

    loading = false;
    notifyListeners();
  }

  Future<void> setNewKanjiPerDay(int value) async {
    final clamped = AppSettings.clampNewKanjiPerDay(value);
    if (clamped == settings.customNewKanjiPerDay && !loading) {
      _refreshEstimate();
      notifyListeners();
      return;
    }

    settings = settings.copyWith(newKanjiPerDay: clamped);
    _refreshEstimate();
    notifyListeners();
    await progressRepository.saveSettings(settings);
    await reminderScheduler?.reschedule();
  }

  /// Turning automatic off fixes the count where it stands today, so the
  /// switch by itself changes as little as possible.
  Future<void> setAutoNewKanji(bool value) async {
    if (value == autoNewKanji && !loading) return;
    if (!value) {
      final today = autoNewKanjiToday ?? 0;
      await setNewKanjiPerDay(
        today > 0 ? today : DailyGoal.newKanjiFor(settings.dailyStudyMinutes),
      );
      return;
    }
    settings = settings.copyWith(useAutoNewKanji: true);
    autoNewKanjiToday = null;
    _refreshEstimate();
    notifyListeners();
    await progressRepository.saveSettings(settings);
    await _replanned();
  }

  Future<void> setDailyStudyMinutes(int value) async {
    final clamped = AppSettings.clampDailyStudyMinutes(value);
    if (clamped == settings.dailyStudyMinutes && !loading) return;

    // A new study time brings its own suggested count to a fixed setting.
    settings = settings.copyWith(
      dailyStudyMinutes: clamped,
      newKanjiPerDay: autoNewKanji ? null : DailyGoal.newKanjiFor(clamped),
    );
    autoNewKanjiToday = null;
    _refreshEstimate();
    notifyListeners();
    await progressRepository.saveSettings(settings);
    analytics.dailyGoalChanged(dailyGoalMinutes: clamped);
    await FirstReviewSpreadService(
      progressRepository: progressRepository,
      clock: clock,
    ).respread();
    await _replanned();
  }

  Future<void> setOfferExtraPractice(bool value) async {
    if (value == settings.offerExtraPractice && !loading) return;

    settings = settings.copyWith(offerExtraPractice: value);
    notifyListeners();
    await progressRepository.saveSettings(settings);
  }

  bool get shareUsageData => analytics.sharingEnabled;

  /// True when the last change to [shareUsageData] could not be completed.
  bool shareUsageDataFailed = false;

  Future<void> setShareUsageData(bool value) async {
    final change = analytics.setSharingEnabled(value);
    notifyListeners();
    shareUsageDataFailed = !await change;
    if (hasListeners) notifyListeners();
  }

  Future<void> setStartOfDay(StartOfDay value) async {
    final next = StartOfDay.normalize(hour: value.hour, minute: value.minute);
    if (next == settings.startOfDay && !loading) return;

    settings = settings.copyWith(startOfDay: next);
    notifyListeners();
    await progressRepository.saveSettings(settings);
    // The reminder is pinned to a study day, which just moved.
    await reminderScheduler?.reschedule();
  }

  /// Answers the reminder question with "Remind Me".
  Future<void> acceptReminderPrompt() async {
    if (!dailyReminderEnabled) {
      await setDailyReminderEnabled(true);
      return;
    }
    // Not a settings change, so it is stored without reporting one.
    settings = settings.copyWith(
      notifications: notifications.copyWith(askAgainFromDay: 0),
    );
    await progressRepository.saveSettings(settings);
    // Reminders are on by default, so the OS prompt is the only thing missing.
    if (notificationPermission != NotificationPermission.granted) {
      await requestPermission();
    }
  }

  /// Answers the reminder question with "Maybe Later". Leaves
  /// [NotificationSettings.askAgainFromDay] as whoever asked set it.
  Future<void> declineReminderPrompt() {
    return _saveNotifications(
      notifications.copyWith(dailyReminderEnabled: false),
    );
  }

  Future<void> setDailyReminderEnabled(bool value) async {
    if (value == dailyReminderEnabled && !loading) return;

    await _saveNotifications(
      notifications.copyWith(dailyReminderEnabled: value, askAgainFromDay: 0),
    );

    // The permission prompt belongs here: the user has just asked for
    // reminders, and nowhere else in the app interrupts them for it.
    if (value && notificationPermission != NotificationPermission.granted) {
      await requestPermission();
    }
  }

  Future<void> setReminderTime(ReminderTime value) async {
    final next = ReminderTime.normalize(hour: value.hour, minute: value.minute);
    if (next == reminderTime && !loading) return;

    await _saveNotifications(notifications.copyWith(reminderTime: next));
  }

  Future<void> requestPermission() async {
    final scheduler = reminderScheduler;
    if (scheduler == null) return;

    permissionRequested = true;
    notificationPermission = await scheduler.requestPermission();
    notifyListeners();
  }

  Future<void> openSystemNotificationSettings() async {
    await reminderScheduler?.openSystemSettings();
  }

  /// Picks up a permission change made in system settings while the app was in
  /// the background.
  /// Drops today's frozen queue. The next workload read chooses the cards again.
  ///
  /// Learned schedules are left alone. This is for an app update or a change
  /// in the kanji data, which do not otherwise rebuild the day's plan.
  Future<void> replanToday() async {
    if (replanning) return;
    replanning = true;
    notifyListeners();
    try {
      await progressRepository.saveDailySessionPlan(DailySessionPlan.empty);
      await reminderScheduler?.reschedule();
      replanDone = true;
    } catch (_) {
      replanDone = false;
    } finally {
      replanning = false;
      notifyListeners();
    }
  }

  Future<void> refreshPermission() async {
    await _refreshPermission();
    notifyListeners();
    await reminderScheduler?.reschedule();
  }

  Future<void> _saveNotifications(NotificationSettings next) async {
    settings = settings.copyWith(notifications: next);
    notifyListeners();
    await progressRepository.saveSettings(settings);
    analytics.reminderSettingsChanged(
      enabled: next.dailyReminderEnabled,
      reminderHour: next.reminderTime.hour,
      reminderMinute: next.reminderTime.minute,
    );
    await reminderScheduler?.reschedule();
  }

  Future<void> _refreshPermission() async {
    final scheduler = reminderScheduler;
    if (scheduler == null) return;
    try {
      notificationPermission = await scheduler.permission();
    } catch (_) {
      notificationPermission = NotificationPermission.granted;
    }
  }

  /// Rescheduling reads the workload, which can rebuild today's plan with the
  /// new settings.
  Future<void> _replanned() async {
    await reminderScheduler?.reschedule();
    await _refreshAutoNewKanjiToday();
    notifyListeners();
  }

  Future<void> _refreshAutoNewKanjiToday() async {
    final plan = await progressRepository.getDailySessionPlan();
    final current = plan.matches(
      studyDate: startOfDay.studyDate(clock()),
      budgetMinutes: settings.dailyStudyMinutes,
      newKanjiPerDay: AppSettings.autoNewKanjiPlanKey,
      startOfDay: startOfDay,
      curriculumMode: settings.curriculumMode,
      allowsNewKanji: plan.allowsNewKanji,
    );
    autoNewKanjiToday = !current
        ? null
        : plan.dayType == StudyDayType.reinforcement
        ? 0
        : plan.newCardTarget;
  }

  void _refreshEstimate() {
    estimate = estimator.estimate(
      newKanjiPerDay: settings.newKanjiPerDay,
      averageSecondsPerCard: settings.averageSecondsPerCard,
    );
  }
}
