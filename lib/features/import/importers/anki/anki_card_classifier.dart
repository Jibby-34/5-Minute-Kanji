import 'anki_text.dart';

/// Whether a note is one kanji, a word or sentence, or too unclear to import.
enum AnkiNoteClass { kanji, vocabularyOrSentence, uncertain }

class AnkiClassification {
  const AnkiClassification(this.kind, [this.character]);

  final AnkiNoteClass kind;

  /// Set only when [kind] is [AnkiNoteClass.kanji].
  final String? character;
}

/// Decides from field text. A deck the user called "kanji writing" is not
/// enough: a vocabulary note in that deck is still rejected.
///
/// A note studies one kanji when a single character is the answer: a field
/// named Kanji or Character, or the character alone on the front or the back
/// while the other side is a keyword. Stories, readings, dictionary lines,
/// and sentences do not supply that character. A word card is still a word
/// card when the word happens to be one character.
///
/// Uncertain notes are excluded. A word or sentence is never accepted just
/// because a kanji character appears in it.
AnkiClassification classifyAnkiNote(
  List<AnkiPlainField> fields, {
  String notetypeName = '',
}) {
  final live = [
    for (final field in fields)
      if (field.kind != AnkiFieldKind.empty) field,
  ];
  if (live.isEmpty) return const AnkiClassification(AnkiNoteClass.uncertain);

  if (live.any(_isStudiedWord)) {
    return const AnkiClassification(AnkiNoteClass.vocabularyOrSentence);
  }

  final slots = [
    for (final field in live)
      if (_isKanjiTargetName(field.name)) field,
  ];
  if (slots.isNotEmpty) return _fromAnswers(slots);

  // A kana word such as タンコブ is the thing being studied. A kanji that
  // shows up in its sentence or dictionary form is not a separate card.
  if (live.any(_isKanaVocabulary)) {
    return const AnkiClassification(AnkiNoteClass.vocabularyOrSentence);
  }
  // Word, Expression, and Key are the studied word. One character there is
  // still that word. A note type named for kanji study can keep it.
  if (!_notetypeIsKanjiStudy(notetypeName) && live.any(_isCharacterWord)) {
    return const AnkiClassification(AnkiNoteClass.vocabularyOrSentence);
  }

  final content = [
    for (final field in live)
      if (_canSupplyAnswer(field.name, notetypeName)) field,
  ];
  final fromContent = _fromAnswers(content);
  final contentHasAnswer = _answers(content).isNotEmpty;
  if (fromContent.kind != AnkiNoteClass.uncertain || contentHasAnswer) {
    return fromContent;
  }

  if (live.any(
    (field) =>
        !_isNarrativeName(field.name) &&
        (field.kind == AnkiFieldKind.vocabulary ||
            field.kind == AnkiFieldKind.sentence),
  )) {
    return const AnkiClassification(AnkiNoteClass.vocabularyOrSentence);
  }
  if (_notetypeIsWordStudy(notetypeName)) {
    return const AnkiClassification(AnkiNoteClass.vocabularyOrSentence);
  }
  return const AnkiClassification(AnkiNoteClass.uncertain);
}

/// One shared character is a kanji note. Several are too ambiguous.
/// A slot or answer field that is only a word is a vocabulary note.
AnkiClassification _fromAnswers(List<AnkiPlainField> fields) {
  final characters = _answers(fields);
  if (characters.length == 1) {
    return AnkiClassification(AnkiNoteClass.kanji, characters.single);
  }
  if (characters.length > 1) {
    return const AnkiClassification(AnkiNoteClass.uncertain);
  }
  if (fields.any(
    (field) =>
        field.kind == AnkiFieldKind.vocabulary ||
        field.kind == AnkiFieldKind.sentence,
  )) {
    return const AnkiClassification(AnkiNoteClass.vocabularyOrSentence);
  }
  return const AnkiClassification(AnkiNoteClass.uncertain);
}

Set<String> _answers(Iterable<AnkiPlainField> fields) {
  return {for (final field in fields) ...ankiAnswerKanji(field.plain)};
}

/// The expression, the sentence, or a front/back that is itself a word.
///
/// A keyword on the front does not match: that side has no word in it.
/// A back that starts with one kanji and then lists examples does not match
/// either, because the answer is the character.
bool _isStudiedWord(AnkiPlainField field) {
  if (!_isStudiedItemName(field.name)) return false;
  if (field.kind != AnkiFieldKind.vocabulary &&
      field.kind != AnkiFieldKind.sentence) {
    return false;
  }
  if (ankiAnswerKanji(field.plain).isNotEmpty) return false;
  final text = field.plain.trimLeft();
  return !text.startsWith('[') && !text.startsWith('{');
}

