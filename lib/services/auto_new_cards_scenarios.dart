import '../core/models/card_schedule.dart';
import 'fsrs_memory.dart';

/// Sample decks for the Auto New Kanji debugger.
///
/// Each one is built from the current moment and holds no real cards. Study
/// time and pace still come from this device.
enum AutoNewCardScenario {
  live,
  empty,
  steady,
  smallBacklog,
  largeBacklog,
  placed;

  String get label => switch (this) {
    AutoNewCardScenario.live => 'Live deck',
    AutoNewCardScenario.empty => 'Nothing learned',
    AutoNewCardScenario.steady => 'Steady learner',
    AutoNewCardScenario.smallBacklog => 'Small backlog',
    AutoNewCardScenario.largeBacklog => 'Large backlog',
    AutoNewCardScenario.placed => 'After placement',
  };

  String get detail => switch (this) {
    AutoNewCardScenario.live => 'Your kanji, read from this device.',
    AutoNewCardScenario.empty => 'A first day with no reviews.',
    AutoNewCardScenario.steady => '150 kanji, 4 to 5 reviews due each day.',
    AutoNewCardScenario.smallBacklog =>
      'The steady learner with 10 reviews overdue.',
    AutoNewCardScenario.largeBacklog =>
      'The steady learner with 80 reviews overdue.',
    AutoNewCardScenario.placed =>
      '300 kanji marked known, first due in 20 to 44 days.',
  };

  List<CardSchedule> schedules(DateTime now) => switch (this) {
    AutoNewCardScenario.live || AutoNewCardScenario.empty => const [],
    AutoNewCardScenario.steady => _steady(now),
    AutoNewCardScenario.smallBacklog => [..._steady(now), ..._overdue(10, now)],
    AutoNewCardScenario.largeBacklog => [..._steady(now), ..._overdue(80, now)],
    AutoNewCardScenario.placed => [
      for (var i = 0; i < 300; i++)
        _review(
          'placed$i',
          interval: 20 + i % 25,
          dueIn: 20 + i % 25,
          now: now,
        ),
    ],
  };

  static List<CardSchedule> _steady(DateTime now) => [
    for (var i = 0; i < 150; i++)
      _review('steady$i', interval: 35, dueIn: i % 35, now: now),
  ];

  static List<CardSchedule> _overdue(int count, DateTime now) => [
    for (var i = 0; i < count; i++)
      _review('overdue$i', interval: 12, dueIn: -3, now: now),
  ];

  static CardSchedule _review(
    String id, {
    required int interval,
    required int dueIn,
    required DateTime now,
  }) {
    final due = now.add(Duration(days: dueIn));
    return CardSchedule(
      cardId: id,
      state: CardLearningState.review,
      reviewCount: 3,
      correctCount: 3,
      incorrectCount: 0,
      dueAt: due,
      interval: Duration(days: interval),
      ease: 2.5,
      lastReviewedAt: due.subtract(Duration(days: interval)),
      stability: interval.toDouble(),
      difficulty: FsrsMemory.seedDifficulty(2.5),
    );
  }
}
