import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fiveminutekanji/core/models/card_schedule.dart';
import 'package:fiveminutekanji/core/models/kanji_status.dart';
import 'package:fiveminutekanji/features/import/importers/wanikani/wanikani_importer.dart';
import 'package:fiveminutekanji/features/import/models/import_source.dart';
import 'package:fiveminutekanji/features/import/services/import_service.dart';
import 'package:fiveminutekanji/features/import/services/srs_import_migrator.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_access.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_billing.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_repository.dart';
import 'package:fiveminutekanji/services/curriculum/learned_kanji_backfill.dart';
import 'package:fiveminutekanji/services/kanji_status_resolver.dart';

import 'support/fakes.dart';

void main() {
  const importer = WaniKaniImporter();

  ImportService serviceFor(MemoryProgressRepository progress) {
    return ImportService(
      kanjiRepository: FakeKanjiRepository([
        testCard('sun', character: '日', keyword: 'sun', difficulty: 20),
        testCard('moon', character: '月', keyword: 'moon', difficulty: 30),
      ]),
      progressRepository: progress,
      importers: const [importer],
    );
  }

  Future<ImportService> applyExport(
    MemoryProgressRepository progress,
    Map<String, dynamic> json,
  ) async {
    final service = serviceFor(progress);
    final preview = await service.preview(
      source: ImportSource.wanikani,
      contents: jsonEncode(json),
    );
    await service.apply(preview);
    return service;
  }

  test(
    'an available_at date is the due date and the stage is not an interval',
    () async {
      final progress = MemoryProgressRepository();
      await applyExport(progress, _export(stage: 5, availableAt: _due));

      final schedule = (await progress.getSchedule('sun'))!;
      expect(schedule.dueAt.isAtSameMomentAs(DateTime.parse(_due)), isTrue);
      expect(schedule.interval, Duration.zero);
      expect(schedule.state, CardLearningState.review);
      expect(schedule.imported, isTrue);
      expect(schedule.introducedAsKnown, isTrue);
      expect(schedule.state, isNot(CardLearningState.newCard));
      expect((await progress.getDailyNewKanji()).count, 0);
      expect((await progress.getPlacement()).completed, isTrue);
    },
  );

  test('a missing due date does not fabricate an interval', () async {
    final progress = MemoryProgressRepository();
    final service = serviceFor(progress);
    final preview = await service.preview(
      source: ImportSource.wanikani,
      contents: jsonEncode(_export(stage: 5, availableAt: null)),
    );

    expect(preview.withScheduling, 0);
    expect(preview.readyToImport, 0);
    await service.apply(preview);
    expect(await progress.getSchedule('sun'), isNull);
    expect((await progress.getPlacement()).completed, isFalse);
  });

  test('an exported interval is stored and a burned card is not due', () async {
    final progress = MemoryProgressRepository();
    await applyExport(
      progress,
      _export(stage: 5, availableAt: _due, intervalSeconds: 86400),
    );
    expect(
      (await progress.getSchedule('sun'))!.interval,
      const Duration(days: 1),
    );

    final burned = MemoryProgressRepository();
    await applyExport(
      burned,
      _export(
        stage: 9,
        availableAt: null,
        burnedAt: '2024-05-01T00:00:00.000Z',
      ),
    );
    final schedule = (await burned.getSchedule('sun'))!;
    expect(schedule.interval, Duration.zero);
    expect(schedule.dueAt, SrsImportMigrator.burnedNotDue);
    expect(
      schedule.consecutiveGoodCount,
      greaterThanOrEqualTo(KanjiStatusResolver.masteredConsecutiveGoods),
    );
    expect(
      const KanjiStatusResolver().resolve(schedule),
      KanjiProgressStatus.mastered,
    );
  });

  test('existing reviewed progress is kept when the export is older', () async {
    final progress = MemoryProgressRepository();
    final localDue = DateTime.utc(2026, 12, 15);
    await progress.saveSchedule(
      CardSchedule(
        cardId: 'sun',
        state: CardLearningState.review,
        reviewCount: 4,
        correctCount: 4,
        incorrectCount: 0,
        dueAt: localDue,
        interval: const Duration(days: 14),
        ease: 2.4,
        lastReviewedAt: DateTime.utc(2026, 12, 1),
      ),
    );

    await applyExport(progress, _export(stage: 5, availableAt: _due));

    final schedule = (await progress.getSchedule('sun'))!;
    expect(schedule.dueAt, localDue);
    expect(schedule.reviewCount, 4);
    expect(schedule.interval, const Duration(days: 14));
    expect(schedule.imported, isFalse);
  });

  test('a repeated import does not duplicate or reset progress', () async {
    final progress = MemoryProgressRepository();
    final service = serviceFor(progress);
    final raw = jsonEncode(_export(stage: 5, availableAt: _due));
    final first = await service.preview(
      source: ImportSource.wanikani,
      contents: raw,
    );
    final firstResult = await service.apply(first);
    final due = (await progress.getSchedule('sun'))!.dueAt;

    final second = await service.preview(
      source: ImportSource.wanikani,
      contents: raw,
    );
    final secondResult = await service.apply(second);
    final schedules = await progress.getSchedules();

    expect(firstResult.imported, 1);
    expect(secondResult.imported, 0);
    expect(secondResult.skipped, greaterThan(0));
    expect(schedules, hasLength(1));
    expect(schedules['sun']!.dueAt, due);
    expect(schedules['sun']!.reviewCount, 6);
  });

  test(
    'imported cards do not count toward the free learning allowance',
    () async {
      final progress = MemoryProgressRepository();
      await applyExport(
        progress,
        _export(stage: 2, availableAt: _due, meaningCorrect: 8),
      );
      final schedule = (await progress.getSchedule('sun'))!;
      expect(schedule.reviewCount, 10);
      expect(schedule.interval.inDays, lessThan(15));
      expect(LearnedKanjiBackfill.countsAsStudied(schedule), isFalse);

      final access = CurriculumAccess(
        progressRepository: progress,
        repository: MemoryCurriculumRepository(),
        billing: const UnavailableCurriculumBilling(),
      );
      await access.ensureLoaded();

      expect(access.studiedCount, 0);
      expect(access.studiedIds, isNot(contains('sun')));
      expect(access.canLearnNewKanji, isTrue);
    },
  );

  test('an in-progress lesson is not replaced by an import', () async {
    final progress = MemoryProgressRepository();
    final due = DateTime.utc(2026, 12, 8, 12);
    await progress.saveSchedule(
      CardSchedule(
        cardId: 'sun',
        state: CardLearningState.learning,
        reviewCount: 0,
        correctCount: 0,
        incorrectCount: 0,
        dueAt: due,
        interval: const Duration(minutes: 10),
        ease: 2.5,
      ),
    );

    await applyExport(progress, _export(stage: 5, availableAt: _due));

    final schedule = (await progress.getSchedule('sun'))!;
    expect(schedule.dueAt, due);
    expect(schedule.interval, const Duration(minutes: 10));
    expect(schedule.imported, isFalse);
  });
}

