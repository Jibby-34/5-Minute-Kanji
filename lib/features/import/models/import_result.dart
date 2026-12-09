import '../../../core/models/card_schedule.dart';
import 'import_source.dart';
import 'imported_kanji.dart';

/// A problem the user can fix by trying the import again.
class ImportException implements Exception {
  const ImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One labeled count on the preview. Sources that need more than the shared
/// kanji totals fill these in. The text is already formatted.
class ImportStatLine {
  const ImportStatLine(this.label, this.value);

  final String label;
  final String value;
}

/// Kanji records an importer produced, before they are matched or saved.
class ImportedBatch {
  const ImportedBatch({
    required this.kanji,
    required this.ignoredVocabularyAndRadicals,
    this.malformedCount = 0,
    this.detailLines = const [],
  });

  final List<ImportedKanji> kanji;

  /// Vocabulary, radicals, and any other subject that is not a kanji.
  final int ignoredVocabularyAndRadicals;

  /// Records that could not be read. The rest of the file still counts.
  final int malformedCount;

  /// Extra preview rows. Empty for sources that use the shared totals.
  final List<ImportStatLine> detailLines;
}

/// What the preview shows, plus the schedules a confirmation would write.
///
/// Holding the schedules here means the raw export can be dropped as soon
/// as parsing finishes.
class ImportPreview {
  const ImportPreview({
    required this.source,
    required this.kanjiSubjectsFound,
    required this.matchedCount,
    required this.ignoredVocabularyAndRadicals,
    required this.ignoredOutsideCurriculum,
    required this.withScheduling,
    required this.examples,
    required this.pending,
    required this.keptExisting,
    this.keptCardIds = const [],
    this.malformedCount = 0,
    this.detailLines = const [],
  });

  final ImportSource source;
  final int kanjiSubjectsFound;
  final int matchedCount;
  final int ignoredVocabularyAndRadicals;
  final int ignoredOutsideCurriculum;
  final int withScheduling;
  final int keptExisting;

  /// Cards left untouched because they already had progress. Used so a
  /// retry can still leave the experience test after the first save.
  final List<String> keptCardIds;
  final int malformedCount;
  final List<ImportStatLine> detailLines;
  final List<ImportExample> examples;
  final List<PendingImport> pending;

  int get readyToImport => pending.length;
}

/// A matched kanji shown before the user confirms.
class ImportExample {
  const ImportExample({
    required this.character,
    required this.keyword,
    required this.imported,
  });

  final String character;
  final String keyword;
  final ImportedKanji imported;
}

/// A schedule the confirmation step may write, still subject to a re-check.
class PendingImport {
  const PendingImport({
    required this.cardId,
    required this.imported,
    required this.schedule,
  });

  final String cardId;
  final ImportedKanji imported;
  final CardSchedule schedule;
}

/// Counts after the user confirms.
class ImportApplyResult {
  const ImportApplyResult({
    required this.imported,
    required this.skipped,
    required this.advance,
  });

  final int imported;
  final int skipped;

  /// True when onboarding should leave the experience step.
  ///
  /// A confirmed import that wrote cards, or one that already wrote them on
  /// a previous attempt, should not send the learner back into the test.
  final bool advance;
}
