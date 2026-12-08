import '../core/models/card_schedule.dart';
import '../core/models/progress.dart';
import '../core/models/start_of_day.dart';
import '../repositories/progress_repository.dart';
import 'srs_engine.dart';

/// Brings back at most one tricky kanji for [now]'s study date.
///
/// Cards that finish their rest on the same day line up. The one that has
/// been waiting longest comes back today. The others stay tricky until a
/// later day.
Future<Map<String, CardSchedule>> applyTrickyReturns({
  required SrsEngine engine,
  required ProgressRepository progress,
  required DateTime now,
  StartOfDay startOfDay = StartOfDay.defaults,
}) async {
  final schedules = Map<String, CardSchedule>.from(
    await progress.getSchedules(),
  );
  final streak = await progress.getStreak();
  final today = startOfDay.studyDate(now);
  final returnedToday =
      streak.lastTrickyReturnDate != null &&
      calendarDay(streak.lastTrickyReturnDate!) == calendarDay(today);
  final revived = engine.reviveDueTricky(
    schedules: schedules.values,
    studyDays: streak.studyDays,
    now: now,
    alreadyReturnedToday: returnedToday,
  );
  if (revived.isEmpty) return schedules;
  await progress.saveSchedules(revived);
  await progress.saveStreak(streak.copyWith(lastTrickyReturnDate: today));
  for (final schedule in revived) {
    schedules[schedule.cardId] = schedule;
  }
  return schedules;
}

/// Days until a tricky kanji comes back, including the one-per-day line.
Future<int> trickyDaysRemaining({
  required SrsEngine engine,
  required ProgressRepository progress,
  required CardSchedule schedule,
  required DateTime now,
  StartOfDay startOfDay = StartOfDay.defaults,
}) async {
  final schedules = await progress.getSchedules();
  final streak = await progress.getStreak();
  final today = startOfDay.studyDate(now);
  final returnedToday =
      streak.lastTrickyReturnDate != null &&
      calendarDay(streak.lastTrickyReturnDate!) == calendarDay(today);
  final current = schedules[schedule.cardId] ?? schedule;
  return engine.daysUntilTrickyReturn(
    current,
    schedules: schedules.values,
    studyDays: streak.studyDays,
    alreadyReturnedToday: returnedToday,
  );
}
