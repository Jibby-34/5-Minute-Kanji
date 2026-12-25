import 'package:fiveminutekanji/services/new_card_spacing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const spacing = NewCardSpacing();
  const gap = NewCardSpacing.secondPassGap;

  List<String> names(String prefix, int count) => [
    for (var i = 0; i < count; i++) '$prefix$i',
  ];

  /// Order of a fresh sitting, as R and N.
  String layout(int reviews, int news) => spacing
      .arrange(reviews: names('r', reviews), news: names('n', news))
      .order
      .map((id) => id[0].toUpperCase())
      .join();

  test('new kanji sit evenly between each other and the end', () {
    expect(layout(6, 1), 'RRRNRRR');
    // Second passes fill part of each stretch once the sitting is under way.
    expect(layout(20, 2), 'RRRRRRRRNRRRRRRNRRRRRR');
  });

  test('a short sitting moves new kanji forward to protect the end', () {
    expect(layout(1, 1), 'NR');
    expect(layout(3, 1), 'NRRR');
    expect(layout(4, 1), 'RNRRR');
  });

  test('no queue with a review in it ends on a new kanji', () {
    for (var reviews = 1; reviews <= 30; reviews++) {
      for (var news = 1; news <= 12; news++) {
        final order = layout(reviews, news);
        expect(order.endsWith('R'), isTrue, reason: order);
        expect(order.length, reviews + news);
      }
    }
  });

  test('every second pass gets its gap whenever three cards can fill it', () {
    for (var reviews = 0; reviews <= 30; reviews++) {
      for (var news = 1; news <= 12; news++) {
        final result = spacing.arrange(
          reviews: names('r', reviews),
          news: names('n', news),
        );
        // Each other new kanji can also stand between two showings.
        if (reviews + news - 1 >= gap) {
          expect(result.shortfall, 0, reason: '$reviews reviews, $news new');
        }
      }
    }
  });

  test('laying the queue out again after each card changes nothing', () {
    final first = spacing
        .arrange(reviews: names('r', 12), news: names('n', 2))
        .order;
    var reviews = names('r', 12);
    for (var shown = 1; first[shown - 1] != 'n0'; shown++) {
      reviews = reviews.sublist(1);
      final again = spacing.arrange(
        reviews: reviews,
        news: names('n', 2),
        sinceNew: shown,
      );
      expect(again.order, first.sublist(shown));
    }
  });

  test('a waiting second pass is held until its turn', () {
    final result = spacing.arrange(
      reviews: names('r', 5),
      news: const <String>[],
      followUps: const [SpacedFollowUp('back', dueIn: 2, isNew: true)],
    );
    expect(result.order, ['r0', 'r1', 'back', 'r2', 'r3', 'r4']);
  });

  test('only the reviews that hold a gap open are needed', () {
    expect(spacing.reviewsNeeded(reviewCount: 10, newCount: 0), 0);
    expect(spacing.reviewsNeeded(reviewCount: 10, newCount: 1), gap);
    expect(spacing.reviewsNeeded(reviewCount: 10, newCount: 5), 0);
    expect(
      spacing.reviewsNeeded(
        reviewCount: 10,
        newCount: 0,
        followUps: const [SpacedFollowUp(null, dueIn: 2, isNew: true)],
      ),
      2,
    );
  });
}
