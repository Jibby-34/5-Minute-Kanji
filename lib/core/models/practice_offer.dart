import 'dart:math' as math;

import 'kanji_card.dart';

/// How many new kanji the next study day is expected to bring.
class NewKanjiTomorrow {
  const NewKanjiTomorrow({
    required this.usual,
    required this.ifStopped,
    required this.ifPracticed,
    this.catchUpShare = 0,
  });

  /// The normal count for the learner's daily goal.
  final int usual;

  /// The count if nothing more is studied today.
  final int ifStopped;

  /// The count if the offered reviews are studied now.
  final int ifPracticed;

  /// One round of practice is enough to bring more new kanji tomorrow. With
  /// a lot left to review, it can take several.
  bool get practiceAddsKanji => ifPracticed > ifStopped;

  /// Part of the overdue work holding new kanji back that the offered
  /// reviews clear, `0.0`–`1.0`.
  final double catchUpShare;

  /// What practice adds, in whole percent and never below one.
  ///
  /// The extra new kanji as a share of [usual] when [practiceAddsKanji],
  /// and otherwise [catchUpShare], which grows with every round. The two mean
  /// different things, so the screen captions them differently.
  int get boostPercent {
    final share = practiceAddsKanji
        ? (ifPracticed - ifStopped) / usual
        : catchUpShare;
    return math.max(1, (share * 100).round());
  }
}

/// The optional extra reviews offered after a sitting.
///
/// [cards] is the exact list studied if the learner keeps going, and every
/// number here is calculated from that list.
class PracticeOffer {
  const PracticeOffer({
    required this.cards,
    required this.estimated,
    required this.newKanji,
  });

  final List<KanjiCard> cards;

  /// Sum of the per-card time estimates for [cards].
  final Duration estimated;

  final NewKanjiTomorrow newKanji;

  int get count => cards.length;

  /// Whole minutes, never shown as zero.
  int get minutes => math.max(1, (estimated.inSeconds / 60).round());
}
