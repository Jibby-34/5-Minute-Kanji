/// Plain text and field shapes for Anki notes.
///
/// Classification uses the text a learner would see. HTML, furigana, and
/// sound tags are removed first so a reading does not turn one kanji into a
/// vocabulary word.
library;

enum AnkiFieldKind {
  empty,
  singleKanji,
  meaningOrReading,
  vocabulary,
  sentence,
  uncertain,
}

class AnkiPlainField {
  const AnkiPlainField({
    required this.name,
    required this.plain,
    required this.kind,
    this.character,
  });

  final String name;
  final String plain;
  final AnkiFieldKind kind;

  /// The one kanji this field studies, when [kind] is [AnkiFieldKind.singleKanji].
  final String? character;
}

AnkiPlainField classifyAnkiField(String name, String raw) {
  final plain = ankiPlainText(raw);
  final kind = _kind(plain);
  return AnkiPlainField(
    name: name,
    plain: plain,
    kind: kind.kind,
    character: kind.character,
  );
}

/// Visible text of one Anki field.
String ankiPlainText(String raw) {
  var text = raw;
  text = text.replaceAll(_sound, '');
  text = text.replaceAllMapped(_clozeMarker, (match) => match.group(1) ?? '');
  text = text.replaceAll(_rt, '');
  text = text.replaceAll(_rp, '');
  text = text.replaceAll(_break, '\n');
  text = text.replaceAll(_blockEnd, '\n');
  text = text.replaceAll(_cellEnd, '\n');
  text = text.replaceAll(_tag, '');
  text = _decodeEntities(text);
  return text.replaceAll('\u00a0', ' ').replaceAll('\u3000', ' ').trim();
}

bool isKanjiRune(int rune) {
  return (rune >= 0x3400 && rune <= 0x4DBF) ||
      (rune >= 0x4E00 && rune <= 0x9FFF) ||
      (rune >= 0xF900 && rune <= 0xFAFF) ||
      (rune >= 0x20000 && rune <= 0x2A6DF) ||
      (rune >= 0x2A700 && rune <= 0x2B73F) ||
      (rune >= 0x2B740 && rune <= 0x2B81F) ||
      (rune >= 0x2B820 && rune <= 0x2CEAF) ||
      (rune >= 0x2CEB0 && rune <= 0x2EBEF) ||
      (rune >= 0x30000 && rune <= 0x3134F);
}

bool isKanaRune(int rune) {
  return (rune >= 0x3040 && rune <= 0x30FF) ||
      rune == 0x30FC ||
      rune == 0x30FB ||
      (rune >= 0xFF66 && rune <= 0xFF9D);
}

final _sound = RegExp(r'\[sound:[^\]]*\]', caseSensitive: false);
final _clozeMarker = RegExp(r'\{\{c\d+::(.*?)(?:::[^}]*)?\}\}', dotAll: true);
final _rt = RegExp(r'<rt\b[^>]*>.*?</rt>', caseSensitive: false, dotAll: true);
final _rp = RegExp(r'<rp\b[^>]*>.*?</rp>', caseSensitive: false, dotAll: true);
final _break = RegExp(r'<br\s*/?>', caseSensitive: false);
final _blockEnd = RegExp(r'</(div|p|li|tr|h[1-6])>', caseSensitive: false);
final _cellEnd = RegExp(r'</t[dh]>', caseSensitive: false);
final _tag = RegExp(r'<[^>]+>');
final _reading = RegExp(r'[(（\[][^)）\]]{0,24}[)）\]]');
final _entity = RegExp(r'&(#x[0-9a-fA-F]+|#\d+|amp|lt|gt|quot|nbsp|apos);');

