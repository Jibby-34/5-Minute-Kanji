import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/features/import/importers/anki/anki_archive.dart';
import 'package:fiveminutekanji/features/import/importers/anki/anki_importer.dart';
import 'package:fiveminutekanji/features/import/importers/anki/anki_scheduler.dart';
import 'package:fiveminutekanji/features/import/models/import_result.dart';
import 'package:fiveminutekanji/features/import/models/import_source.dart';
import 'package:fiveminutekanji/features/import/services/import_service.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_access.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_billing.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_repository.dart';
import 'package:fiveminutekanji/services/curriculum/learned_kanji_backfill.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/anki_fixture.dart';
import 'support/fakes.dart';

void main() {
  const created = 1577836800;

  test('scheduling uses days, seconds, and queues without copying ease', () {
    const scheduler = AnkiScheduler();
    final review = scheduler.toImported(
      character: '日',
      noteId: '1',
      deckName: 'Kanji',
      collectionCreatedSeconds: created,
      card: AnkiScheduleCard(
        id: '1',
        deckId: '1',
        type: 2,
        queue: 2,
        due: 100,
        intervalDays: 21,
        reps: 8,
        lapses: 1,
        modSeconds: 1600000000,
      ),
    );
    expect(review.interval, const Duration(days: 21));
    expect(review.metadata.containsKey('anki_factor'), isFalse);

    final learningSeconds = scheduler.toImported(
      character: '月',
      noteId: '2',
      deckName: 'Kanji',
      collectionCreatedSeconds: created,
      card: const AnkiScheduleCard(
        id: '2',
        deckId: '1',
        type: 1,
        queue: 1,
        due: 1700000000,
        intervalDays: -600,
        reps: 1,
        lapses: 0,
        modSeconds: 0,
      ),
    );
    expect(learningSeconds.interval, const Duration(seconds: 600));
    expect(learningSeconds.isLearning, isTrue);
    expect(learningSeconds.dueAt?.millisecondsSinceEpoch, 1700000000 * 1000);

    final fresh = scheduler.toImported(
      character: '本',
      noteId: '3',
      deckName: 'Kanji',
      collectionCreatedSeconds: created,
      card: const AnkiScheduleCard(
        id: '3',
        deckId: '1',
        type: 0,
        queue: 0,
        due: 12,
        intervalDays: 0,
        reps: 0,
        lapses: 0,
        modSeconds: 0,
      ),
    );
    expect(fresh.interval, isNull);
    expect(fresh.dueAt, isNull);
    expect(fresh.hasUsableScheduling, isFalse);
  });

  Uint8List sample({
    bool schema18 = false,
    bool compress = false,
    bool unicase = false,
  }) {
    final fixture =
        AnkiFixture(created: created, schema18: schema18, unicase: unicase)
          ..deck(1, 'Kanji')
          ..deck(2, 'Vocabulary');
    fixture.note(
      id: 10,
      fields: const ['日', 'sun'],
      fieldNames: const ['Kanji', 'Meaning'],
      cards: const [
        AnkiFixtureCard(
          id: 100,
          type: 2,
          queue: 2,
          due: 100,
          interval: 21,
          reps: 8,
          lapses: 1,
          reviewedAtMillis: 1700000000000,
        ),
        AnkiFixtureCard(
          id: 101,
          ord: 1,
          type: 0,
          queue: 0,
          due: 1,
          interval: 0,
          reps: 0,
        ),
      ],
    );
    fixture.note(
      id: 11,
      fields: const ['日', 'day'],
      cards: const [
        AnkiFixtureCard(id: 110, type: 0, queue: 0, due: 3, interval: 0),
      ],
    );
    fixture.note(
      id: 12,
      fields: const ['月', 'moon'],
      cards: const [
        AnkiFixtureCard(
          id: 120,
          type: 1,
          queue: 1,
          due: 1700000000,
          interval: 0,
          reps: 2,
        ),
      ],
    );
    fixture.note(
      id: 13,
      fields: const ['語', 'language'],
      cards: const [
        AnkiFixtureCard(
          id: 130,
          type: 3,
          queue: 1,
          due: 1700000100,
          interval: 15,
          reps: 6,
        ),
      ],
    );
    fixture.note(
      id: 14,
      fields: const ['本', 'book'],
      cards: const [
        AnkiFixtureCard(id: 140, type: 0, queue: 0, due: 4, interval: 0),
      ],
    );
    fixture.note(
      id: 15,
      fields: const ['人', 'person'],
      cards: const [
        AnkiFixtureCard(
          id: 150,
          type: 2,
          queue: -1,
          due: 40,
          interval: 30,
          reps: 4,
        ),
      ],
    );
    fixture.note(
      id: 16,
      fields: const ['火', 'fire'],
      cards: const [
        AnkiFixtureCard(
          id: 160,
          type: 2,
          queue: -2,
          due: 30,
          interval: 10,
          reps: 3,
        ),
      ],
    );
    fixture.note(
      id: 17,
      notetype: 'Vocabulary',
      notetypeId: 200,
      fieldNames: const ['Expression', 'Meaning'],
      fields: const ['山道', 'mountain path'],
      cards: const [
        AnkiFixtureCard(
          id: 170,
          deckId: 2,
          type: 2,
          queue: 2,
          due: 10,
          interval: 5,
          reps: 2,
        ),
      ],
    );
    fixture.note(
      id: 18,
      notetype: 'Sentence',
      notetypeId: 300,
      fields: const ['山に行きます。', 'I go to the mountain.'],
      cards: const [
        AnkiFixtureCard(
          id: 180,
          type: 2,
          queue: 2,
          due: 12,
          interval: 4,
          reps: 1,
        ),
      ],
    );
    fixture.note(
      id: 19,
      fields: const ['亜', 'asia'],
      cards: const [
        AnkiFixtureCard(
          id: 190,
          type: 2,
          queue: 2,
          due: 20,
          interval: 8,
          reps: 2,
        ),
      ],
    );
    return fixture.apkg(
      compressCollection: compress,
      includeDummyAnki2: compress,
      collectionName: compress ? 'collection.anki21b' : 'collection.anki21',
    );
  }

  ImportService service(MemoryProgressRepository progress) {
    return ImportService(
      kanjiRepository: FakeKanjiRepository([
        testCard('sun', character: '日', keyword: 'sun'),
        testCard('moon', character: '月', keyword: 'moon'),
        testCard('language', character: '語', keyword: 'language'),
        testCard('book', character: '本', keyword: 'book'),
        testCard('person', character: '人', keyword: 'person'),
        testCard('fire', character: '火', keyword: 'fire'),
      ]),
      progressRepository: progress,
      importers: const [AnkiImporter()],
    );
  }

  test(
    'legacy and compressed schema 18 packages expose the same decks',
    () async {
      final legacy = await const AnkiImporter().listDecks(sample());
      final modern = await const AnkiImporter().listDecks(
        sample(schema18: true, compress: true, unicase: true),
      );
      expect(
        legacy.map((deck) => deck.name),
        containsAll(['Kanji', 'Vocabulary']),
      );
      expect(
        modern.map((deck) => deck.name),
        containsAll(['Kanji', 'Vocabulary']),
      );
    },
  );

  test('a package import keeps kanji schedules and drops words', () async {
    final progress = MemoryProgressRepository();
    final preview = await service(progress).previewPackage(
      source: ImportSource.anki,
      bytes: sample(),
      deckIds: const {'1', '2'},
      fileName: 'kanji.apkg',
      deckNames: const ['Kanji', 'Vocabulary'],
    );

    expect(preview.detailLines.map((line) => line.label), contains('File'));
    expect(preview.detailLines.first.value, 'kanji.apkg');
    expect(
      preview.detailLines.map((line) => line.label),
      contains('Vocabulary and sentence cards ignored'),
    );
    final vocab = preview.detailLines.firstWhere(
      (line) => line.label == 'Vocabulary and sentence cards ignored',
    );
    expect(int.parse(vocab.value), greaterThan(0));

    final sun = preview.pending.singleWhere((item) => item.cardId == 'sun');
    expect(sun.schedule.interval, const Duration(days: 21));
    expect(sun.schedule.reviewCount, 8);
    expect(sun.schedule.state, CardLearningState.review);
    expect(
      sun.schedule.dueAt,
      DateTime.fromMillisecondsSinceEpoch(
        created * 1000,
        isUtc: true,
      ).add(const Duration(days: 100)),
    );
    expect(sun.schedule.ease, 2.5);
    expect(sun.imported.metadata['anki_factor'], isNull);

    final moon = preview.pending.singleWhere((item) => item.cardId == 'moon');
    expect(moon.schedule.state, CardLearningState.learning);
    expect(moon.schedule.interval, Duration.zero);
    expect(
      moon.schedule.dueAt,
      DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000, isUtc: true),
    );

    final language = preview.pending.singleWhere(
      (item) => item.cardId == 'language',
    );
    expect(language.schedule.interval, const Duration(days: 15));
    expect(language.imported.isRelearning, isTrue);

    expect(preview.pending.where((item) => item.cardId == 'book'), isEmpty);
    final person = preview.pending.singleWhere(
      (item) => item.cardId == 'person',
    );
    expect(person.schedule.dueAt, AnkiScheduler.notInQueue);
    expect(person.imported.metadata['held'], 'suspended');
    expect(preview.ignoredOutsideCurriculum, 1);

    final result = await service(progress).apply(preview);
    expect(result.imported, preview.pending.length);
    expect(
      LearnedKanjiBackfill.countsAsStudied(
        (await progress.getSchedule('sun'))!,
      ),
      isFalse,
    );
    final access = CurriculumAccess(
      progressRepository: progress,
      repository: MemoryCurriculumRepository(),
      billing: const UnavailableCurriculumBilling(),
    );
    await access.ensureLoaded();
    expect(access.studiedCount, 0);
  });

  test('a repeated import does not reset a kanji', () async {
    final progress = MemoryProgressRepository();
    final bytes = sample();
    final first = await service(progress).previewPackage(
      source: ImportSource.anki,
      bytes: bytes,
      deckIds: const {'1'},
      fileName: 'kanji.apkg',
    );
    await service(progress).apply(first);
    final due = (await progress.getSchedule('sun'))!.dueAt;
    final second = await service(progress).previewPackage(
      source: ImportSource.anki,
      bytes: bytes,
      deckIds: const {'1'},
      fileName: 'kanji.apkg',
    );
    final result = await service(progress).apply(second);
    expect(result.imported, 0);
    expect((await progress.getSchedule('sun'))!.dueAt, due);
    expect((await progress.getSchedules()).length, first.pending.length);
  });

  test('existing reviewed progress is kept', () async {
    final progress = MemoryProgressRepository();
    final kept = DateTime.utc(2026, 12, 1);
    await progress.saveSchedule(
      CardSchedule(
        cardId: 'sun',
        state: CardLearningState.review,
        reviewCount: 4,
        correctCount: 4,
        incorrectCount: 0,
        dueAt: DateTime.utc(2026, 12, 20),
        interval: const Duration(days: 19),
        ease: 2.5,
        lastReviewedAt: kept,
        consecutiveGoodCount: 2,
        introducedAsKnown: false,
        imported: false,
      ),
    );
    final preview = await service(progress).previewPackage(
      source: ImportSource.anki,
      bytes: sample(),
      deckIds: const {'1'},
    );
    expect(preview.pending.where((item) => item.cardId == 'sun'), isEmpty);
    await service(progress).apply(preview);
    final schedule = (await progress.getSchedule('sun'))!;
    expect(schedule.dueAt, DateTime.utc(2026, 12, 20));
    expect(schedule.reviewCount, 4);
    expect(schedule.imported, isFalse);
  });

  test('invalid packages are rejected without reading media', () {
    expect(
      () => const AnkiArchive().collectionBytes(
        Uint8List.fromList(const [1, 2, 3]),
      ),
      throwsA(isA<ImportException>()),
    );
    final empty = Uint8List.fromList(
      ZipEncoder().encode(
        Archive()..addFile(ArchiveFile('media', 2, [123, 125])),
      ),
    );
    expect(
      () => const AnkiArchive().collectionBytes(empty),
      throwsA(
        isA<ImportException>().having(
          (error) => error.message,
          'message',
          "That package doesn't contain an Anki collection.",
        ),
      ),
    );

    final slipped = AnkiFixture()..deck(1, 'Kanji');
    slipped.note(
      id: 1,
      fields: const ['日', 'sun'],
      cards: const [AnkiFixtureCard(id: 1, interval: 1, due: 1, reps: 1)],
    );
    final traversal = slipped.apkg(pathTraversal: true);
    expect(
      () => const AnkiArchive().collectionBytes(traversal),
      throwsA(isA<ImportException>()),
    );

    final db = (AnkiFixture()..deck(1, 'Kanji')).sqliteBytes();
    final media = Uint8List(100000);
    final wrapped = Uint8List.fromList(
      ZipEncoder().encode(
        Archive()
          ..addFile(ArchiveFile('collection.anki21', db.length, db))
          ..addFile(ArchiveFile('0', media.length, media)),
      ),
    );
    expect(const AnkiArchive().collectionBytes(wrapped), db);

    final broken = Uint8List.fromList(
      ZipEncoder().encode(
        Archive()..addFile(ArchiveFile('collection.anki21', 12, Uint8List(12))),
      ),
    );
    expect(
      () => readAnkiDecks(broken),
      throwsA(
        isA<ImportException>().having(
          (error) => error.message,
          'message',
          isNot(contains('collection.anki21')),
        ),
      ),
    );
  });

  test('a large mixed collection still finds the kanji note', () {
    final fixture = AnkiFixture()..deck(1, 'Mixed');
    for (var i = 0; i < 200; i++) {
      fixture.note(
        id: 1000 + i,
        notetype: 'Vocabulary',
        notetypeId: 9,
        fields: ['単語$i', 'word $i'],
        cards: [
          AnkiFixtureCard(id: 5000 + i, type: 2, queue: 2, due: 1, interval: 1),
        ],
      );
    }
    fixture.note(
      id: 7,
      fields: const ['日', 'sun'],
      cards: const [
        AnkiFixtureCard(id: 7, type: 2, queue: 2, due: 3, interval: 9, reps: 2),
      ],
    );
    final batch = readAnkiPackage(
      fixture.apkg(),
      deckIds: const {'1'},
      fileName: 'large.colpkg',
    );
    expect(batch.kanji.map((item) => item.character), ['日']);
    expect(batch.ignoredVocabularyAndRadicals, 200);
    expect(
      batch.detailLines
          .firstWhere((line) => line.label == 'Notes examined')
          .value,
      '201',
    );
  });

  test('an empty collection and an unsupported schema are reported', () {
    final empty = AnkiFixture()..deck(1, 'Kanji');
    final decks = readAnkiDecks(empty.apkg());
    expect(decks, hasLength(1));
    expect(decks.single.cardCount, 0);
    final batch = readAnkiPackage(empty.apkg(), deckIds: const {'1'});
    expect(batch.kanji, isEmpty);

    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}anki-unsupported-${DateTime.now().microsecondsSinceEpoch}.db',
    );
    final db = sqlite3.open(file.path);
    db.execute('CREATE TABLE foo (id integer)');
    db.close();
    final bytes = file.readAsBytesSync();
    file.deleteSync();
    final wrapped = Uint8List.fromList(
      ZipEncoder().encode(
        Archive()
          ..addFile(ArchiveFile('collection.anki2', bytes.length, bytes)),
      ),
    );
    expect(
      () => readAnkiDecks(wrapped),
      throwsA(
        isA<ImportException>().having(
          (error) => error.message,
          'message',
          "This Anki export uses a collection format this app can't read yet.",
        ),
      ),
    );
  });
}
