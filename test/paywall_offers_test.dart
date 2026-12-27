import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fiveminutekanji/app.dart';
import 'package:fiveminutekanji/core/models/notification_settings.dart';
import 'package:fiveminutekanji/core/models/progress.dart';
import 'package:fiveminutekanji/data/hardcoded_kanji_data.dart';
import 'package:fiveminutekanji/data/shared_prefs_curriculum_repository.dart';
import 'package:fiveminutekanji/features/home/home_screen.dart';
import 'package:fiveminutekanji/features/purchase/unlock_curriculum_screen.dart';
import 'package:fiveminutekanji/services/analytics/analytics_service.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_access.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_analytics.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_billing.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_entitlement.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_products.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_repository.dart';
import 'package:fiveminutekanji/services/daily_workload.dart';
import 'package:fiveminutekanji/services/experiments/experiments.dart';
import 'package:fiveminutekanji/services/notification_gateway.dart';
import 'package:fiveminutekanji/services/reminder_scheduler.dart';

import 'support/fake_notifications.dart';
import 'support/fakes.dart';

const _limitTitle = "You've learned your first 40 kanji";

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  final cards = [for (var i = 10; i < 30; i++) testCard('c$i')];

  Future<_Harness> pumpApp(
    WidgetTester tester, {
    int studied = 0,
    bool unlocked = false,
    bool store = true,
    bool onboarded = true,
    MemoryProgressRepository? progress,
    CurriculumCatalog catalog = _lifetimeOnly,
    Map<String, String> experiments = const {},
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final saved = progress ?? MemoryProgressRepository();
    if (onboarded) await completeOnboarding(saved);
    final client = _RecordingClient();
    final analytics = AnalyticsService(client: client);
    final billing = _Billing(open: store, catalog: catalog);
    final tests = Experiments(
      source: _Source(experiments),
      analytics: analytics,
    );
    await tests.start();
    final access = CurriculumAccess(
      progressRepository: saved,
      repository: MemoryCurriculumRepository(
        record: CurriculumRecord(
          backfillCompleted: true,
          unlocked: unlocked,
          studiedIds: {for (var i = 0; i < studied; i++) 'old$i'},
        ),
      ),
      billing: billing,
      analytics: CurriculumAnalytics(events: analytics),
    );
    await access.ensureLoaded();
    final kanji = FakeKanjiRepository(cards);
    await tester.pumpWidget(
      FiveMinuteKanjiApp(
        kanjiRepository: kanji,
        progressRepository: saved,
        analytics: analytics,
        curriculumAccess: access,
        experiments: tests,
        reminderScheduler: ReminderScheduler(
          gateway: FakeNotificationGateway(
            permissionStatus: NotificationPermission.notDetermined,
          ),
          progressRepository: saved,
          workloadService: DailyWorkloadService(
            kanjiRepository: kanji,
            progressRepository: saved,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return _Harness(client, billing, access);
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> answerUntilDone(WidgetTester tester) async {
    for (var step = 0; step < 80; step++) {
      final next = [
        for (final label in const [
          'Practice Writing',
          'Submit',
          'Got it',
          'Good',
        ])
          if (find.text(label).evaluate().isNotEmpty) label,
      ];
      if (next.isNotEmpty) {
        await tap(tester, next.first);
      } else if (find.text('Done').evaluate().isNotEmpty &&
          find.text("You're done for today!").evaluate().isEmpty) {
        await tap(tester, 'Done');
      } else {
        return;
      }
    }
    fail('the session never finished');
  }

  Future<void> study(WidgetTester tester) async {
    await tap(tester, 'Start Review');
    await answerUntilDone(tester);
    expect(find.byType(UnlockCurriculumScreen), findsNothing);
    await tap(tester, 'Done');
  }

  Future<void> firstDay(WidgetTester tester) async {
    for (final label in newLearnerTaps) {
      await tap(tester, label);
    }
    await answerUntilDone(tester);
    await tap(tester, 'Continue');
    expect(find.byType(UnlockCurriculumScreen), findsNothing);
    await tap(tester, 'Maybe Later');
  }

  test('the paywall tells the truth about the curriculum', () {
    final count = hardcodedKanjiCards.length;
    expect(
      curriculumKanjiCountLabel,
      '${count ~/ 1000},${(count % 1000).toString().padLeft(3, '0')}',
    );
    expect(
      hardcodedKanjiCards.where((card) => card.mnemonic.trim().isEmpty),
      isEmpty,
    );
  });

  test('the limit offer is remembered across launches', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repository = SharedPrefsCurriculumRepository(prefs);
    expect((await repository.read()).limitOfferShown, isFalse);
    await repository.write(const CurriculumRecord(limitOfferShown: true));
    expect((await repository.read()).limitOfferShown, isTrue);
  });

  group('kanji 40', () {
    testWidgets('is followed by one offer, after the summary', (tester) async {
      final app = await pumpApp(tester, studied: 39);
      await study(tester);

      expect(find.text(_limitTitle), findsOneWidget);
      expect(find.text(r'$59.99'), findsOneWidget);
      expect(app.client.named('free_limit_reached'), hasLength(1));
      expect(app.client.named('paywall_viewed'), [
        {'placement': 'free_limit'},
      ]);

      await tap(tester, 'Keep reviewing for free');
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(app.client.named('paywall_dismissed'), [
        {'placement': 'free_limit'},
      ]);
      expect(app.access.limitOfferDue, isFalse);
      expect(find.text('Unlock more kanji'), findsOneWidget);
    });

    testWidgets('comes before a put-off reminder question', (tester) async {
      final progress =
          MemoryProgressRepository(
              settings: const AppSettings(
                notifications: NotificationSettings(
                  dailyReminderEnabled: false,
                  askAgainFromDay: 2,
                ),
              ),
            )
            ..streak = StreakInfo(
              current: 1,
              studyDays: 1,
              lastStudyDate: DateTime(2020),
            );
      await pumpApp(tester, studied: 39, progress: progress);
      await study(tester);
      await tap(tester, 'Keep reviewing for free');

      expect(find.text('Want a daily reminder?'), findsNothing);
      expect(progress.settings.notifications.askAgainFromDay, 2);
    });

    testWidgets('is not offered with free kanji left', (tester) async {
      final app = await pumpApp(tester, studied: 10);
      await study(tester);

      expect(find.byType(UnlockCurriculumScreen), findsNothing);
      expect(app.client.named('free_limit_reached'), isEmpty);
    });

    testWidgets('is not offered to someone who paid', (tester) async {
      final app = await pumpApp(tester, studied: 39, unlocked: true);
      await study(tester);

      expect(find.byType(UnlockCurriculumScreen), findsNothing);
      expect(app.client.named('free_limit_reached'), isEmpty);
    });
  });

  group('Home', () {
    testWidgets('the free-kanji row opens the paywall', (tester) async {
      final app = await pumpApp(tester, studied: 10);
      await tap(tester, 'Free kanji');

      expect(find.text('Unlock the full curriculum'), findsOneWidget);
      expect(
        find.text('You have 30 free kanji left. Reviews always stay free.'),
        findsOneWidget,
      );
      // Asked for, so the close button is enough.
      expect(find.text('Continue with free kanji'), findsNothing);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(app.client.named('paywall_dismissed'), [
        {'placement': 'home'},
      ]);
    });

    testWidgets('the free-kanji bar opens it once the day is done', (
      tester,
    ) async {
      await pumpApp(tester, studied: 10);
      await study(tester);
      final bar = find.ancestor(
        of: find.text('Free kanji'),
        matching: find.byType(InkWell),
      );
      expect(tester.getSize(bar).height, greaterThanOrEqualTo(44));
      await tap(tester, 'Free kanji');

      expect(find.byType(UnlockCurriculumScreen), findsOneWidget);
    });

    testWidgets('buying closes the paywall and is not a dismissal', (
      tester,
    ) async {
      final app = await pumpApp(tester, studied: 10);
      await tap(tester, 'Free kanji');
      await tap(tester, 'Unlock full version');
      app.billing.updates.add([
        const CurriculumPurchaseUpdate(
          productId: fullCurriculumUnlock,
          purchaseId: 'tx',
          status: CurriculumPurchaseStatus.purchased,
          verificationData: 'signed',
        ),
      ]);
      await tester.pumpAndSettle();

      expect(find.byType(UnlockCurriculumScreen), findsNothing);
      expect(find.text('Free kanji'), findsNothing);
      expect(app.client.named('paywall_dismissed'), isEmpty);
      expect(app.client.named('purchase_completed').single, {
        'product_id': fullCurriculumUnlock,
        'purchase_type': 'lifetime',
        'value': 59.99,
        'currency': 'USD',
        'placement': 'home',
      });
    });
  });

  group('plans', () {
    testWidgets('yearly is picked first and says what it costs', (
      tester,
    ) async {
      final app = await pumpApp(tester, catalog: _everyPlan);
      await tap(tester, 'Free kanji');

      // 39.99 against 12 x 6.99.
      expect(find.text('SAVE 52%'), findsOneWidget);
      expect(find.textContaining(r'$39.99 per year. Renews'), findsOneWidget);
      await tap(tester, 'Unlock full version');
      expect(app.billing.started, [fullCurriculumYearly]);
      app.billing.updates.add([
        CurriculumPurchaseUpdate(
          productId: fullCurriculumYearly,
          purchaseId: 'tx',
          status: CurriculumPurchaseStatus.purchased,
          verificationData: 'signed',
          subscriptionState: MonthlySubscriptionState.active,
          subscriptionExpiresAt: DateTime.now().add(const Duration(days: 365)),
        ),
      ]);
      await tester.pumpAndSettle();

      expect(app.access.unlocked, isTrue);
      expect(find.byType(UnlockCurriculumScreen), findsNothing);
      expect(app.client.named('purchase_completed').single, {
        'product_id': fullCurriculumYearly,
        'purchase_type': 'subscription',
        'value': 39.99,
        'currency': 'USD',
        'placement': 'home',
      });
    });

    testWidgets('picking lifetime drops the renewal text', (tester) async {
      final app = await pumpApp(tester, catalog: _everyPlan);
      await tap(tester, 'Free kanji');
      await tap(tester, 'Lifetime');

      expect(find.textContaining('Renews automatically'), findsNothing);
      await tap(tester, 'Unlock full version');
      expect(app.billing.started, [fullCurriculumUnlock]);
      expect(app.client.named('exp_paywall_layout'), isEmpty);
    });

    testWidgets('a price test sells, and honours, the other product', (
      tester,
    ) async {
      final app = await pumpApp(
        tester,
        catalog: _everyPlan,
        experiments: {'lifetime_price': 'b', 'paywall_layout': 'lifetime_hero'},
      );
      await tap(tester, 'Free kanji');

      expect(find.text(r'$79.99'), findsOneWidget);
      expect(find.text(r'$99.99'), findsNothing);
      expect(app.client.named('exp_lifetime_price'), [
        {'variant': 'b'},
      ]);
      expect(app.client.named('exp_paywall_layout'), hasLength(1));
      await tap(tester, 'Unlock full version');
      expect(app.billing.started, [fullCurriculumUnlockB]);
      app.billing.updates.add([
        const CurriculumPurchaseUpdate(
          productId: fullCurriculumUnlockB,
          purchaseId: 'tx',
          status: CurriculumPurchaseStatus.purchased,
          verificationData: 'signed',
        ),
      ]);
      await tester.pumpAndSettle();
      expect(app.access.lifetimeOwned, isTrue);
    });
  });

  group('day one', () {
    testWidgets('ends with one skippable offer', (tester) async {
      final app = await pumpApp(tester, onboarded: false);
      await firstDay(tester);

      expect(find.text("You've learned your first 2 kanji"), findsOneWidget);
      expect(
        find.text(
          'You have 38 more free. Unlock the rest for your trip to Japan now, '
          'or keep going and decide later.',
        ),
        findsOneWidget,
      );
      expect(app.client.named('onboarding_completed'), hasLength(1));
      expect(app.client.named('paywall_viewed'), [
        {'placement': 'day_one'},
      ]);

      await tap(tester, 'Continue with free kanji');
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(UnlockCurriculumScreen), findsNothing);
    });

    testWidgets('makes no offer when the test says so', (tester) async {
      final app = await pumpApp(
        tester,
        onboarded: false,
        experiments: {'day_one_offer': 'false'},
      );
      await firstDay(tester);

      expect(find.byType(UnlockCurriculumScreen), findsNothing);
      expect(app.client.named('exp_day_one_offer'), [
        {'variant': 'false'},
      ]);
    });

    testWidgets('a new learner can be given another free limit', (
      tester,
    ) async {
      final app = await pumpApp(
        tester,
        onboarded: false,
        experiments: {'free_kanji_limit': '25'},
      );
      for (final label in newLearnerTaps.take(newLearnerTaps.length - 1)) {
        await tap(tester, label);
      }
      expect(
        find.textContaining('Your first 25 new kanji are free'),
        findsOneWidget,
      );
      expect(app.access.freeLimit, 25);
    });

    testWidgets('offers nothing without a price', (tester) async {
      final app = await pumpApp(tester, onboarded: false, store: false);
      await firstDay(tester);

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(UnlockCurriculumScreen), findsNothing);
      expect(app.client.named('paywall_viewed'), isEmpty);
    });

    testWidgets('offers nothing to someone who paid', (tester) async {
      await pumpApp(tester, onboarded: false, unlocked: true);
      await firstDay(tester);

      expect(find.byType(UnlockCurriculumScreen), findsNothing);
    });
  });
}

const _lifetimeOnly = CurriculumCatalog(
  lifetime: CurriculumProduct(
    id: fullCurriculumUnlock,
    price: r'$59.99',
    raw: Object(),
    amount: 59.99,
    currency: 'USD',
  ),
);

const _everyPlan = CurriculumCatalog(
  lifetime: CurriculumProduct(
    id: fullCurriculumUnlock,
    price: r'$99.99',
    raw: Object(),
    amount: 99.99,
    currency: 'USD',
  ),
  lifetimeB: CurriculumProduct(
    id: fullCurriculumUnlockB,
    price: r'$79.99',
    raw: Object(),
    amount: 79.99,
    currency: 'USD',
  ),
  monthly: CurriculumProduct(
    id: fullCurriculumMonthly,
    price: r'$6.99',
    raw: Object(),
    amount: 6.99,
    currency: 'USD',
  ),
  yearly: CurriculumProduct(
    id: fullCurriculumYearly,
    price: r'$39.99',
    raw: Object(),
    amount: 39.99,
    currency: 'USD',
  ),
);

class _Source implements ExperimentSource {
  _Source(this.values);

  final Map<String, String> values;

  @override
  Future<void> load() async {}

  @override
  String? read(String key) => values[key];
}

class _Harness {
  _Harness(this.client, this.billing, this.access);

  final _RecordingClient client;
  final _Billing billing;
  final CurriculumAccess access;
}

class _RecordingClient extends AnalyticsClient {
  final events = <(String, Map<String, Object>)>[];

  List<Map<String, Object>> named(String name) => [
    for (final (event, parameters) in events)
      if (event == name) parameters,
  ];

  @override
  Future<void> logEvent(String name, Map<String, Object> parameters) async {
    events.add((name, parameters));
  }
}

class _Billing extends UnavailableCurriculumBilling {
  _Billing({required this.open, required this.catalog});

  final bool open;
  final CurriculumCatalog catalog;
  final started = <String>[];
  final updates = StreamController<List<CurriculumPurchaseUpdate>>.broadcast();

  @override
  Future<bool> isAvailable() async => open;

  @override
  Future<CurriculumCatalog> loadCatalog() async => catalog;

  @override
  Future<bool> startPurchase(CurriculumProduct product) async {
    started.add(product.id);
    return true;
  }

  @override
  Stream<List<CurriculumPurchaseUpdate>> get purchaseUpdates => updates.stream;
}
