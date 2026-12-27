import 'dart:async';

/// Sends one analytics event. Implementations must not be required for study
/// to work. [AnalyticsService] catches failures from this callback.
abstract class AnalyticsClient {
  const AnalyticsClient();

  Future<void> logEvent(String name, Map<String, Object> parameters);

  /// Records a verified App Store purchase as store revenue. Google Play
  /// purchases are picked up by the SDK, so other platforms do nothing.
  Future<void> logStoreTransaction(String transactionId) async {}

  /// Turns everything the client collects on or off, including what it
  /// gathers without [logEvent].
  Future<void> setCollectionEnabled(bool enabled) async {}
}

/// Drops every event. Used before Firebase is configured and in tests that
/// do not assert on analytics.
class NoopAnalyticsClient extends AnalyticsClient {
  const NoopAnalyticsClient();

  @override
  Future<void> logEvent(String name, Map<String, Object> parameters) async {}
}

/// Product analytics for growth, study, and purchases.
///
/// Methods return immediately. Sending never blocks a study session, and a
/// failure inside the client is ignored. Construct one instance for the
/// process and pass it through the widget tree. Firebase lifecycle events
/// such as `first_open`, `session_start`, and `user_engagement` are left to
/// the SDK.
///
/// Boolean parameters are sent as 1 or 0 because Firebase Analytics event
/// parameters are strings or numbers.
class AnalyticsService {
  AnalyticsService({
    AnalyticsClient? client,
    List<String> reportedTransactionIds = const [],
    this.onReportedTransactionIdsChanged,
    bool sharingEnabled = true,
    this.saveSharingEnabled,
  }) : _sharingEnabled = sharingEnabled,
       _client = client ?? const NoopAnalyticsClient(),
       _reportedTransactionIds = List<String>.of(reportedTransactionIds);

  /// SharedPreferences key for purchase ids already sent. The ids are store
  /// transaction ids, not user identifiers.
  static const reportedTransactionIdsKey = 'analytics_reported_transactions_v1';

  /// SharedPreferences key for the "Share usage data" setting. Kept apart from
  /// study progress so that losing one does not reset the other.
  static const sharingEnabledKey = 'share_usage_data_v1';

  static const _reportedTransactionLimit = 40;
  static const _valueLimit = 100;

  final AnalyticsClient _client;
  final List<String> _reportedTransactionIds;
  final void Function(List<String> ids)? onReportedTransactionIdsChanged;

  /// Stores the user's choice. Throws or returns false when it was not saved.
  final Future<bool> Function(bool enabled)? saveSharingEnabled;

  bool _sharingEnabled;
  Future<void> _sharingChange = Future<void>.value();

  /// Whether usage events and crash reports may leave the device.
  bool get sharingEnabled => _sharingEnabled;

  /// Applies the user's choice, now and on later launches.
  ///
  /// Turning sharing off stops events at once, even if storing the choice or
  /// telling the client fails. Returns false when something did fail.
  Future<bool> setSharingEnabled(bool enabled) {
    if (!enabled) _sharingEnabled = false;
    // In order, so quick taps cannot leave the client on after an "off".
    final change = _sharingChange.then((_) => _applySharing(enabled));
    _sharingChange = change;
    return change;
  }

  Future<bool> _applySharing(bool enabled) async {
    try {
      final saved = await saveSharingEnabled?.call(enabled) ?? true;
      if (!saved) return false;
      await _client.setCollectionEnabled(enabled);
    } catch (_) {
      return false;
    }
    _sharingEnabled = enabled;
    return true;
  }

  /// True the first time [key] is seen. Later calls are duplicates.
  ///
  /// An empty key is not claimed, so the caller skips the event rather than
  /// logging an unidentifiable purchase more than once.
  bool claimTransaction(String key) {
    final normalized = key.trim();
    if (normalized.isEmpty || normalized.length > 180) return false;
    if (_reportedTransactionIds.contains(normalized)) return false;
    _reportedTransactionIds.add(normalized);
    while (_reportedTransactionIds.length > _reportedTransactionLimit) {
      _reportedTransactionIds.removeAt(0);
    }
    _persistTransactions();
    return true;
  }

