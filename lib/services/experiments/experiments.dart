import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../analytics/analytics_service.dart';

/// Where experiment values come from. Firebase Remote Config in the app.
abstract class ExperimentSource {
  /// Fetches the latest values. May throw or hang; [Experiments] copes.
  Future<void> load();

  /// The value the server set for [key], or null when it set none.
  String? read(String key);
}

/// How the paywall presents the plans.
enum PaywallLayout {
  /// Every plan as a choice, one button.
  planPicker('plan_picker'),

  /// A large lifetime card, with the subscriptions as rows below it.
  lifetimeHero('lifetime_hero');

  const PaywallLayout(this.key);

  final String key;
}

/// Values that can differ between installs, for A/B tests.
///
/// The app works the same without a server: every value has a default here.
/// A value the server did set is stored the first time it is used, so one
/// install does not flip between versions. Raising [roundKey] on the server
/// forgets the stored values, which is how a winner reaches everyone.
///
/// docs/ab-testing.md explains how to run a test.
class Experiments {
  Experiments({
    ExperimentSource? source,
    AnalyticsService? analytics,
    String? stored,
    this.save,
  }) : _source = source,
       _analytics = analytics ?? AnalyticsService() {
    _restore(stored);
  }

  /// SharedPreferences key for the stored values.
  static const storageKey = 'experiments_v1';

  static const roundKey = 'experiment_round';
  static const paywallLayoutKey = 'paywall_layout';
  static const dayOneOfferKey = 'day_one_offer';
  static const freeKanjiLimitKey = 'free_kanji_limit';
  static const lifetimePriceKey = 'lifetime_price';

  /// Outside this range a free limit is a typo, not a test.
  static const minFreeKanji = 10;
  static const maxFreeKanji = 100;

  final ExperimentSource? _source;
  final AnalyticsService _analytics;
  final void Function(String json)? save;

  final Map<String, String> _assigned = {};
  int _round = 0;
  bool _loaded = false;
  Future<void>? _loading;

  /// Starts fetching. Safe to call twice.
  ///
  /// Nothing is fetched while the user is not sharing usage data: a test
  /// that cannot be measured should not change their app.
  Future<void> start() => _loading ??= _load();

  /// Waits for [start], but never longer than [limit].
  Future<void> ready({Duration limit = const Duration(milliseconds: 1500)}) {
    return start().timeout(limit, onTimeout: () {});
  }

  PaywallLayout get paywallLayout {
    final value = _value(
      paywallLayoutKey,
      (raw) => PaywallLayout.values.any((layout) => layout.key == raw),
    );
    return PaywallLayout.values.firstWhere(
      (layout) => layout.key == value,
      orElse: () => PaywallLayout.planPicker,
    );
  }

  /// Whether the paywall is offered after the first lesson.
  bool get dayOneOffer =>
      _value(dayOneOfferKey, (raw) => raw == 'true' || raw == 'false') !=
      'false';

  /// Whether to sell the second lifetime product instead of the first. Only
  /// ask when the store has both.
  bool get lifetimePriceB =>
      _value(lifetimePriceKey, (raw) => raw == 'a' || raw == 'b') == 'b';

  /// Free kanji for an install that is just starting, or null for the usual
  /// number.
  int? get freeKanjiLimit {
    final value = _value(freeKanjiLimitKey, (raw) {
      final limit = int.tryParse(raw);
      return limit != null && limit >= minFreeKanji && limit <= maxFreeKanji;
    });
    return value == null ? null : int.parse(value);
  }

  Future<void> _load() async {
    final source = _source;
    if (source == null || !_analytics.sharingEnabled) return;
    try {
      await source.load();
      final round = int.tryParse(source.read(roundKey) ?? '') ?? 0;
      if (round > _round) {
        _round = round;
        _assigned.clear();
        _persist();
      }
      _loaded = true;
    } catch (_) {
      // Defaults, or whatever was stored before.
    }
  }

  /// Reports the exposure once, when the value is first used.
  String? _value(String key, bool Function(String raw) valid) {
    final stored = _assigned[key];
    if (stored != null && valid(stored)) return stored;
    if (!_loaded) return null;
    final raw = _source?.read(key)?.trim();
    if (raw == null || !valid(raw)) return null;
    _assigned[key] = raw;
    _persist();
    _analytics.experimentExposed(key: key, variant: raw);
    return raw;
  }

  void _persist() {
    try {
      save?.call(jsonEncode({'round': _round, 'values': _assigned}));
    } catch (_) {}
  }

  void _restore(String? stored) {
    if (stored == null || stored.isEmpty) return;
    try {
      final decoded = jsonDecode(stored) as Map<String, dynamic>;
      final values = (decoded['values'] as Map).cast<String, String>();
      _round = decoded['round'] as int;
      _assigned.addAll(values);
    } catch (_) {}
  }
}

/// The app-wide [Experiments], or the defaults when a test provided none.
Experiments readExperiments(BuildContext context) {
  try {
    return context.read<Experiments>();
  } on ProviderNotFoundException {
    return Experiments();
  }
}
