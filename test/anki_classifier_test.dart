import 'package:flutter_test/flutter_test.dart';
import 'package:fiveminutekanji/features/import/importers/anki/anki_card_classifier.dart';
import 'package:fiveminutekanji/features/import/importers/anki/anki_text.dart';

void main() {
  AnkiNoteClass classify(
    List<(String, String)> fields, {
    String notetype = '',
  }) {
    return classifyAnkiNote([
      for (final field in fields) classifyAnkiField(field.$1, field.$2),
    ], notetypeName: notetype).kind;
  }

  String? character(List<(String, String)> fields, {String notetype = ''}) {
    return classifyAnkiNote([
      for (final field in fields) classifyAnkiField(field.$1, field.$2),
    ], notetypeName: notetype).character;
  }

  test('single kanji recognition and writing notes are kept', () {
    expect(
      classify([('Kanji', '山'), ('Meaning', 'Mountain')]),
      AnkiNoteClass.kanji,
    );
    expect(character([('Kanji', '山'), ('Meaning', 'Mountain')]), '山');
    expect(
      classify([('Prompt', 'Write the kanji for mountain'), ('Kanji', '山')]),
      AnkiNoteClass.kanji,
    );
    expect(
      classify([('Kanji', '山 (やま)'), ('Meaning', 'Mountain')]),
      AnkiNoteClass.kanji,
    );
    expect(classify([('Kanji', '<b>山</b><rt>やま</rt>')]), AnkiNoteClass.kanji);
    expect(character([('Kanji', '山（やま）')]), '山');
  });

  test('vocabulary and sentences are rejected', () {
    expect(
      classify([('Expression', '山道'), ('Meaning', 'Mountain path')]),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([('Expression', '山に行きます'), ('Meaning', 'I go to the mountain')]),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([('Expression', '食べる'), ('Meaning', 'to eat')]),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([('Sentence', '山に行きます。'), ('Meaning', 'I go to the mountain.')]),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([
        (
          'Expression',
          'The character 山 means mountain and shows up inside longer words.',
        ),
      ]),
      AnkiNoteClass.vocabularyOrSentence,
    );
  });

  test('a kanji field does not rescue a vocabulary note', () {
    expect(
      classify([
        ('Expression', '山道'),
        ('Kanji', '山'),
        ('Meaning', 'mountain path'),
      ]),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([('Kanji', '山道'), ('Meaning', 'mountain path')]),
      AnkiNoteClass.vocabularyOrSentence,
    );
  });

  test('a heisig note uses the kanji field and ignores examples', () {
    expect(
      classify([
        ('Kanji', '休'),
        ('Keyword', 'rest'),
        ('Kanji Radical', '人'),
        ('Examples', '休日(きゅうじつ): holiday. 山に行きます。'),
        ('Vocab', '[["休日","きゅうじつ","holiday"]]'),
        (
          'Koohii Story 2',
          'This story is long enough to look like a sentence about resting.',
        ),
        ('Classification', '会意 Compound ideographic'),
        ('Nanori', 'やす, いき, and several other name readings listed here'),
      ]),
      AnkiNoteClass.kanji,
    );
    expect(
      character([
        ('Kanji', '休'),
        ('Kanji Radical', '人'),
        ('Examples', '休日(きゅうじつ): holiday'),
      ]),
      '休',
    );
  });

  test('uncertain notes are not treated as kanji', () {
    expect(
      classify([('Front', 'Hello'), ('Back', 'こんにちは')]),
      AnkiNoteClass.uncertain,
    );
    expect(
      classify([('Note', 'See the character listed somewhere nearby')]),
      AnkiNoteClass.uncertain,
    );
  });

  test('a vocabulary note type without a single kanji is a word card', () {
    expect(
      classify([
        ('Expression', 'hello'),
        ('Meaning', 'greeting'),
      ], notetype: 'Vocabulary'),
      AnkiNoteClass.vocabularyOrSentence,
    );
  });

  test('two card templates for one kanji note stay one character', () {
    expect(
      character([('Kanji', '山'), ('Meaning', 'Mountain'), ('Reading', 'やま')]),
      '山',
    );
  });

  test('a keyword on the front and the kanji on the back is kept', () {
    expect(
      classify([
        ('Front', 'rest'),
        ('Back', '休\nきゅう\n休日 (きゅうじつ): holiday\nA person rests against a tree.'),
      ]),
      AnkiNoteClass.kanji,
    );
    expect(
      character([
        ('Keyword', 'mountain'),
        ('Answer', '山 (やま) — mountain. Also seen in 山道.'),
        ('Story', 'This story is long enough to look like a sentence.'),
      ]),
      '山',
    );
    expect(
      character([
        ('Front', 'mountain'),
        ('Back', '<div>山</div><div>やま</div><div>山道 mountain path</div>'),
      ]),
      '山',
    );
  });

  test('extra fields on a named kanji note stay examples', () {
    expect(
      character([
        ('Characters', '山'),
        ('Meaning', 'mountain'),
        ('Context', '山に行きます。'),
        ('Vocabulary', '[["山道","やまみち","mountain path"]]'),
        ('Radicals', '山'),
      ]),
      '山',
    );
    expect(
      classify([
        ('Kanji', '休\n休日 (きゅうじつ) holiday'),
        ('Keyword', 'rest'),
        ('Example Sentence', '人は木の下で休む。'),
      ]),
      AnkiNoteClass.kanji,
    );
  });

  test('a word on the front is not rescued by a kanji on the back', () {
    expect(
      classify([('Front', '山道'), ('Back', '山'), ('Meaning', 'mountain path')]),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([('Front', 'to eat'), ('Back', '食べる')]),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([('Sentence', '山に行きます。'), ('Kanji', '山')]),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([('Characters', '食べる'), ('Meaning', 'to eat')]),
      AnkiNoteClass.vocabularyOrSentence,
    );
  });

  test('a word or sentence that only contains a kanji is not that kanji', () {
    expect(
      classify([
        ('Word', '徐々に'),
        ('WordReading', '徐々[じょじょ]に'),
        ('Sentence', '単語は徐々に増えます。'),
      ]),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([('Word', '日々'), ('Meaning', 'every day')]),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([('Word', 'うっかり'), ('Sentence', '私 うっかり筆箱 忘れちゃった')]),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([('Word', 'いくつか'), ('WordReading', '幾[いく]つか')]),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([('Word', 'タンコブ'), ('Definition', '瘤')]),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([('Word', 'げ'), ('Definition', '気')]),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([('Front', 'gradually'), ('Back', '徐')]),
      AnkiNoteClass.kanji,
    );
    expect(character([('Kanji', '山'), ('Word', 'やま')]), '山');
  });

  test('vocabulary layouts do not donate a character', () {
    expect(
      classify([
        ('Word', '波'),
        ('WordReading', '波[なみ]'),
        ('Sentence', '波'),
        ('PrimaryDefinition', 'wave\nforms波'),
      ], notetype: 'JP Mining Note'),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([
        ('Word', '弓'),
        ('Reading', 'ゆみ'),
        ('Definition', 'bow'),
      ], notetype: 'Yomitan'),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([
        ('Expression', '山'),
        ('Meaning', 'mountain'),
      ], notetype: 'Japanese Core'),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([('Optimized Expression', '山'), ('Meaning', 'mountain')]),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([('Back', '3人'), ('Front', 'three people')]),
      AnkiNoteClass.vocabularyOrSentence,
    );
    expect(
      classify([('Back', '<img alt="山">'), ('Front', 'mountain')]),
      AnkiNoteClass.uncertain,
    );
    expect(
      classify([
        ('Sentence', '{{c1::山}}に行きます。'),
        ('Meaning', 'I go to the mountain'),
      ]),
      AnkiNoteClass.vocabularyOrSentence,
    );
  });

  test('kanji layouts survive markup and note type names', () {
    expect(
      character([
        ('Back', '<td>山</td><td>やま</td><td>mountain</td>'),
        ('Front', 'mountain'),
      ]),
      '山',
    );
    expect(character([('Back', '山[やま]'), ('Front', 'mountain')]), '山');
    expect(character([('Back', '{{c1::山}}'), ('Front', 'mountain')]), '山');
    expect(
      character([('Back', '[sound:yama.mp3]山'), ('Front', 'mountain')]),
      '山',
    );
    expect(
      character([
        ('Expression', '山'),
        ('Meaning', 'mountain'),
      ], notetype: 'Kanji'),
      '山',
    );
    expect(
      classify([('Word', 'ﾀﾝｺﾌﾞ'), ('Definition', '瘤')], notetype: 'Yomitan'),
      AnkiNoteClass.vocabularyOrSentence,
    );
  });

  test('two different answer kanji are left out', () {
    expect(classify([('Front', '人'), ('Back', '休')]), AnkiNoteClass.uncertain);
  });
}
