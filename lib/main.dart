import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/licenses/third_party_licenses.dart';
import 'core/navigation/app_navigator.dart';
import 'data/hardcoded_kanji_repository.dart';
import 'data/shared_prefs_curriculum_repository.dart';
import 'data/shared_prefs_progress_repository.dart';
import 'services/analytics/analytics_service.dart';
import 'services/analytics/firebase_startup.dart';
import 'services/curriculum/curriculum_access.dart';
import 'services/curriculum/curriculum_analytics.dart';
import 'services/curriculum/store_curriculum_billing.dart';
import 'services/daily_workload.dart';
import 'services/experiments/experiments.dart';
import 'services/experiments/remote_config_source.dart';
import 'services/local_notification_gateway.dart';
import 'services/reminder_scheduler.dart';
import 'startup.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  // Every font is bundled in assets/fonts/, so nothing is fetched at runtime.
  GoogleFonts.config.allowRuntimeFetching = false;
  registerThirdPartyLicenses();

  await launchApp(_buildApp);
}

/// Reads saved progress and wires the app together. Throws when storage fails.
Future<Widget> _buildApp() async {
  const kanjiRepository = HardcodedKanjiRepository();
  final prefsFuture = SharedPreferences.getInstance();
  final firebaseReady = FirebaseStartup.initialize();
  final prefs = await prefsFuture;
  if (await firebaseReady) FirebaseStartup.installCrashHandlers();
  final client = FirebaseStartup.isReady
      ? FirebaseAnalyticsClient()
      : const NoopAnalyticsClient();
  final sharingEnabled =
      prefs.getBool(AnalyticsService.sharingEnabledKey) ?? true;
  if (!sharingEnabled) {
    // Firebase remembers this itself. Asking again covers an attempt that
    // failed after the choice was saved, and a restored backup.
    unawaited(client.setCollectionEnabled(false).catchError((Object _) {}));
  }
  final analytics = AnalyticsService(
    client: client,
    sharingEnabled: sharingEnabled,
    saveSharingEnabled: (enabled) =>
        prefs.setBool(AnalyticsService.sharingEnabledKey, enabled),
    reportedTransactionIds:
        prefs.getStringList(AnalyticsService.reportedTransactionIdsKey) ??
        const [],
    onReportedTransactionIdsChanged: (ids) {
      unawaited(
        prefs.setStringList(AnalyticsService.reportedTransactionIdsKey, ids),
      );
    },
  );
  final experiments = Experiments(
    source: FirebaseStartup.isReady ? RemoteConfigSource() : null,
    analytics: analytics,
    stored: prefs.getString(Experiments.storageKey),
    save: (json) => unawaited(prefs.setString(Experiments.storageKey, json)),
  );
  // Not awaited: a slow network must not hold up the first screen.
  unawaited(experiments.start());
  final progressRepository = SharedPrefsProgressRepository(prefs);
  final curriculumAccess = CurriculumAccess(
    progressRepository: progressRepository,
    repository: SharedPrefsCurriculumRepository(prefs),
    billing: StoreCurriculumBilling(),
    analytics: CurriculumAnalytics(events: analytics),
  );

  try {
    final cards = await kanjiRepository.getAll();
    await progressRepository.seedIfNeeded(
      cards.map((card) => card.id).toList(),
    );
    await curriculumAccess.load();
  } catch (_) {
    // A retry builds its own; this one must stop listening to the store.
    curriculumAccess.dispose();
    rethrow;
  }

  // The notification plugin initialises lazily on first use, so startup is not
  // held up by it. Home's first load schedules the reminder.
  final reminderScheduler = ReminderScheduler(
    gateway: LocalNotificationGateway(onReminderTapped: AppNavigator.openHome),
    progressRepository: progressRepository,
    workloadService: DailyWorkloadService(
      kanjiRepository: kanjiRepository,
      progressRepository: progressRepository,
      curriculumAccess: curriculumAccess,
      analytics: analytics,
    ),
  );

  return FiveMinuteKanjiApp(
    kanjiRepository: kanjiRepository,
    progressRepository: progressRepository,
    reminderScheduler: reminderScheduler,
    curriculumAccess: curriculumAccess,
    analytics: analytics,
    experiments: experiments,
  );
}
