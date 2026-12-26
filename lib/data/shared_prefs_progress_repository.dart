import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/models/card_schedule.dart';
import '../core/models/daily_session_plan.dart';
import '../core/models/onboarding.dart';
import '../core/models/placement.dart';
import '../core/models/progress.dart';
import '../core/models/review_duration.dart';
import '../repositories/progress_repository.dart';
import '../services/analytics/handled_errors.dart';
import 'legacy_kanji_id_remap.dart';

class SharedPrefsProgressRepository implements ProgressRepository {
  SharedPrefsProgressRepository(this._prefs);

  static const _storageKey = 'progress_v1';

  /// The saved text as it was found, when some of it could not be read.
  static const unreadableStorageKey = 'progress_v1_unreadable';
  static const _maxHistoryEntries = 500;

  final SharedPreferences _prefs;

  _ProgressBlob _blob = const _ProgressBlob();
  Future<void>? _loading;

  /// Lives only in this process. A relaunch is no longer inside the sitting.
  @override
  DateTime? openSessionStudyDate;

  /// Shared by overlapping callers, so a second read cannot replace changes
  /// made after the first. A failed load can be tried again.
  Future<void> _ensureLoaded() {
    return _loading ??= _load().onError((Object error, StackTrace stack) {
      _loading = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  Future<void> _load() async {
    final raw = _prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return;

    final damage = _Damage();
    var blob = const _ProgressBlob();
    try {
      blob = _ProgressBlob.fromJson(
        _asStringKeyMap(jsonDecode(raw)) ??
            (throw const FormatException('Progress is not a JSON object.')),
        damage,
      );
    } catch (error, stack) {
      damage.add(error, stack);
    }
    final error = damage.error;
    if (error != null) {
      HandledErrors.report('read_progress', error, damage.stack!);
      await _keepUnreadable(raw);
    }
    _blob = blob;
  }

  /// Sets [raw] aside before the next save replaces it.
  ///
  /// An earlier copy is kept when it is longer, since that one holds more.
  /// Throws when the copy cannot be stored, so the original is left alone.
  Future<void> _keepUnreadable(String raw) async {
    final earlier = _prefs.getString(unreadableStorageKey);
    if (earlier != null && earlier.length >= raw.length) return;
    if (!await _prefs.setString(unreadableStorageKey, raw)) {
      throw StateError('Could not keep a copy of unreadable progress.');
    }
  }

  Future<void> _persist() async {
    final saved = await _prefs.setString(
      _storageKey,
      jsonEncode(_blob.toJson()),
    );
    if (!saved) {
      throw StateError('Could not persist review progress.');
    }
  }

  @override
  Future<Map<String, CardSchedule>> getSchedules() async {
    await _ensureLoaded();
    return Map.unmodifiable(_blob.schedules);
  }

  @override
  Future<CardSchedule?> getSchedule(String cardId) async {
    await _ensureLoaded();
    return _blob.schedules[cardId];
  }

  @override
  Future<void> saveSchedule(CardSchedule schedule) async {
    await saveSchedules([schedule]);
  }

  @override
  Future<void> saveSchedules(Iterable<CardSchedule> schedules) async {
    final items = schedules.toList();
    if (items.isEmpty) return;
    await _ensureLoaded();
    final next = Map<String, CardSchedule>.from(_blob.schedules);
    for (final schedule in items) {
      next[schedule.cardId] = schedule;
    }
    _blob = _blob.copyWith(schedules: next);
    await _persist();
  }

  @override
  Future<void> deleteSchedule(String cardId) async {
    await _ensureLoaded();
    if (!_blob.schedules.containsKey(cardId)) return;
    final next = Map<String, CardSchedule>.from(_blob.schedules)
      ..remove(cardId);
    _blob = _blob.copyWith(schedules: next);
    await _persist();
  }

  @override
  Future<List<ReviewHistoryEntry>> getHistory() async {
    await _ensureLoaded();
    return List.unmodifiable(_blob.history);
  }

  @override
  Future<void> addHistory(ReviewHistoryEntry entry) async {
    await _ensureLoaded();
    final next = [..._blob.history, entry];
    if (next.length > _maxHistoryEntries) {
      next.removeRange(0, next.length - _maxHistoryEntries);
    }
    _blob = _blob.copyWith(history: next);
    await _persist();
  }

  @override
  Future<bool> removeLastHistory(ReviewHistoryEntry entry) async {
    await _ensureLoaded();
    final history = _blob.history;
    if (history.isEmpty || !history.last.sameAs(entry)) return false;
    _blob = _blob.copyWith(history: history.sublist(0, history.length - 1));
    await _persist();
    return true;
  }

  @override
  Future<bool> hasSeenShakeUndoHint() async {
    await _ensureLoaded();
    return _blob.shakeUndoHintSeen;
  }

  @override
  Future<void> markShakeUndoHintSeen() async {
    await _ensureLoaded();
    if (_blob.shakeUndoHintSeen) return;
    _blob = _blob.copyWith(shakeUndoHintSeen: true);
    await _persist();
  }

  @override
  Future<StreakInfo> getStreak() async {
    await _ensureLoaded();
    return _blob.streak;
  }

  @override
  Future<void> saveStreak(StreakInfo streak) async {
    await _ensureLoaded();
    _blob = _blob.copyWith(streak: streak);
    await _persist();
  }

  @override
  Future<AppSettings> getSettings() async {
    await _ensureLoaded();
    return _blob.settings;
  }

  @override
  Future<void> saveSettings(AppSettings settings) async {
    await _ensureLoaded();
    _blob = _blob.copyWith(settings: settings);
    await _persist();
  }

  @override
  Future<DailyNewKanjiProgress> getDailyNewKanji() async {
    await _ensureLoaded();
    return _blob.dailyNewKanji;
  }

  @override
  Future<void> saveDailyNewKanji(DailyNewKanjiProgress progress) async {
    await _ensureLoaded();
    _blob = _blob.copyWith(dailyNewKanji: progress);
    await _persist();
  }

  @override
  Future<DailyReviewTime> getDailyReviewTime() async {
    await _ensureLoaded();
    return _blob.dailyReviewTime;
  }

  @override
  Future<void> saveDailyReviewTime(DailyReviewTime progress) async {
    await _ensureLoaded();
    _blob = _blob.copyWith(dailyReviewTime: progress);
    await _persist();
  }

  @override
  Future<ReviewDurationModel> getReviewDurationModel() async {
    await _ensureLoaded();
    return _blob.reviewDurations;
  }

  @override
  Future<void> saveReviewDurationModel(ReviewDurationModel model) async {
    await _ensureLoaded();
    _blob = _blob.copyWith(reviewDurations: model);
    await _persist();
  }

  @override
  Future<DailySessionPlan> getDailySessionPlan() async {
    await _ensureLoaded();
    return _blob.dailySessionPlan;
  }

  @override
  Future<void> saveDailySessionPlan(DailySessionPlan plan) async {
    await _ensureLoaded();
    _blob = _blob.copyWith(dailySessionPlan: plan);
    await _persist();
  }

  @override
  Future<PlacementProgress> getPlacement() async {
    await _ensureLoaded();
    return _blob.placement;
  }

  @override
  Future<void> savePlacement(PlacementProgress placement) async {
    await _ensureLoaded();
    _blob = _blob.copyWith(placement: placement);
    await _persist();
  }

  @override
  Future<OnboardingProgress> getOnboarding() async {
    await _ensureLoaded();
    return _blob.onboarding;
  }

  @override
  Future<void> saveOnboarding(OnboardingProgress onboarding) async {
    await _ensureLoaded();
    _blob = _blob.copyWith(onboarding: onboarding);
    await _persist();
  }

  @override
  Future<void> seedIfNeeded(List<String> cardIds, {DateTime? now}) async {
    await _ensureLoaded();
    await _migrateLegacyCatalogIfNeeded(cardIds);
    final timestamp = now ?? DateTime.now();
    final next = Map<String, CardSchedule>.from(_blob.schedules);
    var changed = false;
    for (final id in cardIds) {
      if (id.isEmpty) continue;
      if (!next.containsKey(id)) {
        next[id] = CardSchedule.fresh(id, timestamp);
        changed = true;
      }
    }
    if (changed) {
      _blob = _blob.copyWith(schedules: next);
      await _persist();
    }
  }

  /// Moves schedules saved against the previous 250-card ids onto the current
  /// id of the same character.
  ///
  /// The signal is an id that existed only in that catalog (`n5-081` and
  /// above). A library seeded from the N5–N1 list has none of those ids, so
  /// it is stamped and left alone. In-progress placement answers are dropped:
  /// they were chosen from the old pool and would replay against the wrong
  /// kanji. Completed placement and SRS state are kept.
  Future<void> _migrateLegacyCatalogIfNeeded(List<String> cardIds) async {
    if (_blob.kanjiCatalogVersion >= legacyKanjiCatalogVersion) return;

    final currentIds = <String>{
      for (final id in cardIds)
        if (id.isNotEmpty) id,
    };
    final legacy = _blob.schedules.keys.any(
      (id) => legacyKanjiIdRemap.containsKey(id) && !currentIds.contains(id),
    );
    if (!legacy) {
      _blob = _blob.copyWith(kanjiCatalogVersion: legacyKanjiCatalogVersion);
      await _persist();
      return;
    }

    final schedules = <String, CardSchedule>{};
    for (final entry in _blob.schedules.entries) {
      final target = legacyKanjiIdRemap[entry.key] ?? entry.key;
      final schedule = entry.value.withCardId(target);
      final previous = schedules[target];
      if (previous == null || _preferSchedule(schedule, previous)) {
        schedules[target] = schedule;
      }
    }

    final history = [
      for (final entry in _blob.history)
        entry.withCardId(legacyKanjiIdRemap[entry.cardId] ?? entry.cardId),
    ];

    final plan = _blob.dailySessionPlan;
    final seen = <String>{};
    final planIds = <String>[];
    for (final id in plan.cardIds) {
      final target = legacyKanjiIdRemap[id] ?? id;
      if (target.isEmpty || !seen.add(target)) continue;
      planIds.add(target);
    }

    _blob = _blob.copyWith(
      schedules: schedules,
      history: history,
      dailySessionPlan: DailySessionPlan(
        studyDate: plan.studyDate,
        budgetMinutes: plan.budgetMinutes,
        newKanjiPerDay: plan.newKanjiPerDay,
        startOfDay: plan.startOfDay,
        curriculumMode: plan.curriculumMode,
        dayType: plan.dayType,
        reinforcementRun: plan.reinforcementRun,
        newCardTarget: plan.newCardTarget,
        extensionSeconds: plan.extensionSeconds,
        cardIds: planIds,
        completed: plan.completed,
      ),
      placement: PlacementProgress(
        completed: _blob.placement.completed,
        selfAssessment: _blob.placement.selfAssessment,
        estimatedDifficulty: _blob.placement.estimatedDifficulty,
      ),
      kanjiCatalogVersion: legacyKanjiCatalogVersion,
    );
    await _persist();
  }

  /// When two old ids land on one new id, keep the schedule that has actually
  /// been studied.
  bool _preferSchedule(CardSchedule candidate, CardSchedule existing) {
    if (candidate.reviewCount != existing.reviewCount) {
      return candidate.reviewCount > existing.reviewCount;
    }
    return candidate.state != CardLearningState.newCard &&
        existing.state == CardLearningState.newCard;
  }
}

/// The first problem met while reading saved progress.
class _Damage {
  Object? error;
  StackTrace? stack;

  void add(Object error, StackTrace stack) {
    if (this.error != null) return;
    this.error = error;
    this.stack = stack;
  }

  void addDroppedEntry(String kind) {
    add(FormatException('Unreadable $kind.'), StackTrace.current);
  }

  /// Reads one part of the progress. A part that fails falls back alone, so a
  /// bad setting does not take the review schedules with it.
  T part<T>(T fallback, T Function() read) {
    try {
      return read();
    } catch (error, stack) {
      add(error, stack);
      return fallback;
    }
  }
}

class _ProgressBlob {
  const _ProgressBlob({
    this.schedules = const {},
    this.history = const [],
    this.streak = StreakInfo.empty,
    this.settings = const AppSettings(),
    this.dailyNewKanji = DailyNewKanjiProgress.empty,
    this.dailyReviewTime = DailyReviewTime.empty,
    this.dailySessionPlan = DailySessionPlan.empty,
    this.reviewDurations = ReviewDurationModel.empty,
    this.placement = PlacementProgress.empty,
    this.onboarding = OnboardingProgress.empty,
    this.kanjiCatalogVersion = 0,
    this.shakeUndoHintSeen = false,
  });

  final Map<String, CardSchedule> schedules;
  final List<ReviewHistoryEntry> history;
  final StreakInfo streak;
  final AppSettings settings;
  final DailyNewKanjiProgress dailyNewKanji;
  final DailyReviewTime dailyReviewTime;
  final DailySessionPlan dailySessionPlan;
  final ReviewDurationModel reviewDurations;
  final PlacementProgress placement;
  final OnboardingProgress onboarding;

  /// 0 is the previous 250-card catalog. [legacyKanjiCatalogVersion] is the
  /// N5–N1 list, after any id remap has run.
  final int kanjiCatalogVersion;

  /// The shake-to-undo hint has already been shown.
  final bool shakeUndoHintSeen;

  _ProgressBlob copyWith({
    Map<String, CardSchedule>? schedules,
    List<ReviewHistoryEntry>? history,
    StreakInfo? streak,
    AppSettings? settings,
    DailyNewKanjiProgress? dailyNewKanji,
    DailyReviewTime? dailyReviewTime,
    DailySessionPlan? dailySessionPlan,
    ReviewDurationModel? reviewDurations,
    PlacementProgress? placement,
    OnboardingProgress? onboarding,
    int? kanjiCatalogVersion,
    bool? shakeUndoHintSeen,
  }) {
    return _ProgressBlob(
      schedules: schedules ?? this.schedules,
      history: history ?? this.history,
      streak: streak ?? this.streak,
      settings: settings ?? this.settings,
      dailyNewKanji: dailyNewKanji ?? this.dailyNewKanji,
      dailyReviewTime: dailyReviewTime ?? this.dailyReviewTime,
      dailySessionPlan: dailySessionPlan ?? this.dailySessionPlan,
      reviewDurations: reviewDurations ?? this.reviewDurations,
      placement: placement ?? this.placement,
      onboarding: onboarding ?? this.onboarding,
      kanjiCatalogVersion: kanjiCatalogVersion ?? this.kanjiCatalogVersion,
      shakeUndoHintSeen: shakeUndoHintSeen ?? this.shakeUndoHintSeen,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'schedules': {
        for (final entry in schedules.entries) entry.key: entry.value.toJson(),
      },
      'history': history.map((e) => e.toJson()).toList(),
      'streak': streak.toJson(),
      'settings': settings.toJson(),
      'dailyNewKanji': dailyNewKanji.toJson(),
      'dailyReviewTime': dailyReviewTime.toJson(),
      'dailySessionPlan': dailySessionPlan.toJson(),
      'reviewDurations': reviewDurations.toJson(),
      'placement': placement.toJson(),
      'onboarding': onboarding.toJson(),
      'kanjiCatalogVersion': kanjiCatalogVersion,
      'shakeUndoHintSeen': shakeUndoHintSeen,
    };
  }

  factory _ProgressBlob.fromJson(Map<String, dynamic> json, _Damage damage) {
    final rawSchedules = _asStringKeyMap(json['schedules']);
    final schedules = <String, CardSchedule>{};
    if (rawSchedules == null) {
      if (json['schedules'] != null) damage.addDroppedEntry('schedules');
    } else {
      for (final entry in rawSchedules.entries) {
        final value = _asStringKeyMap(entry.value);
        final schedule = value == null ? null : CardSchedule.fromJson(value);
        if (schedule == null || schedule.cardId != entry.key) {
          damage.addDroppedEntry('schedule');
          continue;
        }
        schedules[entry.key] = schedule;
      }
    }

    final rawHistory = json['history'];
    final history = <ReviewHistoryEntry>[];
    if (rawHistory is List) {
      for (final item in rawHistory) {
        final map = _asStringKeyMap(item);
        if (map == null) continue;
        final entry = ReviewHistoryEntry.fromJson(map);
        if (entry != null) history.add(entry);
      }
    }

    return _ProgressBlob(
      schedules: schedules,
      history: history,
      streak: damage.part(
        StreakInfo.empty,
        () => StreakInfo.fromJson(_asStringKeyMap(json['streak'])),
      ),
      settings: damage.part(
        const AppSettings(),
        () => AppSettings.fromJson(_asStringKeyMap(json['settings'])),
      ),
      dailyNewKanji: damage.part(
        DailyNewKanjiProgress.empty,
        () => DailyNewKanjiProgress.fromJson(
          _asStringKeyMap(json['dailyNewKanji']),
        ),
      ),
      dailyReviewTime: damage.part(
        DailyReviewTime.empty,
        () =>
            DailyReviewTime.fromJson(_asStringKeyMap(json['dailyReviewTime'])),
      ),
      dailySessionPlan: damage.part(
        DailySessionPlan.empty,
        () => DailySessionPlan.fromJson(
          _asStringKeyMap(json['dailySessionPlan']),
        ),
      ),
      reviewDurations: damage.part(
        ReviewDurationModel.empty,
        () => ReviewDurationModel.fromJson(json['reviewDurations']),
      ),
      placement: damage.part(
        PlacementProgress.empty,
        () => PlacementProgress.fromJson(_asStringKeyMap(json['placement'])),
      ),
      onboarding: damage.part(
        OnboardingProgress.empty,
        () => OnboardingProgress.fromJson(_asStringKeyMap(json['onboarding'])),
      ),
      kanjiCatalogVersion: damage.part(
        0,
        () => (json['kanjiCatalogVersion'] as num?)?.toInt() ?? 0,
      ),
      shakeUndoHintSeen: damage.part(
        false,
        () => json['shakeUndoHintSeen'] as bool? ?? false,
      ),
    );
  }
}

Map<String, dynamic>? _asStringKeyMap(Object? value) {
  if (value == null) return null;
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return null;
}
