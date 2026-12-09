import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fiveminutekanji/features/import/importers/wanikani/wanikani_importer.dart';
import 'package:fiveminutekanji/features/import/importers/wanikani/wanikani_parser.dart';
import 'package:fiveminutekanji/features/import/models/import_result.dart';

void main() {
  const parser = WaniKaniParser();
  const importer = WaniKaniImporter();

  WaniKaniParse parse(Object? json) => parser.parse(json);

  test('a valid export keeps kanji scheduling and drops other subjects', () {
    final result = parse({
      'subjects': {
        'object': 'collection',
        'data': [
          _subject(id: 440, type: 'kanji', characters: '日'),
          _subject(id: 1, type: 'radical', characters: '一'),
          _subject(id: 2, type: 'vocabulary', characters: '日本'),
          _subject(id: 3, type: 'kana_vocabulary', characters: 'ひと'),
        ],
      },
      'assignments': [
        _assignment(
          id: 9,
          subjectId: 440,
          stage: 5,
          startedAt: '2020-01-01T00:00:00.000Z',
          passedAt: '2020-06-01T00:00:00.000Z',
          burnedAt: null,
          availableAt: '2026-12-20T00:00:00.000Z',
        ),
      ],
      'review_statistics': [
        {
          'object': 'review_statistic',
          'data': {
            'subject_id': 440,
            'subject_type': 'kanji',
            'meaning_correct': 6,
            'meaning_incorrect': 2,
          },
        },
      ],
    });

    expect(result.kanji, hasLength(1));
    expect(result.vocabularyCount, 2);
    expect(result.radicalCount, 1);
    expect(result.kanji.single.subjectId, '440');
    expect(result.kanji.single.character, '日');
    expect(result.kanji.single.srsStage, 5);
    expect(result.kanji.single.availableAt, DateTime.utc(2026, 12, 20));
    expect(result.kanji.single.startedAt, DateTime.utc(2020, 1, 1));
    expect(result.kanji.single.passedAt, DateTime.utc(2020, 6, 1));
    expect(result.kanji.single.burnedAt, isNull);
    expect(result.kanji.single.reviewCount, 8);
    expect(result.kanji.single.isBurned, isFalse);
    expect(result.kanji.single.interval, isNull);

    final imported = importer.parse(jsonEncode(_flatExport()));
    expect(imported.kanji.single.sourceSubjectId, '10');
    expect(imported.kanji.single.metadata['started_at'], isNotNull);
    expect(imported.kanji.single.metadata['stage_label'], 'Apprentice 2');
    expect(imported.kanji.single.interval, isNull);
  });

  test('id-keyed subjects and assignments are read', () {
    final result = parse({
      'subjects': {'440': _subject(id: 440, type: 'kanji', characters: '月')},
      'assignments': {
        '9': _assignment(
          id: 9,
          subjectId: 440,
          stage: 8,
          availableAt: '2027-01-01T00:00:00.000Z',
        ),
      },
    });

    expect(result.kanji.single.character, '月');
    expect(result.kanji.single.srsStage, 8);
    expect(result.kanji.single.availableAt, DateTime.utc(2027, 1, 1));
  });

  test('a flat subject_type record is a kanji subject', () {
    final result = parse({
      'subjects': [
        {
          'id': 10,
          'subject_type': 'kanji',
          'characters': '月',
          'srs_stage': 2,
          'available_at': '2026-08-01T00:00:00.000Z',
          'started_at': '2024-01-01T00:00:00.000Z',
          'passed_at': null,
          'burned_at': null,
        },
      ],
    });

    expect(result.kanji.single.character, '月');
    expect(result.kanji.single.srsStage, 2);
    expect(result.kanji.single.isLearning, isTrue);
    expect(result.kanji.single.availableAt, DateTime.utc(2026, 8, 1));
  });

  test('missing assignments leave the kanji without a schedule', () {
    final result = parse({
      'subjects': [_subject(id: 440, type: 'kanji', characters: '日')],
    });

    expect(result.kanji.single.srsStage, isNull);
    expect(result.kanji.single.availableAt, isNull);
    expect(result.kanji.single.interval, isNull);
    expect(result.kanji.single.startedAt, isNull);
  });

  test('missing subjects produce no kanji', () {
    final result = parse({
      'assignments': [
        _assignment(id: 9, subjectId: 440, stage: 5, availableAt: null),
      ],
    });

    expect(result.kanji, isEmpty);
  });

  test('vocabulary subjects are ignored', () {
    final result = parse({
      'subjects': [_subject(id: 2, type: 'vocabulary', characters: '日本')],
    });

    expect(result.kanji, isEmpty);
    expect(result.vocabularyCount, 1);
  });

  test('radical subjects are ignored', () {
    final result = parse({
      'subjects': [_subject(id: 1, type: 'radical', characters: null)],
    });

    expect(result.kanji, isEmpty);
    expect(result.radicalCount, 1);
    expect(result.malformedCount, 0);
  });

  test('kanji subjects are kept', () {
    final result = parse({
      'subjects': [_subject(id: 440, type: 'kanji', characters: '日')],
    });

    expect(result.kanji.single.character, '日');
  });

  test('a null available_at does not invent an interval', () {
    final result = parse({
      'subjects': [_subject(id: 440, type: 'kanji', characters: '日')],
      'assignments': [
        _assignment(
          id: 9,
          subjectId: 440,
          stage: 5,
          availableAt: null,
          startedAt: '2020-01-01T00:00:00.000Z',
          passedAt: '2020-06-01T00:00:00.000Z',
        ),
      ],
    });

    expect(result.kanji.single.srsStage, 5);
    expect(result.kanji.single.availableAt, isNull);
    expect(result.kanji.single.interval, isNull);
    expect(result.kanji.single.isBurned, isFalse);
  });

  test('an explicit interval is kept and a stage is not turned into one', () {
    final result = parse({
      'assignments': [
        {
          'object': 'assignment',
          'data': {
            'subject_id': 440,
            'subject_type': 'kanji',
            'srs_stage': 5,
            'available_at': '2026-12-20T00:00:00.000Z',
            'last_reviewed_at': '2026-12-13T00:00:00.000Z',
            'interval_seconds': 604800,
          },
        },
      ],
      'subjects': [_subject(id: 440, type: 'kanji', characters: '日')],
    });

    expect(result.kanji.single.interval, const Duration(days: 7));
  });

  test('a malformed record does not drop the rest of the file', () {
    final result = parse({
      'subjects': [
        'not a record',
        {
          'id': 12,
          'object': 'kanji',
          'data': {'characters': 12},
        },
        _subject(id: 440, type: 'kanji', characters: '日'),
      ],
    });

    expect(result.malformedCount, greaterThanOrEqualTo(2));
    expect(result.kanji.single.character, '日');
  });

  test('duplicate subject ids collapse to one kanji', () {
    final result = parse({
      'subjects': [
        _subject(id: 440, type: 'kanji', characters: '日'),
        _subject(id: 440, type: 'kanji', characters: '月'),
      ],
    });

    expect(result.duplicateSubjects, 1);
    expect(result.kanji, hasLength(1));
    expect(result.kanji.single.character, '日');
  });

  test('a burned kanji is marked burned when available_at is null', () {
    final result = parse({
      'subjects': [_subject(id: 440, type: 'kanji', characters: '日')],
      'assignments': [
        _assignment(
          id: 9,
          subjectId: 440,
          stage: 9,
          availableAt: null,
          burnedAt: '2024-05-01T00:00:00.000Z',
          passedAt: '2023-01-01T00:00:00.000Z',
          startedAt: '2022-01-01T00:00:00.000Z',
        ),
      ],
    });

    expect(result.kanji.single.isBurned, isTrue);
    expect(result.kanji.single.burnedAt, DateTime.utc(2024, 5, 1));
    expect(result.kanji.single.interval, isNull);
  });

  test('invalid JSON is rejected without echoing the file', () {
    expect(
      () => importer.parse('{'),
      throwsA(
        isA<ImportException>().having(
          (error) => error.message,
          'message',
          "That file isn't valid JSON.",
        ),
      ),
    );
    expect(() => importer.parse('   '), throwsA(isA<ImportException>()));
  });
}

Map<String, dynamic> _subject({
  required int id,
  required String type,
  required Object? characters,
}) {
  return {
    'id': id,
    'object': type,
    'data': {'characters': characters, 'level': 1},
  };
}

Map<String, dynamic> _assignment({
  required int id,
  required int subjectId,
  required int stage,
  Object? availableAt,
  String? startedAt,
  String? passedAt,
  String? burnedAt,
}) {
  return {
    'id': id,
    'object': 'assignment',
    'data_updated_at': '2026-01-01T00:00:00.000Z',
    'data': {
      'subject_id': subjectId,
      'subject_type': 'kanji',
      'srs_stage': stage,
      'started_at': startedAt,
      'passed_at': passedAt,
      'burned_at': burnedAt,
      'available_at': availableAt,
    },
  };
}

Map<String, dynamic> _flatExport() {
  return {
    'subjects': [
      {
        'id': 10,
        'subject_type': 'kanji',
        'characters': '火',
        'srs_stage': 2,
        'available_at': '2026-07-01T00:00:00.000Z',
        'started_at': '2024-03-01T00:00:00.000Z',
        'passed_at': null,
        'burned_at': null,
      },
    ],
  };
}