const _due = '2026-12-20T00:00:00.000Z';

Map<String, dynamic> _export({
  required int stage,
  required String? availableAt,
  String? burnedAt,
  int? intervalSeconds,
  int meaningCorrect = 4,
  int meaningIncorrect = 2,
}) {
  return {
    'subjects': [
      {
        'id': 440,
        'object': 'kanji',
        'data': {'characters': '日', 'level': 1},
      },
      {
        'id': 1,
        'object': 'radical',
        'data': {'characters': '一'},
      },
      {
        'id': 2,
        'object': 'vocabulary',
        'data': {'characters': '日本'},
      },
      {
        'id': 441,
        'object': 'kanji',
        'data': {'characters': '語'},
      },
    ],
    'assignments': [
      {
        'id': 9,
        'object': 'assignment',
        'data_updated_at': '2026-01-15T00:00:00.000Z',
        'data': {
          'subject_id': 440,
          'subject_type': 'kanji',
          'srs_stage': stage,
          'started_at': '2020-01-01T00:00:00.000Z',
          'passed_at': stage >= 5 ? '2020-06-01T00:00:00.000Z' : null,
          'burned_at': burnedAt,
          'available_at': availableAt,
          'interval_seconds': ?intervalSeconds,
        },
      },
    ],
    'review_statistics': [
      {
        'object': 'review_statistic',
        'data': {
          'subject_id': 440,
          'subject_type': 'kanji',
          'meaning_correct': meaningCorrect,
          'meaning_incorrect': meaningIncorrect,
        },
      },
    ],
  };
}
