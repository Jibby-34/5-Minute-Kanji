import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fiveminutekanji/app.dart';
import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/progress.dart';
import 'package:fiveminutekanji/core/theme/app_theme.dart';
import 'package:fiveminutekanji/data/shared_prefs_progress_repository.dart';
import 'package:fiveminutekanji/features/settings/settings_screen.dart';
import 'package:fiveminutekanji/repositories/progress_repository.dart';
import 'package:fiveminutekanji/services/analytics/analytics_service.dart';
import 'package:fiveminutekanji/services/analytics/handled_errors.dart';
import 'package:fiveminutekanji/services/curriculum/apple_renewal_state.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_entitlement.dart';
import 'package:fiveminutekanji/services/reminder_scheduler.dart';
import 'package:fiveminutekanji/startup.dart';

import 'support/fakes.dart';

const _key = 'progress_v1';
const _aside = SharedPrefsProgressRepository.unreadableStorageKey;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 26, 9);
  late List<String> reports;

  setUp(() {
    reports = [];
    HandledErrors.sink = (where, type, _) => reports.add('$where $type');
  });
  tearDown(() => HandledErrors.sink = null);

  Future<SharedPreferences> prefsWith(Map<String, Object> values) {
    SharedPreferences.setMockInitialValues(values);
    return SharedPreferences.getInstance();
  }

  group('unreadable progress', () {
    test('is set aside before a new save replaces it', () async {
      const broken = '{"schedules": {"a": ';
      final prefs = await prefsWith({_key: broken});
      await SharedPrefsProgressRepository(prefs).seedIfNeeded(['a'], now: now);

      expect(prefs.getString(_aside), broken);
      expect(prefs.getString(_key), isNot(broken));
      expect(reports, ['read_progress FormatException']);
    });

    test('a bad setting does not take the schedules with it', () async {
      final studied = CardSchedule.fresh('a', now).copyWith(reviewCount: 7);
      final raw = jsonEncode({
        'schedules': {'a': studied.toJson()},
        'settings': {'offerExtraPractice': 'yes'},
        'shakeUndoHintSeen': 3,
      });
      final prefs = await prefsWith({_key: raw});
      final progress = SharedPrefsProgressRepository(prefs);

      expect((await progress.getSchedule('a'))!.reviewCount, 7);
      expect((await progress.getSettings()).offerExtraPractice, isTrue);
      expect(prefs.getString(_aside), raw);
      expect(reports, hasLength(1));
    });

    test('a dropped schedule keeps the original text', () async {
      final raw = jsonEncode({
        'schedules': {
          'a': {'cardId': 'a', 'dueAt': 'never'},
        },
      });
      final prefs = await prefsWith({_key: raw});
      await SharedPrefsProgressRepository(prefs).getSchedules();
      expect(prefs.getString(_aside), raw);
    });

    test('a longer earlier copy is not replaced', () async {
      final prefs = await prefsWith({_key: '{', _aside: '{"longer": '});
      await SharedPrefsProgressRepository(prefs).getSchedules();
      expect(prefs.getString(_aside), '{"longer": ');
    });

    test('nothing is overwritten when the copy cannot be stored', () async {
      final prefs = _FullPreferences({_key: '{'});
      final progress = SharedPrefsProgressRepository(prefs);

      await expectLater(progress.seedIfNeeded(['a']), throwsStateError);
      expect(prefs.values, {_key: '{'});

      prefs.full = false;
      await progress.seedIfNeeded(['a']);
      expect(prefs.values[_aside], '{');
    });

    test('healthy progress is not copied or reported', () async {
      final prefs = await prefsWith({});
      await SharedPrefsProgressRepository(prefs).seedIfNeeded(['a'], now: now);
      await SharedPrefsProgressRepository(prefs).getSchedules();
      expect(prefs.getString(_aside), isNull);
      expect(reports, isEmpty);
    });
  });

  testWidgets('a storage failure at launch offers a retry', (tester) async {
    var attempts = 0;
    final root = ValueNotifier<Widget>(const SizedBox());
    addTearDown(root.dispose);
    await tester.pumpWidget(
      ValueListenableBuilder(
        valueListenable: root,
        builder: (_, app, _) => app,
      ),
    );
    await launchApp(() async {
      attempts++;
      if (attempts < 3) throw StateError('disk full');
      return const MaterialApp(home: Text('Started'));
    }, show: (app) => root.value = app);
    await tester.pumpAndSettle();
    expect(find.text("Your progress couldn't be opened"), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Try again'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Started'), findsOneWidget);
    expect(reports, ['startup StateError', 'startup StateError']);
  });

  testWidgets('Home says when today could not be loaded', (tester) async {
    final progress = _FlakyProgress();
    await completeOnboarding(progress);
    progress.failing = true;
    await tester.pumpWidget(
      FiveMinuteKanjiApp(
        kanjiRepository: FakeKanjiRepository([testCard('a')]),
        progressRepository: progress,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text("Today's plan couldn't be loaded"), findsOneWidget);
    expect(find.byTooltip('Settings'), findsOneWidget);
    expect(reports, contains('home_load StateError'));

    progress.failing = false;
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.text("Today's plan couldn't be loaded"), findsNothing);
    expect(find.text('Start Review'), findsOneWidget);
  });

  group('expired App Store subscription', () {
    MonthlySubscriptionState stateFor(AppleRenewalState? renewal) {
      return appleMonthlyState(
        now: now,
        expiresAt: now.subtract(const Duration(days: 2)),
        renewalState: renewal,
      ).state;
    }

    test('keeps access while Apple retries the payment', () {
      expect(
        stateFor(AppleRenewalState.inBillingRetryPeriod),
        MonthlySubscriptionState.billingRetry,
      );
      expect(
        stateFor(AppleRenewalState.inGracePeriod),
        MonthlySubscriptionState.gracePeriod,
      );
      expect(
        stateFor(AppleRenewalState.subscribed),
        MonthlySubscriptionState.gracePeriod,
      );
    });

    test('is locked once Apple gives up', () {
      for (final state in [
        AppleRenewalState.expired,
        AppleRenewalState.revoked,
        null,
      ]) {
        expect(stateFor(state), MonthlySubscriptionState.expired);
      }
    });

    test('reads the native answer, and null when there is none', () async {
      const channel = MethodChannel('fiveminutekanji/subscription');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      expect(await readAppleRenewalState('monthly'), isNull);
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.arguments, 'monthly');
        return 'inBillingRetryPeriod';
      });
      expect(
        await readAppleRenewalState('monthly'),
        AppleRenewalState.inBillingRetryPeriod,
      );
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: 'storekit'),
      );
      expect(await readAppleRenewalState('monthly'), isNull);
    });
  });

  group('sharing usage data', () {
    test('off stops events and collection, and is saved', () async {
      final client = _Client();
      final saved = <bool>[];
      final analytics = AnalyticsService(
        client: client,
        saveSharingEnabled: (enabled) async {
          saved.add(enabled);
          return true;
        },
      );
      expect(await analytics.setSharingEnabled(false), isTrue);
      analytics.onboardingStarted();
      expect(client.events, isEmpty);

      expect(await analytics.setSharingEnabled(true), isTrue);
      analytics.onboardingStarted();
      expect(client.events, ['onboarding_started']);
      expect(saved, [false, true]);
      expect(client.collection, [false, true]);
    });

    test('quick taps are applied in order', () async {
      final client = _Client();
      final analytics = AnalyticsService(client: client);
      final first = analytics.setSharingEnabled(true);
      final second = analytics.setSharingEnabled(false);
      await Future.wait([first, second]);
      expect(client.collection, [true, false]);
      expect(analytics.sharingEnabled, isFalse);
    });

    test('events stop even when the choice cannot be saved', () async {
      final client = _Client();
      final analytics = AnalyticsService(
        client: client,
        saveSharingEnabled: (_) async => false,
      );
      expect(await analytics.setSharingEnabled(false), isFalse);
      analytics.onboardingStarted();
      expect(client.events, isEmpty);
    });

    testWidgets('can be switched off in Settings', (tester) async {
      final analytics = AnalyticsService(client: _Client());
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<ProgressRepository>.value(
              value: MemoryProgressRepository(),
            ),
            Provider<ReminderScheduler?>.value(value: null),
            Provider<AnalyticsService>.value(value: analytics),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final toggle = find.byKey(const Key('share-usage-data'));
      await tester.ensureVisible(toggle);
      expect(tester.widget<Switch>(toggle).value, isTrue);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(toggle).value, isFalse);
      expect(analytics.sharingEnabled, isFalse);
    });
  });
}

class _Client extends AnalyticsClient {
  final events = <String>[];
  final collection = <bool>[];

  @override
  Future<void> logEvent(String name, Map<String, Object> parameters) async {
    events.add(name);
  }

  @override
  Future<void> setCollectionEnabled(bool enabled) async {
    collection.add(enabled);
  }
}

class _FlakyProgress extends MemoryProgressRepository {
  bool failing = false;

  @override
  Future<StreakInfo> getStreak() {
    if (failing) throw StateError('storage');
    return super.getStreak();
  }
}

/// Preferences whose writes fail while [full].
class _FullPreferences implements SharedPreferences {
  _FullPreferences(this.values);

  final Map<String, String> values;
  bool full = true;

  @override
  String? getString(String key) => values[key];

  @override
  Future<bool> setString(String key, String value) async {
    if (full) return false;
    values[key] = value;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
