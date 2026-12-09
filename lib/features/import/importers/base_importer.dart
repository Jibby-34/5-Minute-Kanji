import 'dart:typed_data';

import '../models/import_deck.dart';
import '../models/import_result.dart';
import '../models/import_source.dart';

/// Turns one app's export into [ImportedKanji] records.
///
/// Parsing stays here. Matching those records to the curriculum, previewing
/// them, and writing schedules are shared and do not know which subclass
/// produced the batch. Anki can implement this without those layers changing.
///
/// A file importer reads local input. An API importer may send a token to
/// that source's own API and nothing else. Neither one uploads the user's
/// progress to a third party.
abstract class ProgressImporter {
  const ProgressImporter();

  ImportSource get source;

  String get title;

  /// One line under the title. "Available" or "Coming soon".
  String get statusLabel;

  /// Short line on the source card.
  String get instructions;

  /// Steps shown when the user starts this importer. Falls back to
  /// [instructions] when the card text is enough.
  String get details => instructions;

  bool get isAvailable;

  List<ImportMethod> get methods;

  /// Reads [contents] into normalized kanji progress.
  ///
  /// Throws [ImportException] when the whole payload is unusable. A bad
  /// record inside a usable payload is counted and skipped, not thrown.
  ImportedBatch parse(String contents);

  /// Downloads progress with a source API token.
  ///
  /// The token is used for this call and is not kept. The default refuses,
  /// so a file importer does not need its own implementation.
  Future<ImportedBatch> fetchApi(String token) {
    throw const ImportException('That import does not use an API token.');
  }

  /// Deck names in a local package. Does not classify or import cards.
  Future<List<ImportDeck>> listDecks(Uint8List bytes) {
    throw const ImportException('That import does not read a package.');
  }

  /// Reads a local package and keeps cards from [deckIds] only.
  ///
  /// [fileName] and [deckNames] are preview labels. The bytes are not kept.
  Future<ImportedBatch> parsePackage(
    Uint8List bytes, {
    required Set<String> deckIds,
    String? fileName,
    List<String> deckNames = const [],
  }) {
    throw const ImportException('That import does not read a package.');
  }
}