  void _persistTransactions() {
    final persist = onReportedTransactionIdsChanged;
    if (persist == null) return;
    try {
      persist(List<String>.unmodifiable(_reportedTransactionIds));
    } catch (_) {}
  }

  void onboardingStarted() {
    _emit('onboarding_started', const {});
  }

  /// Each onboarding screen, the first time it opens in a launch.
  void onboardingStepViewed({required String step}) {
    _emit('onboarding_step_viewed', {'step': step});
  }

  void onboardingReasonSelected({required String reason}) {
    _emit('onboarding_reason_selected', {'reason': reason});
  }

  void onboardingObstacleSelected({required String obstacle}) {
    _emit('onboarding_obstacle_selected', {'obstacle': obstacle});
  }

  /// This install used a value an experiment gave it. Each experiment has its
  /// own event name, because Firebase picks its activation event by name.
  void experimentExposed({required String key, required String variant}) {
    _emit('exp_$key', {'variant': variant});
  }

  void onboardingLevelSelected({required String level}) {
    _emit('onboarding_level_selected', {'starting_level': level});
  }

  void onboardingImportCompleted() {
    _emit('onboarding_import_completed', const {});
  }

  void onboardingGoalSelected({required int dailyGoalMinutes}) {
    _emit('onboarding_goal_selected', {'daily_goal_minutes': dailyGoalMinutes});
  }

  /// Sent each time the first lesson opens, so closing it and coming back
  /// counts twice.
  void firstLessonStarted({required int availableCards}) {
    _emit('first_lesson_started', {'available_cards': availableCards});
  }

  void firstLessonCompleted() {
    _emit('first_lesson_completed', const {});
  }

  void reminderPromptShown({required bool secondAsk}) {
    _emit('reminder_prompt_shown', {'second_ask': secondAsk});
  }

  void reminderPromptAnswered({
    required bool secondAsk,
    required bool accepted,
    bool? permissionGranted,
  }) {
    _emit('reminder_prompt_answered', {
      'second_ask': secondAsk,
      'accepted': accepted,
      'permission_granted': permissionGranted,
    });
  }

  void extraKanjiStarted({required int newCards}) {
    _emit('extra_kanji_started', {'available_cards': newCards});
  }

  void onboardingCompleted({
    int? dailyGoalMinutes,
    Object? startingLevel,
    String? startingMethod,
  }) {
    _emit('onboarding_completed', {
      'daily_goal_minutes': dailyGoalMinutes,
      'starting_level': startingLevel,
      'starting_method': startingMethod,
    });
  }

  void placementTestStarted() {
    _emit('placement_test_started', const {});
  }

  void placementTestCompleted({
    required int questionsAnswered,
    int? estimatedLevel,
  }) {
    _emit('placement_test_completed', {
      'questions_answered': questionsAnswered,
      'estimated_level': estimatedLevel,
    });
  }

  void studySessionStarted({required String sessionType, int? availableCards}) {
    _emit('study_session_started', {
      'session_type': sessionType,
      'available_cards': availableCards,
    });
  }

  void kanjiReviewed({
    required String result,
    required bool isNew,
    required String reviewCategory,
  }) {
    _emit('kanji_reviewed', {
      'result': result,
      'is_new': isNew,
      'review_category': reviewCategory,
    });
  }

  void studySessionCompleted({
    required int durationSeconds,
    required int cardsReviewed,
    required int newCardsLearned,
    required bool goalCompleted,
    required String sessionType,
  }) {
    _emit('study_session_completed', {
      'duration_seconds': durationSeconds,
      'cards_reviewed': cardsReviewed,
      'new_cards_learned': newCardsLearned,
      'goal_completed': goalCompleted,
      'session_type': sessionType,
    });
  }

  void studySessionAbandoned({
    required int durationSeconds,
    required int cardsReviewed,
    required String sessionType,
  }) {
    _emit('study_session_abandoned', {
      'duration_seconds': durationSeconds,
      'cards_reviewed': cardsReviewed,
      'session_type': sessionType,
    });
  }

  void reinforcementDayStarted({
    required String dayType,
    String? triggerCategory,
  }) {
    _emit('reinforcement_day_started', {
      'day_type': dayType,
      'trigger_category': triggerCategory,
    });
  }

  void paywallViewed({required String placement}) {
    _emit('paywall_viewed', {'placement': placement});
  }