bool _isKanjiTargetName(String name) {
  if (_isSupportName(name) || _isContextName(name)) return false;
  final text = _normalizeName(name);
  const exact = {'kanji', 'character', 'characters', '漢字', '字', '文字', 'glyph'};
  if (exact.contains(text)) return true;
  return text.contains('kanji') ||
      text.contains('character') ||
      text.contains('漢字');
}

bool _isKanaVocabulary(AnkiPlainField field) {
  if (!_isWordHeadName(field.name)) return false;
  final plain = field.plain.trim();
  if (!plain.runes.any(isKanaRune)) return false;
  return ankiAnswerKanji(plain).isEmpty;
}

bool _isCharacterWord(AnkiPlainField field) {
  if (!_isWordHeadName(field.name)) return false;
  return ankiAnswerKanji(field.plain).length == 1;
}

bool _canSupplyAnswer(String name, String notetypeName) {
  if (_isSupportName(name) || _isContextName(name)) return false;
  if (_isWordHeadName(name) && !_notetypeIsKanjiStudy(notetypeName)) {
    return false;
  }
  return true;
}

bool _isContextName(String name) {
  final text = _normalizeName(name);
  const markers = [
    'sentence',
    'definition',
    'dictionary',
    'grammar',
    'explanation',
    'reading',
    'furigana',
    'pitch',
    'audio',
    'picture',
    'image',
    'frequency',
    'accent',
    'translation',
    'glossary',
    'notes',
  ];
  return markers.any(text.contains);
}

bool _isWordHeadName(String name) {
  if (_isSupportName(name)) return false;
  final text = _normalizeName(name);
  const heads = {'word', 'key', 'phrase', 'term', '単語', '言葉'};
  if (heads.contains(text)) return true;
  return text.contains('expression');
}

bool _notetypeIsKanjiStudy(String name) {
  final text = name.toLowerCase();
  return text.contains('kanji') ||
      text.contains('heisig') ||
      text.contains('rtk') ||
      text.contains('kanjidamage');
}

bool _isStudiedItemName(String name) {
  if (_isSupportName(name)) return false;
  final text = _normalizeName(name);
  const exact = {
    'expression',
    'word',
    'phrase',
    'sentence',
    'term',
    'front',
    'back',
    'answer',
    '単語',
    '文',
    '文章',
    '表',
    '裏',
    '表面',
    '裏面',
    '解答',
  };
  if (exact.contains(text)) return true;
  if (text.contains('expression')) return true;
  return text.contains('sentence');
}

/// Example lists, stories, readings, and radicals. These never decide the
/// answer, and they never disqualify a note that already has one.
bool _isSupportName(String name) {
  final text = _normalizeName(name);
  const markers = [
    'radical',
    'component',
    'primitive',
    'traditional',
    'variant',
    'story',
    'mnemonic',
    'koohii',
    'hint',
    'nanori',
    'classification',
    'frequency',
    'jlpt',
    'grade',
    'heisig',
    'stroke',
    'onyomi',
    'kunyomi',
    'example',
    'compound',
    'usage',
    'comment',
    'vocab',
    'structured',
    'json',
    '部首',
    '例',
    '解説',
    '意味',
    '読み',
    'キーワード',
    '故事',
  ];
  if (markers.any(text.contains)) return true;
  const exact = {
    'on',
    'kun',
    'reading',
    'readings',
    'meaning',
    'meanings',
    'keyword',
    'keywords',
    'english',
    'gloss',
    'notes',
    'note',
    'tags',
    'tag',
    '音',
    '訓',
  };
  return exact.contains(text);
}

bool _isNarrativeName(String name) {
  final text = _normalizeName(name);
  const markers = [
    'story',
    'mnemonic',
    'koohii',
    'hint',
    'comment',
    '故事',
    '解説',
  ];
  if (markers.any(text.contains)) return true;
  return text == 'note' || text == 'notes';
}

bool _notetypeIsWordStudy(String name) {
  final text = name.toLowerCase();
  return text.contains('vocab') ||
      text.contains('sentence') ||
      text.contains('grammar') ||
      text.contains('tango');
}

String _normalizeName(String name) {
  return name.toLowerCase().trim().replaceAll(RegExp(r"[\s'_\-]+"), '');
}
