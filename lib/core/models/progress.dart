import 'daily_goal.dart';
import 'curriculum_mode.dart';
import 'notification_settings.dart';
import 'review.dart';
import 'start_of_day.dart';

class ReviewHistoryEntry {
  const ReviewHistoryEntry({
    required this.cardId,
    required this.rating,
    required this.timestamp,
    required this.timeOnCard,
    this.isPractice = false,
  });

  final String cardId;
  final ReviewResult rating;
  final DateTime timestamp;
  final Duration timeOnCard;
  final bool isPractice;

  ReviewHistoryEntry withCardId(String cardId) {
    if (cardId == this.cardId) return this;
    return ReviewHistoryEntry(
      cardId: cardId,
      rating: rating,
      timestamp: timestamp,
      timeOnCard: timeOnCard,
      isPractice: isPractice,
    );
  }

  /// True when both entries are the same recorded answer.
  bool sameAs(ReviewHistoryEntry other) {
    return cardId == other.cardId &&
        rating == other.rating &&
        timestamp == other.timestamp &&
        timeOnCard == other.timeOnCard &&
        isPractice == other.isPractice;
  }

  Map<String, dynamic> toJson() {
    return {
      'cardId': cardId,
      'rating': rating.name,
      'timestamp': timestamp.toIso8601String(),
      'timeOnCardMs': timeOnCard.inMilliseconds,
      'isPractice': isPractice,
    };
  }

  static ReviewHistoryEntry? fromJson(Map<String, dynamic> json) {
    try {
      final rating = switch (json['rating'] as String?) {
        'again' => ReviewResult.again,
        'hard' => ReviewResult.hard,
        'good' => ReviewResult.good,
        _ => null,
      };
      final cardId = json['cardId'] as String?;
      if (cardId == null || rating == null) return null;
      return ReviewHistoryEntry(
        cardId: cardId,
        rating: rating,
        timestamp: DateTime.parse(json['timestamp'] as String),
        timeOnCard: Duration(
          milliseconds: (json['timeOnCardMs'] as num?)?.toInt() ?? 0,
        ),
        isPractice: json['isPractice'] as bool? ?? false,
      );
    } catch (_) {
      return null;
    }
  }
}

class StreakInfo {
  const StreakInfo({
    required this.current,
    this.lastStudyDate,
    this.studyDays = 0,
    this.lastTrickyReturnDate,
  });

  static const empty = StreakInfo(current: 0);

  final int current;
  final DateTime? lastStudyDate;

  /// Study days the user has actually sat down to review, including today
  /// once a sitting has been counted. Not a consecutive streak.
  final int studyDays;

  /// Study date when a tricky kanji last came back as a new card.
  ///
  /// At most one returns on a study date. The rest wait for later days.
  final DateTime? lastTrickyReturnDate;

  StreakInfo copyWith({DateTime? lastTrickyReturnDate}) {
    return StreakInfo(
      current: current,
      lastStudyDate: lastStudyDate,
      studyDays: studyDays,
      lastTrickyReturnDate: lastTrickyReturnDate ?? this.lastTrickyReturnDate,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'current': current,
      'lastStudyDate': lastStudyDate == null ? null : _dateOnly(lastStudyDate!),
      'studyDays': studyDays,
      'lastTrickyReturnDate': lastTrickyReturnDate == null
          ? null
          : _dateOnly(lastTrickyReturnDate!),
    };
  }

  static StreakInfo fromJson(Map<String, dynamic>? json) {
    if (json == null) return empty;
    try {
      final rawDate = json['lastStudyDate'] as String?;
      final lastStudyDate = rawDate == null ? null : DateTime.parse(rawDate);
      final rawReturn = json['lastTrickyReturnDate'] as String?;
      final current = (json['current'] as num?)?.toInt() ?? 0;
      return StreakInfo(
        current: current,
        lastStudyDate: lastStudyDate,
        studyDays:
            (json['studyDays'] as num?)?.toInt() ??
            (lastStudyDate == null ? 0 : current),
        lastTrickyReturnDate: rawReturn == null
            ? null
            : DateTime.parse(rawReturn),
      );
    } catch (_) {
      return empty;
    }
  }

