import 'dart:math' as math;

/// A card already waiting for another showing in this sitting.
class SpacedFollowUp<T> {
  const SpacedFollowUp(this.card, {required this.dueIn, this.isNew = false});

  final T card;

  /// Cards to show before this one. Zero or less means it is ready now.
  final int dueIn;

  /// The second pass of a kanji introduced in this sitting.
  final bool isNew;
}

/// The order for the rest of a sitting.
class SpacedQueue<T> {
  const SpacedQueue({required this.order, required this.shortfall});

  final List<T> order;

  /// How badly second passes of new kanji are squeezed. Zero when each one
  /// has [NewCardSpacing.secondPassGap] cards in front of it.
  final int shortfall;
}

/// Places new kanji in what is left of a sitting.
///
/// A new kanji is shown twice: the introduction, then a second pass a few
/// cards later. Introductions are spread evenly from each other and from the
/// end. When that leaves too few cards behind the last one for its second
/// pass, they all move earlier, by no more than is needed.
///
/// Only the remaining cards are read, so this can run again after every
/// answer, drop, or addition. An untouched queue keeps the same layout.
class NewCardSpacing {
  const NewCardSpacing();

  /// Cards shown between an introduction and its second pass.
  static const secondPassGap = 3;

  /// [sinceNew] is the number of cards shown since the last introduction, or
  /// since the sitting began.
  SpacedQueue<T> arrange<T>({
    required List<T> reviews,
    required List<T> news,
    List<SpacedFollowUp<T>> followUps = const [],
    int sinceNew = 0,
  }) {
    final waiting = [...followUps]..sort((a, b) => a.dueIn.compareTo(b.dueIn));
    final slots = reviews.length + waiting.length + news.length * 2;
    var best = _layOut(reviews, news, waiting, sinceNew, slots);
    if (news.isEmpty) return best;
    for (var end = slots - 1; end >= 0 && best.shortfall > 0; end--) {
      final next = _layOut(reviews, news, waiting, sinceNew, end);
      if (next.shortfall < best.shortfall) best = next;
    }
    return best;
  }

  /// Fewest of [reviewCount] reviews that space new kanji as well as all of
  /// them do. Trimming a sitting below this would squeeze a second pass.
  int reviewsNeeded({
    required int reviewCount,
    required int newCount,
    List<SpacedFollowUp<Object?>> followUps = const [],
    int sinceNew = 0,
  }) {
    if (newCount == 0 && !followUps.any((card) => card.isNew)) return 0;
    int shortfall(int reviews) => arrange<Object?>(
      reviews: List.filled(reviews, null),
      news: List.filled(newCount, null),
      followUps: followUps,
      sinceNew: sinceNew,
    ).shortfall;

    final target = shortfall(reviewCount);
    for (var count = 0; count < reviewCount; count++) {
      if (shortfall(count) <= target) return count;
    }
    return reviewCount;
  }

  /// Plays the sitting forward with introductions spread evenly up to [end].
  SpacedQueue<T> _layOut<T>(
    List<T> reviews,
    List<T> news,
    List<SpacedFollowUp<T>> followUps,
    int sinceNew,
    int end,
  ) {
    final stretch = (end + sinceNew) / (news.length + 1);
    // Second passes of cards introduced below have no card yet: the sitting
    // queues them once the introduction is done.
    final waiting = <({T? card, int due, bool isNew})>[
      for (final item in followUps)
        (card: item.card, due: item.dueIn, isNew: item.isNew),
    ];
    final order = <T>[];
    var shortfall = 0;
    var nextReview = 0;
    var nextNew = 0;

    for (
      var slot = 0;
      nextReview < reviews.length ||
          nextNew < news.length ||
          waiting.isNotEmpty;
      slot++
    ) {
      final newsLeft = nextNew < news.length;
      // The last review is held back, so the queue never ends on a new kanji.
      final reviewReady = nextReview < reviews.length - (newsLeft ? 1 : 0);
      final newDue =
          newsLeft && slot >= ((nextNew + 1) * stretch).floor() - sinceNew;

      // An introduction whose turn has come goes first. A second pass can wait
      // another card, while a late introduction runs out of cards behind it.
      if (!newDue && waiting.isNotEmpty && waiting.first.due <= slot) {
        final card = waiting.removeAt(0).card;
        if (card != null) order.add(card);
      } else if (newsLeft && (newDue || !reviewReady)) {
        order.add(news[nextNew++]);
        waiting.add((card: null, due: slot + 1 + secondPassGap, isNew: true));
      } else if (reviewReady) {
        order.add(reviews[nextReview++]);
      } else {
        // Nothing is left to put in front of it.
        final early = waiting.removeAt(0);
        final missing = math.max(0, early.due - slot);
        if (early.isNew) shortfall += missing * missing;
        final card = early.card;
        if (card != null) order.add(card);
      }
    }
    return SpacedQueue(order: order, shortfall: shortfall);
  }
}
