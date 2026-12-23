import '../core/models/card_schedule.dart';
import '../repositories/progress_repository.dart';

/// How far ahead of now a wait may begin before the clock is to blame. Wide
/// enough for any change of time zone.
const Duration clockTolerance = Duration(days: 2);

/// Puts back schedules written while the device clock was ahead.
///
/// After a study session with the date a year out, setting the clock right
/// would leave those kanji due a year from now. Each one keeps its interval,
/// counted from [now] instead.
Future<void> repairFutureSchedules(
  ProgressRepository progress, {
  required DateTime now,
}) async {
  final repaired = [
    for (final schedule in (await progress.getSchedules()).values)
      if (_startsInFuture(schedule, now))
        schedule.copyWith(
          dueAt: now.add(schedule.interval),
          lastReviewedAt: schedule.lastReviewedAt == null ? null : now,
        ),
  ];
  if (repaired.isEmpty) return;
  await progress.saveSchedules(repaired);
}

bool _startsInFuture(CardSchedule schedule, DateTime now) {
  if (schedule.state == CardLearningState.newCard) return false;
  final latest = now.add(clockTolerance);
  final reviewed = schedule.lastReviewedAt;
  if (reviewed != null) return reviewed.isAfter(latest);
  // An import can hold a far due date on purpose, without a matching wait.
  if (schedule.imported) return false;
  return schedule.dueAt.subtract(schedule.interval).isAfter(latest);
}
