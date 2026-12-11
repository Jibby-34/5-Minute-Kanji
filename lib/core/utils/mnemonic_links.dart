import '../models/kanji_card.dart';

/// One slice of a mnemonic: plain English, or an English phrase tied to a
/// component.
class MnemonicSegment {
  const MnemonicSegment({required this.text, this.component});

  final String text;
  final KanjiComponent? component;

  bool get isLink => component != null;
}

/// Splits [mnemonic] into plain text and component links.
///
/// A component is linked only when its [KanjiComponent.mnemonicText] occurs
/// as a whole word or phrase. [KanjiComponent.occurrence] chooses which match
/// to use. Overlapping phrases keep the earlier, then longer, match.
List<MnemonicSegment> segmentMnemonic(
  String mnemonic,
  List<KanjiComponent> components,
) {
  final links = resolveMnemonicLinks(mnemonic, components);
  if (links.isEmpty) {
    return [MnemonicSegment(text: mnemonic)];
  }

  final segments = <MnemonicSegment>[];
  var cursor = 0;
  for (final link in links) {
    if (link.start > cursor) {
      segments.add(
        MnemonicSegment(text: mnemonic.substring(cursor, link.start)),
      );
    }
    segments.add(
      MnemonicSegment(
        text: mnemonic.substring(link.start, link.end),
        component: link.component,
      ),
    );
    cursor = link.end;
  }
  if (cursor < mnemonic.length) {
    segments.add(MnemonicSegment(text: mnemonic.substring(cursor)));
  }
  return segments;
}

class MnemonicLink {
  const MnemonicLink({
    required this.component,
    required this.start,
    required this.end,
  });

  final KanjiComponent component;
  final int start;
  final int end;
}

List<MnemonicLink> resolveMnemonicLinks(
  String mnemonic,
  List<KanjiComponent> components,
) {
  final candidates = <_LinkCandidate>[];
  for (var index = 0; index < components.length; index++) {
    final component = components[index];
    final phrase = component.mnemonicText;
    if (phrase == null || phrase.isEmpty) continue;
    final matches = findPhraseOccurrences(mnemonic, phrase);
    final occurrence = component.occurrence;
    if (occurrence < 0 || occurrence >= matches.length) continue;
    final match = matches[occurrence];
    candidates.add(
      _LinkCandidate(
        order: index,
        start: match.start,
        end: match.end,
        component: component,
      ),
    );
  }

  candidates.sort((a, b) {
    final byStart = a.start.compareTo(b.start);
    if (byStart != 0) return byStart;
    final byLength = (b.end - b.start).compareTo(a.end - a.start);
    if (byLength != 0) return byLength;
    return a.order.compareTo(b.order);
  });

  final accepted = <MnemonicLink>[];
  var cursor = 0;
  for (final candidate in candidates) {
    if (candidate.start < cursor) continue;
    accepted.add(
      MnemonicLink(
        component: candidate.component,
        start: candidate.start,
        end: candidate.end,
      ),
    );
    cursor = candidate.end;
  }
  return accepted;
}

class PhraseMatch {
  const PhraseMatch({required this.start, required this.end});

  final int start;
  final int end;
}

/// Whole-word matches of [phrase] in [text]. Matching ignores case and does
/// not match inside a longer word.
///
/// The last word of [phrase] also matches its common English inflections, so
/// a component named `mouth` links `mouths` and one named `person` links
/// `people`. See [phraseWordForms].
List<PhraseMatch> findPhraseOccurrences(String text, String phrase) {
  if (phrase.isEmpty) return const [];
  final pattern = RegExp(_phrasePattern(phrase), caseSensitive: false);
  final matches = <PhraseMatch>[];
  for (final match in pattern.allMatches(text)) {
    if (_touchesWord(text, match.start, before: true)) continue;
    if (_touchesWord(text, match.end, before: false)) continue;
    matches.add(PhraseMatch(start: match.start, end: match.end));
  }
  return matches;
}

String _phrasePattern(String phrase) {
  // Each plain word may be inflected; anything else is matched as written.
  return phrase.splitMapJoin(
    RegExp(r'[A-Za-z]+'),
    onMatch: (match) {
      final forms = phraseWordForms(match.group(0)!).toList()
        // Longest first, so `mouths` wins over `mouth` at the same position.
        ..sort((a, b) => b.length.compareTo(a.length));
      return '(?:${forms.map(RegExp.escape).join('|')})';
    },
    onNonMatch: RegExp.escape,
  );
}

