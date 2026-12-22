/// How many minutes a day the user wants the normal session planned around.
///
/// Stored as [AppSettings.dailyStudyMinutes]. The automatic new-kanji count
/// is chosen to keep reviews within it.
class DailyGoal {
  const DailyGoal(this.minutes);

  static const recommended = DailyGoal(5);

  /// Offered as one-tap choices. Anything else goes through Custom.
  static const presets = [
    DailyGoal(5),
    DailyGoal(10),
    DailyGoal(15),
    DailyGoal(20),
    DailyGoal(30),
  ];

  static const int minCustomMinutes = 3;
  static const int maxCustomMinutes = 30;

  final int minutes;

  /// Suggested fixed new kanji a day for each study time, before any
  /// reduction for overdue reviews. The automatic count does not use it.
  static const Map<int, int> _newKanjiByMinutes = {5: 3, 10: 5, 15: 7, 20: 10};

  /// The suggested fixed new kanji a day for [minutes].
  ///
  /// Times between the listed goals are interpolated. Shorter ones scale down
  /// from the 5-minute figure and longer ones continue the 15-to-20 slope.
  static int newKanjiFor(int minutes) {
    final points = _newKanjiByMinutes.entries.toList();
    final first = points.first;
    if (minutes <= first.key) {
      final scaled = (first.value * minutes / first.key).round();
      return scaled < 1 ? 1 : scaled;
    }
    var low = points[points.length - 2];
    var high = points.last;
    for (var i = 1; i < points.length; i++) {
      if (minutes <= points[i].key) {
        low = points[i - 1];
        high = points[i];
        break;
      }
    }
    final slope = (high.value - low.value) / (high.key - low.key);
    return (low.value + (minutes - low.key) * slope).round();
  }

  String get label => '$minutes minutes';

  @override
  bool operator ==(Object other) =>
      other is DailyGoal && minutes == other.minutes;

  @override
  int get hashCode => minutes.hashCode;

  @override
  String toString() => 'DailyGoal($minutes)';
}
