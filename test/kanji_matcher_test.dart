import 'package:flutter_test/flutter_test.dart';
import 'package:fiveminutekanji/features/import/models/import_source.dart';
import 'package:fiveminutekanji/features/import/models/imported_kanji.dart';
import 'package:fiveminutekanji/features/import/services/kanji_matcher.dart';

import 'support/fakes.dart';

void main() {
  ImportedKanji imported(
    String character, {
    int? stage,
    DateTime? dueAt,
    String? id,
  }) {
    return ImportedKanji(
      character: character,
      source: ImportSource.wanikani,
      sourceSubjectId: id,
      srsStage: stage,
      dueAt: dueAt,
    );
  }

  test('an exact character matches and the meaning is not used', () {
    final result = KanjiMatcher([
      testCard('sun', character: '日', keyword: 'day'),
    ]).match([imported('日', id: '1')]);

    expect(result.matches, hasLength(1));
    expect(result.matches.single.card.id, 'sun');
    expect(result.outsideCurriculum, 0);
  });

  test('a character outside the curriculum is ignored', () {
    final result = KanjiMatcher([
      testCard('sun', character: '日'),
    ]).match([imported('語')]);

    expect(result.matches, isEmpty);
    expect(result.outsideCurriculum, 1);
  });

  test('several curriculum rows for one character match once', () {
    final result = KanjiMatcher([
      testCard('first', character: '日'),
      testCard('second', character: '日'),
    ]).match([imported('日')]);

    expect(result.matches, hasLength(1));
    expect(result.matches.single.card.id, 'first');
  });

  test('unicode cleanup matches a variation and keeps a distinct kanji', () {
    final result = KanjiMatcher([
      testCard('sun', character: '日'),
    ]).match([imported(' 日\uFE0E '), imported('\u2F47')]);

    expect(result.matches, hasLength(1));
    expect(result.matches.single.card.id, 'sun');
    expect(result.outsideCurriculum, 1);
    expect(canonicalKanjiCharacter('日'), canonicalKanjiCharacter('日\uFE0E'));
    expect(canonicalKanjiCharacter('\u2F47'), isNot('日'));
  });

  test('duplicate imported kanji become one match', () {
    final result = KanjiMatcher([testCard('sun', character: '日')]).match([
      imported('日', stage: 2, id: 'early'),
      imported('日', stage: 6, id: 'later', dueAt: DateTime.utc(2026, 12, 1)),
    ]);

    expect(result.matches, hasLength(1));
    expect(result.duplicateImports, 1);
    expect(result.matches.single.imported.sourceSubjectId, 'later');
    expect(result.outsideCurriculum, 0);
  });
}