const _irregularForms = <String, List<String>>{
  'person': ['people'],
  'man': ['men'],
  'woman': ['women'],
  'child': ['children'],
  'foot': ['feet'],
  'tooth': ['teeth'],
  'mouse': ['mice'],
  'ox': ['oxen'],
  'goose': ['geese'],
  'die': ['dice'],
  'sheep': ['sheep'],
  'fish': ['fish'],
  'deer': ['deer'],
  'run': ['ran'],
  'stand': ['stood'],
  'sit': ['sat'],
  'eat': ['ate', 'eaten'],
  'fly': ['flew', 'flown'],
  'give': ['gave', 'given'],
  'go': ['went', 'gone'],
  'see': ['saw', 'seen'],
  'speak': ['spoke', 'spoken'],
  'hold': ['held'],
  'cut': ['cut'],
  'shoot': ['shot'],
  'hang': ['hung'],
  'grow': ['grew', 'grown'],
  'sell': ['sold'],
  'say': ['said'],
  'come': ['came'],
  'fall': ['fell', 'fallen'],
  'bend': ['bent'],
  'bind': ['bound'],
  'break': ['broke', 'broken'],
  'lie': ['lay', 'lying'],
  'rise': ['rose', 'risen'],
  'stick': ['stuck'],
  'strike': ['struck'],
  'tie': ['tying'],
  'write': ['wrote', 'written'],
  'leave': ['left'],
  'meet': ['met'],
  'catch': ['caught'],
  'teach': ['taught'],
  'feel': ['felt'],
  'think': ['thought'],
  'fight': ['fought'],
  'buy': ['bought'],
  'bring': ['brought'],
  'spin': ['spun'],
  'dig': ['dug'],
  'hide': ['hid', 'hidden'],
  'draw': ['drew', 'drawn'],
  'throw': ['threw', 'thrown'],
  'wear': ['wore', 'worn'],
  'tear': ['tore', 'torn'],
  'weave': ['wove', 'woven'],
  'shine': ['shone'],
  'begin': ['began', 'begun'],
  'have': ['has', 'had', 'having'],
  'lose': ['lost', 'losing'],
  'forbid': ['forbade', 'forbidden'],
  'make': ['made'],
  'do': ['does', 'did', 'done'],
  'feather': ['feathers'],
};

/// Word forms that a component word links to: the word itself, plurals,
/// possessives, verb endings, and a short list of irregular forms.
Set<String> phraseWordForms(String word) {
  final lower = word.toLowerCase();
  final forms = <String>{
    lower,
    '${lower}s',
    '${lower}es',
    "$lower's",
    "${lower}s'",
    '${lower}ed',
    '${lower}ing',
    ...?_irregularForms[lower],
  };
  final last = lower[lower.length - 1];
  final stem = lower.substring(0, lower.length - 1);
  if (last == 'e') {
    forms.addAll(['${lower}d', '${stem}ing']);
  }
  if (last == 'y' && lower.length > 1 && !_isVowel(stem[stem.length - 1])) {
    forms.addAll(['${stem}ies', '${stem}ied']);
  }
  if (lower.endsWith('fe')) {
    forms.add('${lower.substring(0, lower.length - 2)}ves');
  } else if (last == 'f') {
    forms.add('${stem}ves');
  }
  if (lower.length >= 3 &&
      !_isVowel(last) &&
      !'wxy'.contains(last) &&
      _isVowel(lower[lower.length - 2]) &&
      !_isVowel(lower[lower.length - 3])) {
    forms.addAll(['$lower${last}ed', '$lower${last}ing']);
  }
  return forms;
}

bool _isVowel(String letter) => 'aeiou'.contains(letter);

bool _touchesWord(String text, int index, {required bool before}) {
  final neighbor = before ? index - 1 : index;
  if (neighbor < 0 || neighbor >= text.length) return false;
  return _isWordChar(text.codeUnitAt(neighbor));
}

bool _isWordChar(int codeUnit) {
  final isDigit = codeUnit >= 0x30 && codeUnit <= 0x39;
  final isUpper = codeUnit >= 0x41 && codeUnit <= 0x5a;
  final isLower = codeUnit >= 0x61 && codeUnit <= 0x7a;
  return isDigit || isUpper || isLower;
}

class _LinkCandidate {
  const _LinkCandidate({
    required this.order,
    required this.start,
    required this.end,
    required this.component,
  });

  final int order;
  final int start;
  final int end;
  final KanjiComponent component;
}
