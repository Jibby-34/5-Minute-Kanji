import '../../../core/models/kanji_card.dart';
import '../models/imported_kanji.dart';

/// Maps imported characters onto the curriculum.
///
/// The curriculum is the only source of cards. Nothing here creates a kanji,
/// and two imported rows for one character become one match. Anki can use
/// the same matcher once it produces [ImportedKanji].
class KanjiMatcher {
  KanjiMatcher(Iterable<KanjiCard> cards) : _index = _indexCards(cards);

  final Map<String, KanjiCard> _index;

  KanjiMatchResult match(Iterable<ImportedKanji> imported) {
    final chosen = <String, ImportedKanji>{};
    final outsideKeys = <String>{};
    var outside = 0;
    var duplicates = 0;

    for (final item in imported) {
      final key = canonicalKanjiCharacter(item.character);
      if (key == null) continue;
      if (_index[key] == null) {
        if (outsideKeys.add(key)) {
          outside++;
        } else {
          duplicates++;
        }
        continue;
      }
      final previous = chosen[key];
      if (previous == null) {
        chosen[key] = item;
      } else {
        duplicates++;
        if (_prefer(item, previous)) chosen[key] = item;
      }
    }

    final matches = [
      for (final entry in chosen.entries)
        MatchedKanji(card: _index[entry.key]!, imported: entry.value),
    ]..sort((a, b) => a.card.id.compareTo(b.card.id));

    return KanjiMatchResult(
      matches: matches,
      outsideCurriculum: outside,
      duplicateImports: duplicates,
    );
  }
}

class MatchedKanji {
  const MatchedKanji({required this.card, required this.imported});

  final KanjiCard card;
  final ImportedKanji imported;
}

class KanjiMatchResult {
  const KanjiMatchResult({
    required this.matches,
    required this.outsideCurriculum,
    required this.duplicateImports,
  });

  final List<MatchedKanji> matches;
  final int outsideCurriculum;
  final int duplicateImports;
}

/// Canonical form for matching. Trims spacing and variation selectors.
///
/// Variation selectors name a glyph of the same character, so they are
/// removed. Compatibility normalization is not applied: a Kangxi radical
/// and the everyday kanji it resembles stay different characters.
String? canonicalKanjiCharacter(String raw) {
  final stripped = raw.replaceAll(_spacing, '');
  if (stripped.isEmpty) return null;
  final buffer = StringBuffer();
  for (final rune in stripped.runes) {
    if (_isVariationSelector(rune)) continue;
    buffer.writeCharCode(rune);
  }
  final text = buffer.toString();
  if (text.isEmpty) return null;
  return text;
}

final _spacing = RegExp(r'[\s\u00A0\u3000\uFEFF\u200B-\u200D]');

bool _isVariationSelector(int rune) {
  return (rune >= 0xFE00 && rune <= 0xFE0F) ||
      (rune >= 0xE0100 && rune <= 0xE01EF);
}

Map<String, KanjiCard> _indexCards(Iterable<KanjiCard> cards) {
  final index = <String, KanjiCard>{};
  for (final card in cards) {
    final key = canonicalKanjiCharacter(card.character);
    if (key == null) continue;
    index.putIfAbsent(key, () => card);
  }
  return index;
}

bool _prefer(ImportedKanji next, ImportedKanji current) {
  final nextStage = next.srsStage ?? -1;
  final currentStage = current.srsStage ?? -1;
  if (nextStage != currentStage) return nextStage > currentStage;
  if (next.hasUsableScheduling != current.hasUsableScheduling) {
    return next.hasUsableScheduling;
  }
  final nextDue = next.dueAt;
  final currentDue = current.dueAt;
  if (nextDue != null &&
      currentDue != null &&
      !nextDue.isAtSameMomentAs(currentDue)) {
    return nextDue.isAfter(currentDue);
  }
  return false;
}