({AnkiFieldKind kind, String? character}) _kind(String plain) {
  if (plain.isEmpty) return (kind: AnkiFieldKind.empty, character: null);
  final lines = plain
      .split(RegExp(r'[\r\n]+'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  if (lines.isEmpty) return (kind: AnkiFieldKind.empty, character: null);
  if (lines.any(_isSentence)) {
    return (kind: AnkiFieldKind.sentence, character: null);
  }
  if (lines.any(_isVocabulary)) {
    return (kind: AnkiFieldKind.vocabulary, character: null);
  }

  final characters = <String>{};
  var single = true;
  for (final line in lines) {
    final character = _singleKanji(line);
    if (character != null) {
      characters.add(character);
      continue;
    }
    if (!_isReadingOrMeaning(line)) single = false;
  }
  if (single && characters.length == 1) {
    return (kind: AnkiFieldKind.singleKanji, character: characters.single);
  }
  if (characters.length > 1 || plain.runes.any(isKanjiRune)) {
    return (kind: AnkiFieldKind.uncertain, character: null);
  }
  return (kind: AnkiFieldKind.meaningOrReading, character: null);
}

bool _isSentence(String line) {
  if (RegExp(r'[。！？!?]').hasMatch(line)) return true;
  final words = line.split(RegExp(r'\s+')).where((word) => word.isNotEmpty);
  return words.length > 8;
}

bool _isVocabulary(String line) {
  if (_singleKanji(line) != null) return false;
  final kanji = line.runes.where(isKanjiRune).length;
  if (kanji == 0) return false;
  return kanji >= 2 ||
      line.runes.any(isKanaRune) ||
      line.runes.any(_isWordMark) ||
      line.runes.any(_isDigit);
}

bool _isReadingOrMeaning(String line) {
  return line.runes.every((rune) => !isKanjiRune(rune));
}

/// Characters this field offers as the thing to write.
///
/// A character counts when the line is that character, optionally with a
/// reading or a short gloss after a dash. A character glued to kana, to
/// another kanji, or to a repetition mark such as 々 is a word and does not
/// count. A sentence that merely begins with a character does not count
/// either. Example lines that follow the character are ignored. If the
/// field starts with a word, nothing later in the field is the answer.
Set<String> ankiAnswerKanji(String plain) {
  final found = <String>{};
  for (final line in _lines(plain)) {
    final scan = _scanLine(line);
    if (scan.kind == _LineKind.skip) continue;
    if (scan.kind == _LineKind.word) return found;
    found.addAll(scan.characters);
  }
  return found;
}

List<String> _lines(String plain) {
  return plain
      .split(RegExp(r'[\r\n]+'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
}

enum _LineKind { skip, answer, word }

({_LineKind kind, Set<String> characters}) _scanLine(String line) {
  final stripped = line.replaceFirst(_leadingMarks, '');
  final token = _leadingToken(stripped);
  if (token != null) {
    if (_isSingleKanjiToken(token) && _lineIsKanjiAnswer(line)) {
      return (kind: _LineKind.answer, characters: {token});
    }
    if (line.runes.any(isKanjiRune)) {
      return (kind: _LineKind.word, characters: const {});
    }
    return (kind: _LineKind.skip, characters: const {});
  }
  if (!line.runes.any(isKanjiRune)) {
    return (kind: _LineKind.skip, characters: const {});
  }
  final labeled = _labeledKanji(line);
  if (labeled != null) {
    return (kind: _LineKind.answer, characters: {labeled});
  }
  return (kind: _LineKind.word, characters: const {});
}

/// One kanji named by a short label, as in `mountain → 山`.
///
/// A sentence, or a line that also contains a word, does not qualify.
String? _labeledKanji(String line) {
  if (_isSentence(line)) return null;
  final singles = <String>{};
  for (final token in _kanjiKanaTokens(line)) {
    if (_isSingleKanjiToken(token)) {
      singles.add(token);
      continue;
    }
    if (token.runes.any(isKanjiRune)) return null;
  }
  if (singles.length != 1) return null;
  final words = line
      .split(RegExp(r'\s+'))
      .where((word) => word.runes.any(_isLatin))
      .length;
  // A digit-plus-kanji line such as 3人 is a word, not a label for that kanji.
  if (words == 0 || words > 6) return null;
  return singles.single;
}

/// The whole line is one character, or that character plus a short gloss.
///
/// `山 (やま) — mountain` qualifies. `徐々に` and `私 うっかり` do not: the
/// character is only the start of a word or a sentence.
bool _lineIsKanjiAnswer(String line) {
  final head = line.split(RegExp(r'\s*[-–—:：⇒→>/|]+\s*')).first.trim();
  return _singleKanji(head) != null;
}

String? _leadingToken(String line) {
  final runes = line.runes.toList();
  var index = 0;
  while (index < runes.length && _isIgnorable(runes[index])) {
    index++;
  }
  if (index >= runes.length) return null;
  if (!_isClusterRune(runes[index])) return null;
  final start = index;
  while (index < runes.length && _isClusterRune(runes[index])) {
    index++;
  }
  return String.fromCharCodes(runes.sublist(start, index));
}

Iterable<String> _kanjiKanaTokens(String line) sync* {
  final runes = line.runes.toList();
  var index = 0;
  while (index < runes.length) {
    if (!_isClusterRune(runes[index])) {
      index++;
      continue;
    }
    final start = index;
    while (index < runes.length && _isClusterRune(runes[index])) {
      index++;
    }
    yield String.fromCharCodes(runes.sublist(start, index));
  }
}

bool _isSingleKanjiToken(String token) {
  final runes = token.runes.toList();
  return runes.length == 1 && isKanjiRune(runes.single);
}

bool _isClusterRune(int rune) {
  return isKanjiRune(rune) || isKanaRune(rune) || _isWordMark(rune);
}

/// Repetition and closing marks that belong to the word they follow.
bool _isWordMark(int rune) {
  return rune == 0x3003 ||
      rune == 0x3005 ||
      rune == 0x3006 ||
      rune == 0x3007 ||
      rune == 0x303B;
}

bool _isIgnorable(int rune) => rune <= 32;

bool _isDigit(int rune) {
  return (rune >= 0x30 && rune <= 0x39) || (rune >= 0xFF10 && rune <= 0xFF19);
}

bool _isLatin(int rune) {
  return (rune >= 0x41 && rune <= 0x5A) || (rune >= 0x61 && rune <= 0x7A);
}

final _leadingMarks = RegExp(r'''^[\s【「『（(\[\{＊*・>→⇒:：/|\\\-–—~～]+''');

/// One kanji, optionally beside a short reading or a short English label.
String? _singleKanji(String line) {
  final stripped = _stripReadings(line).replaceAll(RegExp(r'\s+'), ' ').trim();
  if (stripped.isEmpty ||
      stripped.runes.any(_isWordMark) ||
      stripped.runes.any(_isDigit)) {
    return null;
  }
  final kanji = stripped.runes.where(isKanjiRune).toList();
  if (kanji.length != 1) return null;
  final rest = String.fromCharCodes(
    stripped.runes.where((rune) => rune != kanji.single),
  ).trim();
  if (rest.isEmpty) return String.fromCharCode(kanji.single);
  if (rest.runes.any((rune) => isKanjiRune(rune) || isKanaRune(rune))) {
    return null;
  }
  final words = rest
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .length;
  if (words > 3 || rest.length > 24) return null;
  return String.fromCharCode(kanji.single);
}

String _stripReadings(String line) {
  return line.replaceAllMapped(_reading, (match) {
    final inner = match.group(0) ?? '';
    final body = inner.substring(1, inner.length - 1);
    if (body.runes.any(isKanjiRune)) return inner;
    return ' ';
  });
}

String _decodeEntities(String text) {
  return text.replaceAllMapped(_entity, (match) {
    final token = match.group(1) ?? '';
    return switch (token) {
      'amp' => '&',
      'lt' => '<',
      'gt' => '>',
      'quot' => '"',
      'apos' => "'",
      'nbsp' => ' ',
      _ when token.startsWith('#x') => _codePoint(
        int.tryParse(token.substring(2), radix: 16),
      ),
      _ when token.startsWith('#') => _codePoint(
        int.tryParse(token.substring(1)),
      ),
      _ => match.group(0) ?? '',
    };
  });
}

String _codePoint(int? value) {
  if (value == null || value < 0 || value > 0x10FFFF) return '';
  return String.fromCharCode(value);
}
