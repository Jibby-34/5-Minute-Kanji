import 'dart:math' as math;

import 'kanji_card.dart';

/// The optional extra reviews offered after the planned sitting.
///
/// [cards] is the exact list studied if the learner keeps going, and every
/// number here is calculated from that list.
class PracticeOffer {
  const PracticeOffer({
    required this.cards,
    required this.estimated,
    this.recallIfStopped,
    this.recallIfPracticed,
    this.overdueCount = 0,
  });

  final List<KanjiCard> cards;

  /// Sum of the per-card time estimates for [cards].
  final Duration estimated;

  /// Average predicted recall of [cards] a day from now without practice,
  /// `0.0`–`1.0`. Null when it could not be calculated.
  final double? recallIfStopped;

  /// The same average if [cards] are reviewed now.
  final double? recallIfPracticed;

  /// How many of [cards] were due before today.
  final int overdueCount;

  int get count => cards.length;

  /// Whole minutes, never shown as zero.
  int get minutes => math.max(1, (estimated.inSeconds / 60).round());

  int? get stoppedPercent => _percent(recallIfStopped);

  int? get practicedPercent => _percent(recallIfPracticed);

  /// Percentage-point gain between the two rounded figures, so the three
  /// numbers on screen always add up. Null unless it is at least one point.
  int? get recallGainPoints {
    final before = stoppedPercent;
    final after = practicedPercent;
    if (before == null || after == null || after <= before) return null;
    return after - before;
  }

  static int? _percent(double? value) {
    if (value == null || !value.isFinite) return null;
    return (value * 100).round();
  }
}
