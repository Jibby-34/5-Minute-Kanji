import '../core/models/progress.dart';
import '../core/models/start_of_day.dart';

/// Active review time for the current study day.
///
/// [accrued] is time already saved from earlier sittings. This sitting adds
/// only the stretches when the clock is running, so time in the background
/// does not count. A new study day drops the previous total.
///
/// [sessionStudyDay] keeps an open sitting on the day it started. Time after
/// the next boundary still counts toward that day until the sitting is left.
class DailyReviewClock {
  DailyReviewClock({
    required DateTime startedAt,
    required this.startOfDay,
    this.accrued = Duration.zero,
    this.accruedDay,
    this.sessionStudyDay,
  }) : _openStart = startedAt;

  StartOfDay startOfDay;
  Duration accrued;
  DateTime? accruedDay;

  /// Calendar date of the study day this open sitting belongs to.
  ///
  /// Null between sittings, so a later sitting starts on the real day.
  DateTime? sessionStudyDay;

  final List<(DateTime, DateTime)> _closed = [];
  DateTime? _openStart;

  bool get isRunning => _openStart != null;

  void pause(DateTime now) {
    final start = _openStart;
    if (start == null) return;
    if (!now.isBefore(start)) _closed.add((start, now));
    _openStart = null;
  }

  void resume(DateTime now) {
    _openStart ??= now;
  }

  /// Active time added by this sitting, excluding time saved earlier today.
  ///
  /// Uses the same segments as [totalAt]. There is no second timer.
  Duration sittingAt(DateTime now) {
    final sitting = totalAt(now) - _accruedOn(now);
    return sitting.isNegative ? Duration.zero : sitting;
  }

  /// Review time that belongs to the study day containing [now].
  Duration totalAt(DateTime now) {
    var total = _accruedOn(now);
    for (final segment in _closed) {
      total += _overlap(segment.$1, segment.$2, now);
    }
    final open = _openStart;
    if (open != null) total += _overlap(open, now, now);
    return total;
  }

  Duration _accruedOn(DateTime now) {
    final day = accruedDay;
    if (day == null || accrued <= Duration.zero) return Duration.zero;
    final current = sessionStudyDay ?? startOfDay.studyDate(now);
    if (calendarDay(day) != calendarDay(current)) return Duration.zero;
    return accrued;
  }

  Duration _overlap(DateTime start, DateTime end, DateTime now) {
    final pinned = sessionStudyDay;
    final dayStart = pinned == null
        ? startOfDay.startOfStudyDay(now)
        : startOfDay.startOfStudyDate(pinned);
    // An open sitting keeps the minutes after the boundary. The next sitting
    // does not, so its total stops where the new study day begins.
    final dayEnd = pinned == null ? startOfDay.startOfNextStudyDay(now) : null;
    final from = start.isBefore(dayStart) ? dayStart : start;
    var to = end;
    if (dayEnd != null && to.isAfter(dayEnd)) to = dayEnd;
    if (!to.isAfter(from)) return Duration.zero;
    return to.difference(from);
  }
}
