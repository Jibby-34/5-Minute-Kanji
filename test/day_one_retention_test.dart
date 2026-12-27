import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:fiveminutekanji/app.dart';
import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/daily_session_plan.dart';
import 'package:fiveminutekanji/core/models/notification_settings.dart';
import 'package:fiveminutekanji/core/models/progress.dart';
import 'package:fiveminutekanji/features/home/home_screen.dart';
import 'package:fiveminutekanji/features/settings/settings_controller.dart';
import 'package:fiveminutekanji/services/analytics/analytics_service.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_access.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_billing.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_repository.dart';
import 'package:fiveminutekanji/services/daily_workload.dart';
import 'package:fiveminutekanji/services/notification_gateway.dart';
import 'package:fiveminutekanji/services/reminder_scheduler.dart';

import 'support/fake_notifications.dart';
import 'support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  final cards = [for (var i = 10; i < 30; i++) testCard('c$i')];

  group('extra new kanji', () {
    final now = DateTime(2026, 9, 21, 9);

    /// A day whose [learned] new kanji are done, with nothing else due.
    Future<DailyWorkload> finishedDay({
      int learned = 3,
      int perDay = 3,
      int studyDays = 1,
      CurriculumAccess? access,
    }) async {
      final progress = MemoryProgressRepository(
        settings: AppSettings(newKanjiPerDay: perDay),
      );
      progress.streak = StreakInfo(
        current: studyDays,
        lastStudyDate: DateTime(2026, 9, 21),
        studyDays: studyDays,
      );
      final service = DailyWorkloadService(
        kanjiRepository: FakeKanjiRepository(cards),
        progressRepository: progress,
        curriculumAccess: access,
      );
      // Saves today's plan, then finishes it.
      await service.read(now: now);
      for (final card in cards.take(learned)) {
        progress.schedules[card.id] = CardSchedule(
          cardId: card.id,
          state: CardLearningState.review,
          reviewCount: 1,
          correctCount: 1,
          incorrectCount: 0,
          dueAt: now.add(const Duration(days: 1)),
          interval: const Duration(days: 1),
          ease: 2.5,
          lastReviewedAt: now,
        );
      }
      progress.dailyNewKanji = DailyNewKanjiProgress(
        date: DateTime(2026, 9, 21),
        count: learned,
      );
      final DailySessionPlan plan = progress.dailySessionPlan;
      progress.dailySessionPlan = plan.copyWith(completed: true);
      return service.read(now: now);
    }

    Future<CurriculumAccess> trial(int studied) async {
      final access = CurriculumAccess(
        progressRepository: MemoryProgressRepository(),
        repository: MemoryCurriculumRepository(
          record: CurriculumRecord(
            backfillCompleted: true,
            studiedIds: {for (var i = 0; i < studied; i++) 'old$i'},
          ),
        ),
        billing: const UnavailableCurriculumBilling(),
      );
      await access.ensureLoaded();
      return access;
    }

    test('two more are offered once the day is done', () async {
      final day = await finishedDay();

      expect(day.recommendedComplete, isTrue);
      expect(day.extraNewCards, hasLength(2));
      expect(day.tomorrowReviews, 3);
      expect(day.tomorrowNew, 3);
    });

    test('the offer stops after four extras', () async {
      expect((await finishedDay(learned: 5)).extraNewCards, hasLength(2));
      expect((await finishedDay(learned: 6)).extraNewCards, hasLength(1));
      expect((await finishedDay(learned: 7)).extraNewCards, isEmpty);
    });

    test('the offer ends after the first three study days', () async {
      expect((await finishedDay(studyDays: 3)).extraNewCards, hasLength(2));
      final later = await finishedDay(studyDays: 4);
      expect(later.extraNewCards, isEmpty);
      // The preview of tomorrow stays.
      expect(later.tomorrowReviews, 3);
      expect(later.tomorrowNew, 3);
    });

    test('someone who turned new kanji off is not offered any', () async {
      expect((await finishedDay(learned: 0, perDay: 0)).extraNewCards, isEmpty);
    });

    test('the free limit caps the offer and the preview', () async {
      final nearly = await finishedDay(access: await trial(39));
      expect(nearly.extraNewCards, hasLength(1));
      expect(nearly.tomorrowNew, 1);

      final used = await finishedDay(access: await trial(40));
      expect(used.extraNewCards, isEmpty);
      expect(used.tomorrowNew, 0);
    });
  });

  test('tomorrow bubbles name only what is coming', () {
    expect(tomorrowItems(reviews: 0, newKanji: 0), isEmpty);
    expect(tomorrowItems(reviews: 1, newKanji: 0), [(1, 'review')]);
    expect(tomorrowItems(reviews: 3, newKanji: 2), [
      (3, 'reviews'),
      (2, 'new kanji'),
    ]);
  });

  group('reminder question', () {
    test(
      'a put-off question survives storage, and Settings clears it',
      () async {
        const asked = NotificationSettings(askAgainFromDay: 2);
        expect(NotificationSettings.fromJson(asked.toJson()), asked);

        final progress = MemoryProgressRepository(
          settings: const AppSettings(notifications: asked),
        );
        final controller = SettingsController(progressRepository: progress);
        await controller.load();
        await controller.setDailyReminderEnabled(false);

        expect(progress.settings.notifications.askAgainFromDay, 0);
      },
    );
  });

  Future<void> answerUntilDone(WidgetTester tester) async {
    for (var step = 0; step < 80; step++) {
      if (find.text("You're done for today!").evaluate().isNotEmpty) return;
      final next = [
        for (final label in const [
          'Practice Writing',
          'Done',
          'Submit',
          'Got it',
          'Good',
        ])
          if (find.text(label).evaluate().isNotEmpty) label,
      ];
      if (next.isEmpty) return;
      await tester.tap(find.text(next.first));
      await tester.pumpAndSettle();
    }
    fail('the session never finished');
  }

  Future<void> pumpApp(
    WidgetTester tester,
    MemoryProgressRepository progress,
    FakeNotificationGateway gateway,
    AnalyticsClient client,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final kanji = FakeKanjiRepository(cards);
    await tester.pumpWidget(
      FiveMinuteKanjiApp(
        kanjiRepository: kanji,
        progressRepository: progress,
        analytics: AnalyticsService(client: client),
        reminderScheduler: ReminderScheduler(
          gateway: gateway,
          progressRepository: progress,
          workloadService: DailyWorkloadService(
            kanjiRepository: kanji,
            progressRepository: progress,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a new learner: straight to the goal, then more to learn', (
    tester,
  ) async {
    final progress = MemoryProgressRepository();
    final gateway = FakeNotificationGateway(
      permissionStatus: NotificationPermission.notDetermined,
    );
    final client = _RecordingClient();
    await pumpApp(tester, progress, gateway, client);

    for (final label in newLearnerTaps) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    await answerUntilDone(tester);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maybe Later'));
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Tomorrow'), findsOneWidget);
    expect(find.text('Nice work!'), findsNothing);
    expect(find.textContaining('free kanji learned'), findsNothing);
    expect(find.text('Free kanji'), findsOneWidget);
    expect(progress.settings.notifications.askAgainFromDay, 2);

    await tester.tap(find.text('Learn 2 More'));
    await tester.pumpAndSettle();
    expect(find.text('2 remaining'), findsNothing);
    await answerUntilDone(tester);

    expect(progress.dailyNewKanji.count, 4);
    expect(
      client.names.where((name) => !name.startsWith('kanji_')),
      containsAllInOrder([
        'onboarding_started',
        'onboarding_level_selected',
        'onboarding_goal_selected',
        'first_lesson_started',
        'first_lesson_completed',
        'reminder_prompt_shown',
        'reminder_prompt_answered',
        'onboarding_completed',
        'extra_kanji_started',
      ]),
    );
    expect(tester.takeException(), isNull);
  });

  Future<void> studyOnce(
    WidgetTester tester,
    MemoryProgressRepository progress,
    FakeNotificationGateway gateway,
  ) async {
    await completeOnboarding(progress);
    await pumpApp(tester, progress, gateway, _RecordingClient());
    await tester.tap(find.text('Start Review'));
    await tester.pumpAndSettle();
    await answerUntilDone(tester);
    // The question waits for Home, so it never covers the summary.
    expect(find.text("You're done for today!"), findsOneWidget);
    expect(find.text('Want a daily reminder?'), findsNothing);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
  }

  MemoryProgressRepository putOff({required int daysStudied}) {
    return MemoryProgressRepository(
        settings: const AppSettings(
          notifications: NotificationSettings(
            dailyReminderEnabled: false,
            askAgainFromDay: 2,
          ),
        ),
      )
      ..streak = StreakInfo(
        current: daysStudied,
        studyDays: daysStudied,
        lastStudyDate: DateTime(2020),
      );
  }

  testWidgets('a put-off question returns once on the second study day', (
    tester,
  ) async {
    final progress = putOff(daysStudied: 1);
    final gateway = FakeNotificationGateway(
      permissionStatus: NotificationPermission.notDetermined,
      permissionOnRequest: NotificationPermission.granted,
    );
    await studyOnce(tester, progress, gateway);

    expect(find.text('Want a daily reminder?'), findsOneWidget);
    await tester.tap(find.text('Remind Me'));
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(progress.settings.notifications.dailyReminderEnabled, isTrue);
    expect(progress.settings.notifications.askAgainFromDay, 0);
    expect(gateway.scheduled, isNotEmpty);
  });

  testWidgets('it does not return on the day it was put off', (tester) async {
    final progress = putOff(daysStudied: 0);
    await studyOnce(tester, progress, FakeNotificationGateway());

    expect(find.text('Want a daily reminder?'), findsNothing);
  });
}

class _RecordingClient extends AnalyticsClient {
  final names = <String>[];

  @override
  Future<void> logEvent(String name, Map<String, Object> parameters) async {
    names.add(name);
  }
}
