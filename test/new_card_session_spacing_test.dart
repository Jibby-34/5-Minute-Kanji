import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/progress.dart';
import 'package:fiveminutekanji/core/models/review.dart';
import 'package:fiveminutekanji/core/models/study_phase.dart';
import 'package:fiveminutekanji/features/review/review_controller.dart';
import 'package:fiveminutekanji/services/due_card_selector.dart';
import 'package:fiveminutekanji/services/srs_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  final start = DateTime(2026, 9, 2, 8);

  CardSchedule dueReview(String id) => CardSchedule(
    cardId: id,
    state: CardLearningState.review,
    reviewCount: 4,
    correctCount: 4,
    incorrectCount: 0,
    dueAt: start,
    interval: const Duration(days: 7),
    ease: 2.5,
    lastReviewedAt: start.subtract(const Duration(days: 7)),
    consecutiveGoodCount: 4,
  );

  /// Studies a whole sitting and returns the cards in the order shown.
  ///
  /// New kanji are `n`, reviews `r`, and leftover due reviews `x`.
  Future<List<String>> study({
    required int reviews,
    required int news,
    required int Function(int shown) seconds,
    bool Function(int shown, String id)? miss,
    int leftovers = 0,
    int minutes = 3,
    bool planned = true,
  }) async {
    final due = [for (var i = 0; i < reviews; i++) 'r$i'];
    final fresh = [for (var i = 0; i < news; i++) 'n$i'];
    final extra = [for (var i = 0; i < leftovers; i++) 'x$i'];
    final schedules = {
      for (final id in [...due, ...extra]) id: dueReview(id),
      for (final id in fresh) id: CardSchedule.fresh(id, start),
    };
    var now = start;
    final controller = ReviewController(
      progressRepository: MemoryProgressRepository(
        settings: AppSettings(dailyStudyMinutes: minutes),
        schedules: schedules,
      ),
      srsEngine: const SrsEngine(),
      cards: planned
          ? const DueCardSelector().arrangeSession(
              existing: due.map(testCard).toList(),
              news: fresh.map(testCard).toList(),
            )
          : [...due, ...fresh].map(testCard).toList(),
      config: ReviewSessionConfig(duration: Duration(minutes: minutes)),
      startTime: start,
      clock: () => now,
      schedules: schedules,
      extraDueReviews: extra.map(testCard).toList(),
    );

    final shown = <String>[];
    while (!controller.isComplete) {
      expect(shown.length, lessThan(300), reason: 'the sitting never ends');
      final id = controller.current!.id;
      now = now.add(Duration(seconds: seconds(shown.length)));
      if (controller.phase == StudyPhase.learn) {
        controller.beginPractice();
        await controller.completePractice();
      } else {
        controller.submit();
        await controller.rate(
          miss?.call(shown.length, id) ?? false
              ? ReviewResult.again
              : ReviewResult.good,
        );
      }
      shown.add(id);
    }
    return shown;
  }

  /// Cards shown between the introduction and the second pass of each kanji.
  void expectSpaced(List<String> shown, {required int news}) {
    for (var i = 0; i < news; i++) {
      final intro = shown.indexOf('n$i');
      final second = shown.indexOf('n$i', intro + 1);
      expect(intro, isNonNegative, reason: 'n$i was never shown: $shown');
      expect(second - intro - 1, greaterThanOrEqualTo(3), reason: '$shown');
    }
  }

  final paces = <String, int Function(int)>{
    'on pace': (_) => 18,
    'very slow': (_) => 80,
    'very fast': (_) => 4,
    'slow then fast': (shown) => shown < 4 ? 80 : 4,
    'fast then slow': (shown) => shown < 4 ? 4 : 80,
  };

  for (final MapEntry(key: label, value: seconds) in paces.entries) {
    test('second passes keep their gap in a sitting that is $label', () async {
      for (final news in [1, 2, 3, 5]) {
        for (final reviews in [3, 4, 6, 10]) {
          for (final leftovers in [0, 8]) {
            final shown = await study(
              reviews: reviews,
              news: news,
              leftovers: leftovers,
              seconds: seconds,
            );
            expectSpaced(shown, news: news);
          }
        }
      }
    });
  }

  test(
    'a queue handed over with new kanji last is spaced on opening',
    () async {
      final shown = await study(
        reviews: 6,
        news: 2,
        seconds: (_) => 18,
        planned: false,
      );
      expectSpaced(shown, news: 2);
    },
  );

  test('missed reviews do not squeeze a second pass', () async {
    for (final news in [1, 2, 4]) {
      for (final every in [2, 3]) {
        final missed = <String>{};
        final shown = await study(
          reviews: 8,
          news: news,
          seconds: (_) => 40,
          miss: (shown, id) =>
              id.startsWith('r') && shown % every == 0 && missed.add(id),
        );
        expectSpaced(shown, news: news);
      }
    }
  });

  test(
    'a slow sitting still drops the reviews spacing does not need',
    () async {
      final shown = await study(reviews: 12, news: 1, seconds: (_) => 60);
      expect(
        shown.where((id) => id.startsWith('r')).toSet().length,
        lessThan(12),
      );
    },
  );
}
