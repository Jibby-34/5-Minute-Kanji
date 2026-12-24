import 'dart:convert';

import '../../models/import_result.dart';
import '../../models/import_source.dart';
import '../../models/imported_kanji.dart';
import '../base_importer.dart';
import 'wanikani_api.dart';
import 'wanikani_parser.dart';

/// WaniKani progress, downloaded with a personal access token.
///
/// The token is sent only to api.wanikani.com for this import and is not
/// stored. [parse] turns that download, or a JSON backup in the same shape,
/// into [ImportedKanji]. The matcher and the preview do not change.
class WaniKaniImporter extends ProgressImporter {
  const WaniKaniImporter({
    this.parser = const WaniKaniParser(),
    this.api = const WaniKaniApi(),
  });

  final WaniKaniParser parser;
  final WaniKaniApi api;

  @override
  ImportSource get source => ImportSource.wanikani;

  @override
  String get title => 'WaniKani';

  @override
  String get statusLabel => 'Available';

  @override
  String get instructions =>
      'Paste a read-only API token from WaniKani. Vocabulary and radicals are not imported.';

  @override
  String get details =>
      'On wanikani.com, open Settings → API Tokens and generate a token. '
      'Leave the write permissions off. Paste it below. '
      'It is sent only to WaniKani, used for this import, and not saved.';

  @override
  bool get isAvailable => true;

  @override
  List<ImportMethod> get methods => const [ImportMethod.api];

  @override
  Future<ImportedBatch> fetchApi(String token) async {
    final clean = _usableToken(token);
    final payload = await api.download(clean);
    return _fromParsed(parser.parse(payload));
  }

  @override
  ImportedBatch parse(String contents) {
    final decoded = _decode(contents);
    if (decoded is! Map && decoded is! List) {
      throw const ImportException("That file isn't a WaniKani export.");
    }
    return _fromParsed(parser.parse(decoded));
  }

  ImportedBatch _fromParsed(WaniKaniParse parsed) {
    return ImportedBatch(
      kanji: [for (final item in parsed.kanji) _toImported(item)],
      ignoredVocabularyAndRadicals: parsed.ignoredVocabularyAndRadicals,
      malformedCount: parsed.malformedCount,
    );
  }

  ImportedKanji _toImported(WaniKaniKanji item) {
    final metadata = <String, String>{};
    void put(String key, DateTime? time) {
      if (time == null) return;
      metadata[key] = time.toUtc().toIso8601String();
    }

    put('started_at', item.startedAt);
    put('passed_at', item.passedAt);
    put('burned_at', item.burnedAt);
    put('resurrected_at', item.resurrectedAt);
    put('updated_at', item.updatedAt);
    put('last_reviewed_at', item.lastReviewedAt);
    final label = wanikaniStageLabel(item.srsStage);
    if (label != null) metadata['stage_label'] = label;

    return ImportedKanji(
      character: item.character,
      source: source,
      sourceSubjectId: item.subjectId,
      srsStage: item.srsStage,
      interval: item.interval,
      stageGap: wanikaniStageGap(item.srsStage),
      dueAt: item.isBurned ? null : item.availableAt,
      reviewCount: item.reviewCount,
      isLearning: item.isLearning,
      isRelearning: item.isRelearning,
      isBurned: item.isBurned,
      metadata: Map.unmodifiable(metadata),
    );
  }
}

String _usableToken(String raw) {
  final token = raw.trim();
  if (token.isEmpty) {
    throw const ImportException('Enter your WaniKani API token.');
  }
  if (token.length > 200 || token.contains(RegExp(r'[\s\x00-\x1F\x7F]'))) {
    throw const ImportException(
      "That token doesn't look right. Paste the token from WaniKani.",
    );
  }
  return token;
}

Object? _decode(String contents) {
  final trimmed = contents.trim();
  if (trimmed.isEmpty) {
    throw const ImportException('That file is empty.');
  }
  try {
    return jsonDecode(trimmed);
  } on FormatException {
    throw const ImportException("That file isn't valid JSON.");
  }
}

/// WaniKani's own wait after reaching a stage, from the default system in its
/// API reference. Null where a stage has no next review.
Duration? wanikaniStageGap(int? stage) {
  final seconds = switch (stage) {
    1 => 14400,
    2 => 28800,
    3 => 82800,
    4 => 169200,
    5 => 601200,
    6 => 1206000,
    7 => 2588400,
    8 => 10364400,
    _ => null,
  };
  return seconds == null ? null : Duration(seconds: seconds);
}

/// Display name for a WaniKani stage. Not a review interval.
String? wanikaniStageLabel(int? stage) {
  return switch (stage) {
    0 => 'Lesson',
    1 => 'Apprentice 1',
    2 => 'Apprentice 2',
    3 => 'Apprentice 3',
    4 => 'Apprentice 4',
    5 => 'Guru 1',
    6 => 'Guru 2',
    7 => 'Master',
    8 => 'Enlightened',
    9 => 'Burned',
    _ => null,
  };
}
