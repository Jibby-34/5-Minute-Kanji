/// A deck inside a packaged import, before any cards are classified.
///
/// The id is the source's own deck id, not a 5-Minute Kanji id.
class ImportDeck {
  const ImportDeck({
    required this.id,
    required this.name,
    required this.cardCount,
  });

  final String id;
  final String name;
  final int cardCount;
}