  static String _dateOnly(DateTime date) => calendarDayKey(date);
}

/// How many previously unencountered kanji were introduced on [date].
class DailyNewKanjiProgress {
  const DailyNewKanjiProgress({this.date, this.count = 0});

  static const empty = DailyNewKanjiProgress();

  final DateTime? date;
  final int count;

  /// Stored progress for [now]'s study day. Yesterday's count becomes 0.
  DailyNewKanjiProgress forDay(
    DateTime now, {
    StartOfDay startOfDay = StartOfDay.defaults,
  }) {
    final today = startOfDay.studyDate(now);
    if (date != null && calendarDay(date!) == today) return this;
    return DailyNewKanjiProgress(date: today);
  }

  DailyNewKanjiProgress increment() {
    return DailyNewKanjiProgress(date: date, count: count + 1);
  }

  int remainingAllowance(int dailyLimit) {
    final leftover = dailyLimit - count;
    return leftover < 0 ? 0 : leftover;
  }

  Map<String, dynamic> toJson() {
    return {
      'date': date == null ? null : calendarDayKey(date!),
      'count': count,
    };
  }

  static DailyNewKanjiProgress fromJson(Map<String, dynamic>? json) {
    if (json == null) return empty;
    try {
      final rawDate = json['date'] as String?;
      return DailyNewKanjiProgress(
        date: rawDate == null ? null : DateTime.parse(rawDate),
        count: (json['count'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return empty;
    }
  }
}

/// Active time spent reviewing on one study day.
///
/// Earlier sittings stay in [duration] until the study day changes. Closing
/// the app does not clear it.
class DailyReviewTime {
  const DailyReviewTime({this.date, this.duration = Duration.zero});

  static const empty = DailyReviewTime();

  final DateTime? date;
  final Duration duration;

  /// Stored time for [now]'s study day. A previous day's total becomes zero.
  DailyReviewTime forDay(
    DateTime now, {
    StartOfDay startOfDay = StartOfDay.defaults,
  }) {
    final today = startOfDay.studyDate(now);
    if (date != null && calendarDay(date!) == today) return this;
    return DailyReviewTime(date: today);
  }

  Map<String, dynamic> toJson() {
    return {
      'date': date == null ? null : calendarDayKey(date!),
      'durationMs': duration.inMilliseconds < 0 ? 0 : duration.inMilliseconds,
    };
  }

  static DailyReviewTime fromJson(Map<String, dynamic>? json) {
    if (json == null) return empty;
    try {
      final rawDate = json['date'] as String?;
      final milliseconds = (json['durationMs'] as num?)?.toInt() ?? 0;
      return DailyReviewTime(
        date: rawDate == null ? null : DateTime.parse(rawDate),
        duration: Duration(milliseconds: milliseconds < 0 ? 0 : milliseconds),
      );
    } catch (_) {
      return empty;
    }
  }
}

class AppSettings {
  const AppSettings({
    this.averageSecondsPerCard = 12,
    int? newKanjiPerDay,
    this.dailyStudyMinutes = defaultDailyStudyMinutes,
    this.startOfDay = StartOfDay.defaults,
    this.notifications = NotificationSettings.defaults,
    this.curriculumMode = CurriculumMode.defaultMode,
    this.offerExtraPractice = true,
  }) : customNewKanjiPerDay = newKanjiPerDay;

  /// The allowance every install started with before it followed the study
  /// time. Only used to read older saves.
  static const int legacyDefaultNewKanjiPerDay = 5;
  static const int minNewKanjiPerDay = 0;
  static const int maxNewKanjiPerDay = 50;

  /// Product default. The stored value, not this constant, plans the session.
  static const int defaultDailyStudyMinutes = 5;
  static const int minDailyStudyMinutes = 3;
  static const int maxDailyStudyMinutes = 60;

  final int averageSecondsPerCard;

  /// The fixed new-kanji count the learner chose in Settings. Null lets the
  /// app choose each day from the review forecast.
  final int? customNewKanjiPerDay;

  /// The app chooses how many new kanji each study day brings.
  bool get autoNewKanji => customNewKanjiPerDay == null;

  /// Stored with a day's plan in place of a count while [autoNewKanji] is on.
  static const int autoNewKanjiPlanKey = -1;

  /// Identifies the new-kanji setting a plan was built with, so switching
  /// between automatic and a fixed count rebuilds an unfinished sitting.
  int get newKanjiPlanKey => customNewKanjiPerDay ?? autoNewKanjiPlanKey;

  /// Fixed new kanji a day, or the usual count for [dailyStudyMinutes] when
  /// none was chosen. A backlog of overdue reviews can lower the number
  /// actually planned, without changing this. Not used to plan a day while
  /// [autoNewKanji] is on.
  int get newKanjiPerDay =>
      customNewKanjiPerDay ?? DailyGoal.newKanjiFor(dailyStudyMinutes);

  /// Minutes the normal daily session is planned to fit.
  final int dailyStudyMinutes;

  final StartOfDay startOfDay;
  final NotificationSettings notifications;

  /// How new kanji are ordered. Recommended until the learner chooses another.
  final CurriculumMode curriculumMode;

  /// Whether "Keep going?" is asked after a session when more reviews would
  /// help bring back the usual number of new kanji.
  final bool offerExtraPractice;

  AppSettings copyWith({
    int? averageSecondsPerCard,
    int? newKanjiPerDay,
    int? dailyStudyMinutes,
    StartOfDay? startOfDay,
    NotificationSettings? notifications,
    CurriculumMode? curriculumMode,
    bool? offerExtraPractice,
    bool useAutoNewKanji = false,
  }) {
    return AppSettings(
      averageSecondsPerCard:
          averageSecondsPerCard ?? this.averageSecondsPerCard,
      newKanjiPerDay: newKanjiPerDay != null
          ? clampNewKanjiPerDay(newKanjiPerDay)
          : (useAutoNewKanji ? null : customNewKanjiPerDay),
      dailyStudyMinutes: dailyStudyMinutes == null
          ? this.dailyStudyMinutes
          : clampDailyStudyMinutes(dailyStudyMinutes),
      startOfDay: startOfDay ?? this.startOfDay,
      notifications: notifications ?? this.notifications,
      curriculumMode: curriculumMode ?? this.curriculumMode,
      offerExtraPractice: offerExtraPractice ?? this.offerExtraPractice,
    );
  }

  static int clampNewKanjiPerDay(int value) {
    return value.clamp(minNewKanjiPerDay, maxNewKanjiPerDay);
  }

  static int clampDailyStudyMinutes(int value) {
    return value.clamp(minDailyStudyMinutes, maxDailyStudyMinutes);
  }

  Map<String, dynamic> toJson() {
    return {
      'averageSecondsPerCard': averageSecondsPerCard,
      'newKanjiPerDay': newKanjiPerDay,
      'newKanjiCustom': customNewKanjiPerDay != null,
      'dailyStudyMinutes': dailyStudyMinutes,
      'startOfDayHour': startOfDay.hour,
      'startOfDayMinute': startOfDay.minute,
      'notifications': notifications.toJson(),
      'curriculumMode': curriculumMode.name,
      'offerExtraPractice': offerExtraPractice,
    };
  }

  static AppSettings fromJson(Map<String, dynamic>? json) {
    if (json == null) return const AppSettings();
    final averageSecondsPerCard =
        (json['averageSecondsPerCard'] as num?)?.toInt() ?? 12;
    final storedNewKanji = (json['newKanjiPerDay'] as num?)?.toInt();
    final newKanjiPerDay = clampNewKanjiPerDay(
      storedNewKanji ?? legacyDefaultNewKanjiPerDay,
    );
    final dailyStudyMinutes = json['dailyStudyMinutes'] == null
        ? _minutesFromLegacyNewKanji(
            newKanjiPerDay: newKanjiPerDay,
            averageSecondsPerCard: averageSecondsPerCard,
          )
        : clampDailyStudyMinutes((json['dailyStudyMinutes'] as num).toInt());
    // Older saves did not record who picked the number. The old default and
    // the figure onboarding derived from the study time were automatic.
    final custom =
        json['newKanjiCustom'] as bool? ??
        (storedNewKanji != null &&
            newKanjiPerDay != legacyDefaultNewKanjiPerDay &&
            (json['dailyStudyMinutes'] == null ||
                newKanjiPerDay !=
                    _legacyOnboardingNewKanji(
                      minutes: dailyStudyMinutes,
                      averageSecondsPerCard: averageSecondsPerCard,
                    )));
    return AppSettings(
      averageSecondsPerCard: averageSecondsPerCard,
      newKanjiPerDay: custom ? newKanjiPerDay : null,
      dailyStudyMinutes: dailyStudyMinutes,
      startOfDay: StartOfDay.normalize(
        hour:
            (json['startOfDayHour'] as num?)?.toInt() ?? StartOfDay.defaultHour,
        minute:
            (json['startOfDayMinute'] as num?)?.toInt() ??
            StartOfDay.defaultMinute,
      ),
      notifications: NotificationSettings.fromJson(
        _asStringKeyMap(json['notifications']),
      ),
      curriculumMode: CurriculumMode.fromStorage(
        json['curriculumMode'] as String?,
      ),
      offerExtraPractice: json['offerExtraPractice'] as bool? ?? true,
    );
  }

  /// The allowance onboarding used to derive from a study time.
  static int _legacyOnboardingNewKanji({
    required int minutes,
    required int averageSecondsPerCard,
  }) {
    final perCard = 30 + 3.5 * averageSecondsPerCard;
    var result = 1;
    for (var count = 1; count <= maxNewKanjiPerDay; count++) {
      if ((count * perCard / 60).round() > minutes) break;
      result = count;
    }
    return result;
  }

  /// Older installs stored a time goal only as [newKanjiPerDay].
  ///
  /// The default allowance stays 5 minutes. Anything else is mapped back with
  /// the same low estimate onboarding used: 30s to learn a kanji plus 3.5
  /// reviews at [averageSecondsPerCard].
  static int _minutesFromLegacyNewKanji({
    required int newKanjiPerDay,
    required int averageSecondsPerCard,
  }) {
    if (newKanjiPerDay <= 0 || newKanjiPerDay == legacyDefaultNewKanjiPerDay) {
      return defaultDailyStudyMinutes;
    }
    final seconds = averageSecondsPerCard < 1 ? 12 : averageSecondsPerCard;
    final perCard = 30 + 3.5 * seconds;
    return clampDailyStudyMinutes((newKanjiPerDay * perCard / 60).round());
  }

  static Map<String, dynamic>? _asStringKeyMap(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return null;
  }
}

/// Local calendar date of [instant], at midnight.
///
/// The clock time is discarded. A UTC instant is read in the current local
/// zone, so a stored moment follows the device after a timezone change.
/// Use [StartOfDay.studyDate] for study-day logic.
DateTime calendarDay(DateTime instant) => addCalendarDays(instant, 0);

String calendarDayKey(DateTime date) {
  final day = calendarDay(date);
  final month = day.month.toString().padLeft(2, '0');
  final dayOfMonth = day.day.toString().padLeft(2, '0');
  return '${day.year}-$month-$dayOfMonth';
}
