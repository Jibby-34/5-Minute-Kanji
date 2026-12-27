import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fiveminutekanji/data/shared_prefs_curriculum_repository.dart';
import 'package:fiveminutekanji/services/analytics/analytics_service.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_access.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_billing.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_repository.dart';
import 'package:fiveminutekanji/services/experiments/experiments.dart';

import 'support/fakes.dart';

void main() {
  test('everything has a default without a server', () async {
    final experiments = Experiments();
    await experiments.start();

    expect(experiments.paywallLayout, PaywallLayout.planPicker);
    expect(experiments.dayOneOffer, isTrue);
    expect(experiments.freeKanjiLimit, isNull);
    expect(experiments.lifetimePriceB, isFalse);
  });

  test('an install keeps its version until the next round', () async {
    String? stored;
    final client = _Client();
    Future<Experiments> launch(Map<String, String> values) async {
      final experiments = Experiments(
        source: _Source(values),
        analytics: AnalyticsService(client: client),
        stored: stored,
        save: (json) => stored = json,
      );
      await experiments.start();
      return experiments;
    }

    var app = await launch({'paywall_layout': 'lifetime_hero'});
    expect(app.paywallLayout, PaywallLayout.lifetimeHero);
    expect(app.paywallLayout, PaywallLayout.lifetimeHero);
    app = await launch({'paywall_layout': 'plan_picker'});
    expect(app.paywallLayout, PaywallLayout.lifetimeHero);
    expect(client.events, ['exp_paywall_layout: lifetime_hero']);

    app = await launch({
      'paywall_layout': 'plan_picker',
      'experiment_round': '1',
    });
    expect(app.paywallLayout, PaywallLayout.planPicker);
  });

  test('values that make no sense are ignored', () async {
    final client = _Client();
    final experiments = Experiments(
      source: _Source({
        'paywall_layout': 'nope',
        'day_one_offer': '',
        'free_kanji_limit': '4',
      }),
      analytics: AnalyticsService(client: client),
      stored: 'not json',
    );
    await experiments.start();

    expect(experiments.paywallLayout, PaywallLayout.planPicker);
    expect(experiments.dayOneOffer, isTrue);
    expect(experiments.freeKanjiLimit, isNull);
    expect(client.events, isEmpty);
  });

  test('nothing is fetched while usage data is not shared', () async {
    final source = _Source({'day_one_offer': 'false'});
    final experiments = Experiments(
      source: source,
      analytics: AnalyticsService(sharingEnabled: false),
    );
    await experiments.start();

    expect(source.loads, 0);
    expect(experiments.dayOneOffer, isTrue);
  });

  test('a slow or broken server does not hold anything up', () async {
    final slow = Experiments(source: _Source(const {}, hang: true));
    await slow.ready(limit: const Duration(milliseconds: 5));
    expect(slow.dayOneOffer, isTrue);

    final broken = Experiments(source: _Source(const {}, fail: true));
    await broken.start();
    expect(broken.dayOneOffer, isTrue);
  });

  group('free limit', () {
    CurriculumAccess accessFor(CurriculumRepository repository) =>
        CurriculumAccess(
          progressRepository: MemoryProgressRepository(),
          repository: repository,
          billing: const UnavailableCurriculumBilling(),
        );

    test('is given once and survives a restart', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final access = accessFor(SharedPrefsCurriculumRepository(prefs));
      await access.adoptFreeLimit(25);
      await access.adoptFreeLimit(60);
      expect(access.freeLimit, 25);

      final again = accessFor(SharedPrefsCurriculumRepository(prefs));
      await again.ensureLoaded();
      expect(again.freeLimit, 25);
    });

    test('never changes for someone who already started', () async {
      final access = accessFor(
        MemoryCurriculumRepository(
          record: const CurriculumRecord(
            backfillCompleted: true,
            studiedIds: {'a'},
          ),
        ),
      );
      await access.adoptFreeLimit(25);
      expect(access.freeLimit, 40);
    });
  });
}

class _Source implements ExperimentSource {
  _Source(this.values, {this.hang = false, this.fail = false});

  final Map<String, String> values;
  final bool hang;
  final bool fail;
  int loads = 0;

  @override
  Future<void> load() async {
    loads++;
    if (hang) await Completer<void>().future;
    if (fail) throw StateError('offline');
  }

  @override
  String? read(String key) => values[key];
}

class _Client extends AnalyticsClient {
  final events = <String>[];

  @override
  Future<void> logEvent(String name, Map<String, Object> parameters) async {
    events.add('$name: ${parameters['variant']}');
  }
}
