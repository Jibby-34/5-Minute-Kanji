@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';

import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/review.dart';
import 'package:fiveminutekanji/features/import/importers/anki/anki_importer.dart';
import 'package:fiveminutekanji/features/import/importers/wanikani/wanikani_importer.dart';
import 'package:fiveminutekanji/features/import/models/import_source.dart';
import 'package:fiveminutekanji/features/import/models/imported_kanji.dart';
import 'package:fiveminutekanji/features/import/services/srs_import_migrator.dart';
import 'package:fiveminutekanji/features/review/review_controller.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_access.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_billing.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_repository.dart';
import 'package:fiveminutekanji/services/fsrs_memory.dart';
import 'package:fiveminutekanji/services/srs_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/anki_fixture.dart';
import 'support/fakes.dart';
import 'support/learner_simulation.dart';

/// Decks in a bad state when they arrive: long abandoned, full of leeches, or
/// moved into filtered decks to cope.
void main() {
  const migrator = SrsImportMigrator();
  final now = DateTime.utc(2026, 5, 4, 12);

  ImportedKanji wanikani(int stage, DateTime due) => const WaniKaniImporter()
      .parse(
        jsonEncode({
          'subjects': [
            {
              'id': 1,
              'object': 'kanji',
              'data': {'characters': '日'},
            },
          ],
          'assignments': [
            {
              'object': 'assignment',
              'data': {
                'subject_id': 1,
                'subject_type': 'kanji',
                'srs_stage': stage,
                'available_at': due.toUtc().toIso8601String(),
              },
            },
          ],
        }),
      )
      .kanji
      .single;

  ImportedKanji leech(String character, {int lapses = 9}) => ImportedKanji(
    character: character,
    source: ImportSource.anki,
    interval: const Duration(days: 4),
    dueAt: SrsImportMigrator.burnedNotDue,
    reviewCount: 60,
    metadata: {'held': 'suspended', 'lapses': '$lapses'},
  );

  test('a mature WaniKani kanji keeps the memory its stage stands for', () {
    double stability(int stage) => FsrsMemory.memoryOf(
      migrator.scheduleFor(cardId: 'a', incoming: wanikani(stage, now))!,
    )!.stability;

    expect(stability(8), closeTo(120, 1));
    expect(stability(5), closeTo(7, 0.1));

    final due = migrator.scheduleFor(cardId: 'a', incoming: wanikani(8, now))!;
    expect(FsrsMemory.retrievabilityOf(due, now), closeTo(0.9, 0.001));
    // Not back within days, which is what buried mature learners.
    final next = const SrsEngine().schedule(
      current: due,
      result: ReviewResult.good,
      now: now,
    );
    expect(next.interval.inDays, greaterThan(120));
  });

  test('a mature WaniKani account does not grow a backlog', () async {
    final learner = LearnerSimulation(catalogSize: 1200);
    for (var i = 0; i < 1000; i++) {
      final id = learner.cards[i].id;
      learner.progress.schedules[id] = migrator.scheduleFor(
        cardId: id,
        incoming: wanikani(8, learner.at(i % 120)),
      )!;
    }
    await learner.run(0, 60);
    printOnFailure(learner.report('mature'));
    expect(learner.largestBacklog, lessThan(100));
    expect(learner.reinforcementDays, lessThan(5));
    expect(learner.newKanji, greaterThan(30));
  });

  test('a card in a filtered Anki deck keeps its real due date', () {
    final fixture = AnkiFixture()
      ..deck(1, 'Kanji')
      ..deck(9, 'Catch up');
    void note(int id, String kanji, {required int queue, required int due}) =>
        fixture.note(
          id: id,
          fields: [kanji, 'meaning'],
          fieldNames: const ['Kanji', 'Meaning'],
          cards: [
            AnkiFixtureCard(
              id: id * 10,
              deckId: 9,
              type: queue == 1 ? 3 : 2,
              queue: queue,
              due: due,
              odue: 100,
              odid: 1,
              interval: 21,
              reps: 8,
            ),
          ],
        );
    note(1, '日', queue: 2, due: -99990);
    note(2, '月', queue: 1, due: 1700000000);
    final kanji = {
      for (final item in readAnkiPackage(
        fixture.apkg(),
        deckIds: const {'1'},
      ).kanji)
        item.character: item,
    };

    expect(kanji['日']!.dueAt, DateTime.utc(2020, 1, 1 + 100));
    expect(
      kanji['月']!.dueAt,
      DateTime.fromMillisecondsSinceEpoch(1700000000000, isUtc: true),
    );
  });

  group('suspended leeches', () {
    test('rest as tricky, other suspended kanji stay out', () {
      CardSchedule from(int lapses) => migrator.scheduleFor(
        cardId: 'a',
        incoming: leech('日', lapses: lapses),
      )!;
      expect(from(8).isTricky, isTrue);
      expect(from(7).isTricky, isFalse);
      expect(from(7).dueAt, SrsImportMigrator.burnedNotDue);
    });

    test('wait behind a kanji missed in the app', () {
      final here = CardSchedule.fresh('z', now).copyWith(
        state: CardLearningState.review,
        incorrectCount: 8,
        trickyAtStudyDay: 10,
      );
      final revived = const SrsEngine().reviveDueTricky(
        schedules: [
          migrator.scheduleFor(cardId: 'a', incoming: leech('日'))!,
          here,
        ],
        studyDays: 20,
        now: now,
      );
      expect(revived.single.cardId, 'z');
    });

    test('a pile of them comes back a little at a time', () async {
      final learner = LearnerSimulation(minutes: 3, catalogSize: 600);
      for (final card in learner.cards.take(300)) {
        learner.progress.schedules[card.id] = migrator.scheduleFor(
          cardId: card.id,
          incoming: leech(card.character),
        )!;
      }
      await learner.run(0, 60);
      printOnFailure(learner.report('leeches'));
      final left = learner.progress.schedules.values
          .where((schedule) => schedule.isTricky)
          .length;
      expect(left, inInclusiveRange(240, 255));
      expect(learner.longestDrySpell, lessThanOrEqualTo(5));
      expect(learner.averageSittingMinutes, lessThanOrEqualTo(3 * 1.4));
    });

    test('coming back does not use the free trial', () async {
      final progress = MemoryProgressRepository(
        schedules: {
          'a': const SrsEngine().reviveIfReady(
            migrator.scheduleFor(cardId: 'a', incoming: leech('日'))!,
            studyDays: 7,
            now: now,
          )!,
        },
      );
      final access = CurriculumAccess(
        progressRepository: progress,
        repository: MemoryCurriculumRepository(
          record: CurriculumRecord(
            studiedIds: {for (var i = 0; i < 40; i++) 'used$i'},
            backfillCompleted: true,
          ),
        ),
        billing: const UnavailableCurriculumBilling(),
      );
      await access.ensureLoaded();
      expect(access.canLearnNewKanji, isFalse);
      final controller = ReviewController(
        progressRepository: progress,
        srsEngine: const SrsEngine(),
        curriculumAccess: access,
        config: const ReviewSessionConfig(
          duration: Duration(minutes: 5),
          maxCards: 1,
        ),
        cards: [testCard('a')],
        startTime: now,
        clock: () => now,
        schedules: Map.of(progress.schedules),
      );
      addTearDown(controller.dispose);
      expect(controller.current?.id, 'a');
      controller.beginPractice();
      await controller.completePractice();

      expect(progress.schedules['a']!.state, CardLearningState.learning);
      expect(access.studiedCount, 40);
    });
  });
}