  void paywallDismissed({required String placement}) {
    _emit('paywall_dismissed', {'placement': placement});
  }

  void freeLimitReached() {
    _emit('free_limit_reached', const {});
  }

  void purchaseStarted({
    required String productId,
    required String purchaseType,
    double? value,
    String? currency,
    String? placement,
  }) {
    _emit('purchase_started', {
      'product_id': productId,
      'purchase_type': purchaseType,
      ..._price(value, currency),
      'placement': placement,
    });
  }

  void purchaseCompleted({
    required String productId,
    required String purchaseType,
    double? value,
    String? currency,
    String? placement,
    String? storeTransactionId,
  }) {
    _emit('purchase_completed', {
      'product_id': productId,
      'purchase_type': purchaseType,
      ..._price(value, currency),
      'placement': placement,
    });
    final transaction = storeTransactionId?.trim() ?? '';
    if (_sharingEnabled && transaction.isNotEmpty) {
      unawaited(_sendTransaction(transaction));
    }
  }

  void purchaseCancelled({
    required String productId,
    required String purchaseType,
    String? placement,
  }) {
    _emit('purchase_cancelled', {
      'product_id': productId,
      'purchase_type': purchaseType,
      'placement': placement,
    });
  }

  /// Analytics ignores a value without its currency, so neither goes alone.
  Map<String, Object?> _price(double? value, String? currency) {
    if (value == null || currency == null || currency.trim().isEmpty) {
      return const {};
    }
    return {'value': value, 'currency': currency};
  }

  void purchaseFailed({
    required String productId,
    required String purchaseType,
    required String errorCategory,
  }) {
    _emit('purchase_failed', {
      'product_id': productId,
      'purchase_type': purchaseType,
      'error_category': errorCategory,
    });
  }

  void purchaseRestored({
    required String productId,
    required String purchaseType,
  }) {
    _emit('purchase_restored', {
      'product_id': productId,
      'purchase_type': purchaseType,
    });
  }

  void dailyGoalChanged({required int dailyGoalMinutes}) {
    _emit('daily_goal_changed', {'daily_goal_minutes': dailyGoalMinutes});
  }

  void reminderSettingsChanged({
    required bool enabled,
    required int reminderHour,
    required int reminderMinute,
  }) {
    _emit('reminder_settings_changed', {
      'enabled': enabled,
      'reminder_hour': reminderHour,
      'reminder_minute': reminderMinute,
    });
  }

  void _emit(String name, Map<String, Object?> parameters) {
    if (!_sharingEnabled || !_validEventName(name)) return;
    final sanitized = sanitizeAnalyticsParameters(parameters);
    unawaited(_send(name, sanitized));
  }

  Future<void> _sendTransaction(String transactionId) async {
    try {
      await _client.logStoreTransaction(transactionId);
    } catch (_) {}
  }

  Future<void> _send(String name, Map<String, Object> parameters) async {
    try {
      await _client.logEvent(name, parameters);
    } catch (_) {}
  }
}

/// Drops nulls, non-finite numbers, and values Firebase Analytics will reject.
/// Booleans become 1 or 0. Strings are trimmed to 100 characters.
Map<String, Object> sanitizeAnalyticsParameters(
  Map<String, Object?> parameters,
) {
  final sanitized = <String, Object>{};
  for (final entry in parameters.entries) {
    final name = _validParameterName(entry.key);
    final value = _validParameterValue(entry.value);
    if (name == null || value == null) continue;
    sanitized[name] = value;
  }
  return sanitized;
}

bool _validEventName(String name) {
  return name.length <= 40 && RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*$').hasMatch(name);
}

String? _validParameterName(String name) {
  if (name.length > 40) return null;
  if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*$').hasMatch(name)) return null;
  return name;
}

Object? _validParameterValue(Object? value) {
  if (value == null) return null;
  if (value is bool) return value ? 1 : 0;
  if (value is int) return value < 0 ? 0 : value;
  if (value is double) {
    if (!value.isFinite || value < 0) return null;
    return value;
  }
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.length <= AnalyticsService._valueLimit) return trimmed;
    return trimmed.substring(0, AnalyticsService._valueLimit);
  }
  return null;
}
