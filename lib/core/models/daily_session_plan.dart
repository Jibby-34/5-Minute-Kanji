import 'curriculum_mode.dart';
import 'progress.dart';
import 'start_of_day.dart';
import 'study_day_type.dart';

/// The recommended queue for one study day.
///
/// Frozen until the study day, start of day, or curriculum mode changes, or
/// Settings clears it. Time budget and new-kanji allowance rebuild an
/// unfinished sitting so it matches the new goal; once [completed] they wait
/// for the next study day. [dayType] is chosen with the queue and stays with
/// it, so later reviews do not switch the day. Cards left out of [cardIds]
/// stay eligible; they are not failed, skipped, or rescheduled.
class DailySessionPlan {
  const DailySessionPlan({
    this.studyDate,
    this.budgetMinutes = 0,
    this.newKanjiPerDay = 0,
    this.startOfDay = StartOfDay.defaults,
    this.curriculumMode = CurriculumMode.defaultMode,
    this.allowsNewKanji = true,
    this.dayType = StudyDayType.normal,
    this.reinforcementRun = 0,
    this.newCardTarget,
    this.extensionSeconds,
    this.cardIds = const [],
    this.completed = false,
  });

  static const empty = DailySessionPlan();

  final DateTime? studyDate;
  final int budgetMinutes;

  /// The fixed count this queue was built with, or
  /// [AppSettings.autoNewKanjiPlanKey] when the app chose it.
  final int newKanjiPerDay;
  final StartOfDay startOfDay;

  /// The learning order this queue was built with.
  final CurriculumMode curriculumMode;

  /// False when the queue was built after the free trial had blocked new kanji.
  ///
  /// Buying the full version makes today's plan stop matching, so the next
  /// load can include new kanji again. Older saves omit the field and stay
  /// open to new kanji.
  final bool allowsNewKanji;

  /// Normal or Reinforcement for this plan. Older saves omit it and stay
  /// on a Normal Day.
  final StudyDayType dayType;

  /// Reinforcement Days planned in a row, up to and including this one. On a
  /// Normal Day, how many led up to it. Zero on older saves.
  final int reinforcementRun;

  /// Today's new-kanji target, chosen automatically or from a fixed count
  /// after the overdue adjustment. Fixed with the queue so it does not move
  /// as reviews are cleared. Older saves omit it.
  final int? newCardTarget;

  /// Seconds past the daily goal this queue was allowed to use for its new
  /// and learning cards. Kept with the plan, so a sitting that is left and
  /// reopened still has them. Older saves omit it.
  final int? extensionSeconds;

  final List<String> cardIds;
  final bool completed;

  bool matches({
    required DateTime studyDate,
    required int budgetMinutes,
    required int newKanjiPerDay,
    required StartOfDay startOfDay,
    CurriculumMode curriculumMode = CurriculumMode.defaultMode,
    bool allowsNewKanji = true,
    bool ignoreStudyLoad = false,
  }) {
    final stored = this.studyDate;
    if (stored == null) return false;
    if (calendarDay(stored) != calendarDay(studyDate)) return false;
    if (this.startOfDay != startOfDay) return false;
    if (this.curriculumMode != curriculumMode) return false;
    if (this.allowsNewKanji != allowsNewKanji) return false;
    if (ignoreStudyLoad) return true;
    return this.budgetMinutes == budgetMinutes &&
        this.newKanjiPerDay == newKanjiPerDay;
  }

  DailySessionPlan copyWith({bool? completed}) {
    return DailySessionPlan(
      studyDate: studyDate,
      budgetMinutes: budgetMinutes,
      newKanjiPerDay: newKanjiPerDay,
      startOfDay: startOfDay,
      curriculumMode: curriculumMode,
      allowsNewKanji: allowsNewKanji,
      dayType: dayType,
      reinforcementRun: reinforcementRun,
      newCardTarget: newCardTarget,
      extensionSeconds: extensionSeconds,
      cardIds: cardIds,
      completed: completed ?? this.completed,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'studyDate': studyDate == null ? null : calendarDayKey(studyDate!),
      'budgetMinutes': budgetMinutes,
      'newKanjiPerDay': newKanjiPerDay,
      'startOfDayHour': startOfDay.hour,
      'startOfDayMinute': startOfDay.minute,
      'curriculumMode': curriculumMode.name,
      'allowsNewKanji': allowsNewKanji,
      'dayType': dayType.name,
      if (reinforcementRun > 0) 'reinforcementRun': reinforcementRun,
      if (newCardTarget != null) 'newCardTarget': newCardTarget,
      if (extensionSeconds != null) 'extensionSeconds': extensionSeconds,
      'cardIds': cardIds,
      'completed': completed,
    };
  }

  static DailySessionPlan fromJson(Map<String, dynamic>? json) {
    if (json == null) return empty;
    try {
      final rawDate = json['studyDate'] as String?;
      final rawIds = json['cardIds'];
      final ids = <String>[];
      if (rawIds is List) {
        for (final id in rawIds) {
          if (id is String && id.isNotEmpty) ids.add(id);
        }
      }
      return DailySessionPlan(
        studyDate: rawDate == null ? null : DateTime.parse(rawDate),
        budgetMinutes: (json['budgetMinutes'] as num?)?.toInt() ?? 0,
        newKanjiPerDay: (json['newKanjiPerDay'] as num?)?.toInt() ?? 0,
        startOfDay: StartOfDay.normalize(
          hour:
              (json['startOfDayHour'] as num?)?.toInt() ??
              StartOfDay.defaultHour,
          minute:
              (json['startOfDayMinute'] as num?)?.toInt() ??
              StartOfDay.defaultMinute,
        ),
        curriculumMode: CurriculumMode.fromStorage(
          json['curriculumMode'] as String?,
        ),
        allowsNewKanji: json['allowsNewKanji'] as bool? ?? true,
        dayType: StudyDayType.fromStorage(json['dayType'] as String?),
        reinforcementRun: (json['reinforcementRun'] as num?)?.toInt() ?? 0,
        newCardTarget: (json['newCardTarget'] as num?)?.toInt(),
        extensionSeconds: (json['extensionSeconds'] as num?)?.toInt(),
        cardIds: ids,
        completed: json['completed'] as bool? ?? false,
      );
    } catch (_) {
      return empty;
    }
  }
}
