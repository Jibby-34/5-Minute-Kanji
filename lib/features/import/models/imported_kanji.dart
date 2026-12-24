import 'import_source.dart';

/// One kanji's progress, detached from the app that exported it.
///
/// Source-specific fields that this model does not name live in [metadata]
/// as strings. WaniKani timestamps and a future Anki note id can both sit
/// there without this class importing either implementation.
class ImportedKanji {
  const ImportedKanji({
    required this.character,
    required this.source,
    this.sourceSubjectId,
    this.srsStage,
    this.interval,
    this.stageGap,
    this.dueAt,
    this.reviewCount,
    this.isLearning = false,
    this.isRelearning = false,
    this.isBurned = false,
    this.metadata = const {},
  });

  /// The character as exported. Matching normalizes it later.
  final String character;

  final ImportSource source;

  /// Subject or card id in the source app. Not a 5-Minute Kanji id.
  final String? sourceSubjectId;

  /// Source SRS stage, when the export has one. Not an interval.
  final int? srsStage;

  /// Spacing the export stated outright. Null when it did not.
  ///
  /// Callers must not fill this in from a stage table. A missing interval
  /// stays missing.
  final Duration? interval;

  /// The wait the source documents for [srsStage], when it publishes one.
  ///
  /// Says how firmly the card is held, not when it was last seen, so it is
  /// kept apart from [interval].
  final Duration? stageGap;

  /// Next review instant, usually the source's available-at time.
  final DateTime? dueAt;

  /// Reviews the export counted. Null when it did not say.
  final int? reviewCount;

  /// Still in the source's early stages, and not burned.
  final bool isLearning;

  /// Failed out of a mastered state and currently being learned again.
  final bool isRelearning;

  /// Finished in the source app, with no upcoming review.
  final bool isBurned;

  /// Extensible source details. Dates are ISO-8601 strings.
  final Map<String, String> metadata;

  /// True when the export can place the card without inventing a due date.
  ///
  /// A stage number alone is not enough: stages do not have one fixed gap.
  bool get hasUsableScheduling => dueAt != null || isBurned;

  /// Latest moment the source recorded, ignoring the future due date.
  ///
  /// [dueAt] is when the card comes back, not when the progress was saved,
  /// so it is not part of this stamp.
  DateTime? get progressStamp {
    DateTime? latest;
    for (final key in _stampKeys) {
      final raw = metadata[key];
      if (raw == null || raw.isEmpty) continue;
      final parsed = DateTime.tryParse(raw);
      if (parsed == null) continue;
      if (latest == null || parsed.isAfter(latest)) latest = parsed;
    }
    return latest;
  }

  static const _stampKeys = [
    'last_reviewed_at',
    'updated_at',
    'burned_at',
    'passed_at',
    'resurrected_at',
    'started_at',
  ];
}
