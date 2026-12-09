import 'dart:typed_data';

import '../../../core/models/placement.dart';
import '../../../repositories/kanji_repository.dart';
import '../../../repositories/progress_repository.dart';
import '../importers/base_importer.dart';
import '../models/import_deck.dart';
import '../models/import_result.dart';
import '../models/import_source.dart';
import 'kanji_matcher.dart';
import 'srs_import_migrator.dart';

/// Runs an importer, matches the curriculum, and writes schedules on confirm.
///
/// The screen asks this object what to show. It does not call a WaniKani
/// type of its own. Nothing is written until [apply].
class ImportService {
  ImportService({
    required this.kanjiRepository,
    required this.progressRepository,
    required List<ProgressImporter> importers,
    this.migrator = const SrsImportMigrator(),
  }) : _importers = List.unmodifiable(importers);

  final KanjiRepository kanjiRepository;
  final ProgressRepository progressRepository;
  final SrsImportMigrator migrator;
  final List<ProgressImporter> _importers;

  List<ProgressImporter> get importers => _importers;

  ProgressImporter? importerFor(ImportSource source) {
    for (final importer in _importers) {
      if (importer.source == source) return importer;
    }
    return null;
  }

  /// Parses an already downloaded payload and decides what a confirmation
  /// would change.
  ///
  /// Reads existing schedules so the preview can leave newer progress alone.
  /// Does not write. The WaniKani screen uses [previewApi] instead.
  Future<ImportPreview> preview({
    required ImportSource source,
    required String contents,
  }) async {
    final importer = _available(source);
    return _preview(source, importer.parse(contents));
  }

  /// Downloads [source] with [token], then builds the same preview as
  /// [preview]. The token is not stored on the preview.
  Future<ImportPreview> previewApi({
    required ImportSource source,
    required String token,
  }) async {
    final importer = _available(source);
    if (!importer.methods.contains(ImportMethod.api)) {
      throw const ImportException('That import does not use an API token.');
    }
    return _preview(source, await importer.fetchApi(token));
  }

  Future<List<ImportDeck>> listDecks({
    required ImportSource source,
    required Uint8List bytes,
  }) {
    final importer = _available(source);
    if (!importer.methods.contains(ImportMethod.archiveFile)) {
      throw const ImportException('That import does not read a package.');
    }
    return importer.listDecks(bytes);
  }

  /// Reads a package after the learner has marked which decks are kanji study.
  ///
  /// Nothing is written. [bytes] are not stored on the preview.
  Future<ImportPreview> previewPackage({
    required ImportSource source,
    required Uint8List bytes,
    required Set<String> deckIds,
    String? fileName,
    List<String> deckNames = const [],
  }) async {
    final importer = _available(source);
    if (!importer.methods.contains(ImportMethod.archiveFile)) {
      throw const ImportException('That import does not read a package.');
    }
    final batch = await importer.parsePackage(
      bytes,
      deckIds: deckIds,
      fileName: fileName,
      deckNames: deckNames,
    );
    return _preview(source, batch);
  }

  ProgressImporter _available(ImportSource source) {
    final importer = importerFor(source);
    if (importer == null || !importer.isAvailable) {
      throw const ImportException('That import is not available.');
    }
    return importer;
  }

  Future<ImportPreview> _preview(
    ImportSource source,
    ImportedBatch batch,
  ) async {
    final cards = await kanjiRepository.getAll();
    final matched = KanjiMatcher(cards).match(batch.kanji);
    final schedules = await progressRepository.getSchedules();

    final pending = <PendingImport>[];
    final keptCardIds = <String>[];
    var withScheduling = 0;
    for (final item in batch.kanji) {
      if (item.hasUsableScheduling) withScheduling++;
    }
    for (final match in matched.matches) {
      final schedule = migrator.scheduleFor(
        cardId: match.card.id,
        incoming: match.imported,
      );
      if (schedule == null) continue;
      final existing = schedules[match.card.id];
      if (!migrator.shouldReplace(existing, match.imported)) {
        keptCardIds.add(match.card.id);
        continue;
      }
      pending.add(
        PendingImport(
          cardId: match.card.id,
          imported: match.imported,
          schedule: schedule,
        ),
      );
    }

    final exampleMatches = [...matched.matches]
      ..sort((a, b) {
        final aRank = a.imported.hasUsableScheduling ? 0 : 1;
        final bRank = b.imported.hasUsableScheduling ? 0 : 1;
        final byRank = aRank.compareTo(bRank);
        if (byRank != 0) return byRank;
        return a.card.id.compareTo(b.card.id);
      });
    final examples = [
      for (final match in exampleMatches.take(_exampleLimit))
        ImportExample(
          character: match.card.character,
          keyword: match.card.keyword,
          imported: match.imported,
        ),
    ];

    final detailLines = [...batch.detailLines];
    if (detailLines.isNotEmpty) {
      detailLines.add(
        ImportStatLine('In 5-Minute Kanji', '${matched.matches.length}'),
      );
      detailLines.add(
        ImportStatLine(
          'Outside this curriculum',
          '${matched.outsideCurriculum}',
        ),
      );
    }

    return ImportPreview(
      source: source,
      kanjiSubjectsFound: batch.kanji.length,
      matchedCount: matched.matches.length,
      ignoredVocabularyAndRadicals: batch.ignoredVocabularyAndRadicals,
      ignoredOutsideCurriculum: matched.outsideCurriculum,
      withScheduling: withScheduling,
      examples: examples,
      pending: pending,
      keptExisting: keptCardIds.length,
      keptCardIds: keptCardIds,
      malformedCount: batch.malformedCount,
      detailLines: detailLines,
    );
  }

  /// Writes the preview's schedules, then marks placement finished.
  ///
  /// Schedules are saved in one repository write. Placement is updated only
  /// after that succeeds, so a failed save cannot skip the experience step
  /// with nothing imported. A second attempt still finishes placement when
  /// the first attempt already stored the cards.
  Future<ImportApplyResult> apply(ImportPreview preview) async {
    final schedules = await progressRepository.getSchedules();
    final toSave = <PendingImport>[];
    var skipped = preview.keptExisting;
    var alreadyImported = false;
    for (final id in preview.keptCardIds) {
      if (schedules[id]?.imported == true) alreadyImported = true;
    }

    for (final item in preview.pending) {
      final current = schedules[item.cardId];
      if (current?.imported == true) alreadyImported = true;
      if (!migrator.shouldReplace(current, item.imported)) {
        skipped++;
        continue;
      }
      toSave.add(item);
    }

    if (toSave.isNotEmpty) {
      try {
        await progressRepository.saveSchedules([
          for (final item in toSave) item.schedule,
        ]);
      } catch (_) {
        throw const ImportException("Couldn't save this import.");
      }
    }

    final imported = toSave.length;
    final advance = imported > 0 || alreadyImported;
    if (advance) {
      try {
        await _completePlacement();
      } catch (_) {
        // The schedules are stored. Onboarding can still leave the test;
        // the placement flag is only the backup for the next launch.
      }
    }

    return ImportApplyResult(
      imported: imported,
      skipped: skipped,
      advance: advance,
    );
  }

  Future<void> _completePlacement() async {
    final current = await progressRepository.getPlacement();
    await progressRepository.savePlacement(
      PlacementProgress(
        completed: true,
        selfAssessment: current.selfAssessment,
        estimatedDifficulty: current.estimatedDifficulty,
      ),
    );
  }
}

const int _exampleLimit = 5;
