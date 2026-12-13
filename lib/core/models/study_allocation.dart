import 'dart:math' as math;

/// How today's recommended sitting splits between reviews, new kanji and a
/// returning tricky kanji.
///
/// Counts are cards in the sitting. A new or returning kanji is one card,
/// while its seconds include both showings the session reserves: the
/// introduction and the retrieval before the sitting ends. Review seconds are
/// one showing. The durations add up to the sitting's estimate.
///
/// A returning kanji goes through Learn again but is not a new one: it does
/// not count toward the new-kanji allowance.
class StudyAllocation {
  const StudyAllocation({
    this.reviewCards = 0,
    this.reviewSeconds = 0,
    this.newCards = 0,
    this.newSeconds = 0,
    this.returningCards = 0,
    this.returningSeconds = 0,
  });

  static const empty = StudyAllocation();

  final int reviewCards;
  final int reviewSeconds;
  final int newCards;
  final int newSeconds;
  final int returningCards;
  final int returningSeconds;

  /// Sum of the known category durations. A missing estimate contributes
  /// nothing here; [totalKnown] says whether that sum is the whole sitting.
  int get totalSeconds =>
      math.max<int>(reviewSeconds, 0) +
      math.max<int>(newSeconds, 0) +
      math.max<int>(returningSeconds, 0);

  /// False when reviews are waiting and none of them were timed.
  bool get reviewTimeKnown => reviewCards <= 0 || reviewSeconds > 0;

  /// False when new kanji are waiting and none of them were timed.
  bool get newTimeKnown => newCards <= 0 || newSeconds > 0;

  /// False when a kanji is returning and it was not timed.
  bool get returningTimeKnown => returningCards <= 0 || returningSeconds > 0;

  bool get totalKnown =>
      reviewTimeKnown && newTimeKnown && returningTimeKnown;

  /// Widths of the bar segments inside [width]: reviews, new kanji, then a
  /// returning kanji.
  ///
  /// Proportions follow seconds. A category with no time gets no segment. One
  /// that has time keeps at least [minimum] pixels beside others, unless the
  /// bar is too narrow for that. The gaps are left for the caller to paint
  /// between the segments.
  ({double reviews, double fresh, double returning}) segmentWidths({
    required double width,
    double gap = 3,
    double minimum = 8,
  }) {
    const none = (reviews: 0.0, fresh: 0.0, returning: 0.0);
    if (!width.isFinite || width <= 0) return none;

    final seconds = [
      math.max(reviewSeconds, 0),
      math.max(newSeconds, 0),
      math.max(returningSeconds, 0),
    ];
    final present = [
      for (var i = 0; i < seconds.length; i++)
        if (seconds[i] > 0) i,
    ];
    if (present.isEmpty) return none;

    final widths = [0.0, 0.0, 0.0];
    final gaps = math.min(math.max(gap, 0.0) * (present.length - 1), width);
    var available = width - gaps;
    if (available <= 0) return none;

    // Give the floor to any segment too small to see, then share what is
    // left among the others by time.
    final floor = math.min(math.max(minimum, 0.0), available / present.length);
    final sharing = [...present];
    var total = sharing.fold<int>(0, (sum, i) => sum + seconds[i]);
    while (true) {
      final small = [
        for (final i in sharing)
          if (available * seconds[i] / total < floor) i,
      ];
      if (small.isEmpty) break;
      for (final i in small) {
        widths[i] = floor;
        available -= floor;
        total -= seconds[i];
        sharing.remove(i);
      }
    }
    for (final i in sharing) {
      widths[i] = available * seconds[i] / total;
    }
    return (reviews: widths[0], fresh: widths[1], returning: widths[2]);
  }
}
