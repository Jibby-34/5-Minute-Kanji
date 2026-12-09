import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fiveminutekanji/features/import/importers/anki/anki_importer.dart';

/// Packages produced by the installed Anki library, not a hand-built database.
///
/// Regenerate them with Anki's Python:
/// `tool/make_anki_fixtures.py test/fixtures/anki`
void main() {
  Uint8List load(String name) {
    return File('test/fixtures/anki/$name').readAsBytesSync();
  }

  for (final name in [
    'kanji.apkg',
    'kanji-legacy.apkg',
    'collection.colpkg',
    'collection-legacy.colpkg',
  ]) {
    test('$name keeps the kanji card and drops the sentence', () {
      final bytes = load(name);
      final decks = readAnkiDecks(bytes);
      expect(decks.map((deck) => deck.name), contains('Kanji Writing'));

      final kanjiDeck = decks.singleWhere(
        (deck) => deck.name == 'Kanji Writing',
      );
      final batch = readAnkiPackage(
        bytes,
        deckIds: {kanjiDeck.id},
        fileName: name,
        deckNames: const ['Kanji Writing'],
      );
      final sun = batch.kanji.singleWhere((item) => item.character == '日');
      expect(sun.interval, const Duration(days: 21));
      expect(sun.reviewCount, 4);
      expect(sun.dueAt, isNotNull);
      expect(sun.metadata['anki_factor'], isNull);
      expect(batch.kanji.map((item) => item.character), isNot(contains('山')));
      expect(batch.ignoredVocabularyAndRadicals, greaterThan(0));
    });
  }

  test('a real collection package can leave the vocabulary deck out', () {
    final bytes = load('collection.colpkg');
    final decks = readAnkiDecks(bytes);
    expect(
      decks.map((deck) => deck.name),
      containsAll(['Kanji Writing', 'Vocabulary']),
    );
    final writing = decks.singleWhere((deck) => deck.name == 'Kanji Writing');
    final batch = readAnkiPackage(bytes, deckIds: {writing.id});
    expect(batch.kanji.map((item) => item.character), ['日']);
    expect(
      batch.detailLines.any((line) => line.label == 'Cards in other decks'),
      isTrue,
    );
  });
}
