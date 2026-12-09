import 'dart:isolate';
import 'dart:typed_data';

import '../../models/import_deck.dart';
import '../../models/import_result.dart';
import '../../models/import_source.dart';
import '../../models/imported_kanji.dart';
import '../../services/kanji_matcher.dart';
import '../base_importer.dart';
import 'anki_archive.dart';
import 'anki_card_classifier.dart';
import 'anki_database.dart';
import 'anki_scheduler.dart';

/// Anki `.apkg` and `.colpkg` progress.
///
/// The package is read on this device. Media is ignored. Scheduling is copied
/// onto [ImportedKanji] and the shared matcher decides which characters exist
/// in this app.
class AnkiImporter extends ProgressImporter {
  const AnkiImporter();

  @override
  ImportSource get source => ImportSource.anki;

  @override
  String get title => 'Anki';

  @override
  String get statusLabel => 'Available';

  @override
  String get instructions =>
      'Choose an .apkg or .colpkg export. Only individual kanji cards are imported.';

  @override
  String get details =>
      'Export from Anki with scheduling included. '
      '5-Minute Kanji imports individual kanji-writing progress. '
      'Vocabulary and sentence cards are ignored, even when they contain kanji.';

  @override
  bool get isAvailable => true;

  @override
  List<ImportMethod> get methods => const [ImportMethod.archiveFile];

  @override
  ImportedBatch parse(String contents) {
    throw const ImportException('Choose an Anki .apkg or .colpkg file.');
  }

  @override
  Future<List<ImportDeck>> listDecks(Uint8List bytes) {
    return Isolate.run(() => readAnkiDecks(bytes));
  }

  @override
  Future<ImportedBatch> parsePackage(
    Uint8List bytes, {
    required Set<String> deckIds,
    String? fileName,
    List<String> deckNames = const [],
  }) {
    return Isolate.run(
      () => readAnkiPackage(
        bytes,
        deckIds: deckIds,
        fileName: fileName,
        deckNames: deckNames,
      ),
    );
  }
}

List<ImportDeck> readAnkiDecks(Uint8List bytes) {
  return _collection(bytes).decks;
}

ImportedBatch readAnkiPackage(
  Uint8List bytes, {
  required Set<String> deckIds,
  String? fileName,
  List<String> deckNames = const [],
}) {
  final data = _collection(bytes);
  return _batch(
    data,
    deckIds: deckIds,
    fileName: fileName,
    deckNames: deckNames.isEmpty
        ? [
            for (final deck in data.decks)
              if (deckIds.contains(deck.id)) deck.name,
          ]
        : deckNames,
  );
}

AnkiCollectionData _collection(Uint8List bytes) {
  final sqlite = const AnkiArchive().collectionBytes(bytes);
  return const AnkiDatabaseReader().read(sqlite);
}

ImportedBatch _batch(
  AnkiCollectionData data, {
  required Set<String> deckIds,
  String? fileName,
  required List<String> deckNames,
}) {
  final scheduler = const AnkiScheduler();
  final deckNameById = {for (final deck in data.decks) deck.id: deck.name};
  final chosen = <String, ImportedKanji>{};
  final chosenCard = <String, AnkiScheduleCard>{};
  var recognizedCards = 0;
  var vocabularyCards = 0;
  var uncertainCards = 0;
  var otherDeckCards = 0;

  for (final note in data.notes) {
    final selected = [
      for (final card in note.cards)
        if (deckIds.contains(card.deckId)) card,
    ];
    otherDeckCards += note.cards.length - selected.length;
    if (selected.isEmpty) continue;

    final classification = classifyAnkiNote(
      note.fields,
      notetypeName: note.notetypeName,
    );
    switch (classification.kind) {
      case AnkiNoteClass.vocabularyOrSentence:
        vocabularyCards += selected.length;
      case AnkiNoteClass.uncertain:
        uncertainCards += selected.length;
      case AnkiNoteClass.kanji:
        recognizedCards += selected.length;
        final character = classification.character;
        if (character == null) break;
        var best = selected.first;
        for (final card in selected.skip(1)) {
          best = scheduler.prefer(card, best);
        }
        final imported = scheduler.toImported(
          character: character,
          noteId: note.id,
          deckName: deckNameById[best.deckId] ?? '',
          card: best,
          collectionCreatedSeconds: data.createdSeconds,
        );
        final key = canonicalKanjiCharacter(character) ?? character;
        final previous = chosen[key];
        if (previous == null) {
          chosen[key] = imported;
          chosenCard[key] = best;
          break;
        }
        final winner = scheduler.prefer(best, chosenCard[key]!);
        if (identical(winner, best)) {
          chosen[key] = imported;
          chosenCard[key] = best;
        }
    }
  }

  final kanji = chosen.values.toList();
  var withScheduling = 0;
  for (final item in kanji) {
    if (item.hasUsableScheduling) withScheduling++;
  }
  final withoutScheduling = kanji.length - withScheduling;
  final file = (fileName == null || fileName.trim().isEmpty)
      ? 'Anki package'
      : fileName.trim();
  final decks = deckNames.isEmpty ? 'None selected' : deckNames.join(', ');

  return ImportedBatch(
    kanji: kanji,
    ignoredVocabularyAndRadicals: vocabularyCards,
    malformedCount: data.malformed,
    detailLines: [
      ImportStatLine('File', file),
      ImportStatLine('Decks', decks),
      ImportStatLine('Notes examined', '${data.notesExamined}'),
      ImportStatLine('Cards examined', '${data.cardsExamined}'),
      ImportStatLine('Kanji cards recognized', '$recognizedCards'),
      ImportStatLine(
        'Vocabulary and sentence cards ignored',
        '$vocabularyCards',
      ),
      ImportStatLine('Uncertain cards left out', '$uncertainCards'),
      if (otherDeckCards > 0)
        ImportStatLine('Cards in other decks', '$otherDeckCards'),
      ImportStatLine('With a schedule', '$withScheduling'),
      ImportStatLine('Without a schedule', '$withoutScheduling'),
    ],
  );
}
