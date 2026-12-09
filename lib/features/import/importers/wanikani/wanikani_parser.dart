/// Reads a WaniKani progress export into kanji subjects and their assignments.
///
/// Accepts the API v2 shape (a subject has `object: "kanji"` and a nested
/// `data` object; an assignment has `subject_type` and `srs_stage`), a file
/// that wraps those lists under `subjects` and `assignments`, id-keyed maps,
/// collection envelopes, and flat records that already combine both. One bad
/// record is skipped. Stages are not turned into intervals here.
class WaniKaniParser {
  const WaniKaniParser();

  WaniKaniParse parse(Object? root) {
    final reader = _Reader();
    reader.consume(root);
    return reader.finish();
  }
}

/// One kanji subject plus the assignment fields that could be read.
class WaniKaniKanji {
  const WaniKaniKanji({
    required this.character,
    required this.isBurned,
    required this.isLearning,
    required this.isRelearning,
    this.subjectId,
    this.srsStage,
    this.availableAt,
    this.startedAt,
    this.passedAt,
    this.burnedAt,
    this.resurrectedAt,
    this.updatedAt,
    this.lastReviewedAt,
    this.interval,
    this.reviewCount,
  });

  final String? subjectId;
  final String character;
  final int? srsStage;
  final DateTime? availableAt;
  final DateTime? startedAt;
  final DateTime? passedAt;
  final DateTime? burnedAt;
  final DateTime? resurrectedAt;
  final DateTime? updatedAt;
  final DateTime? lastReviewedAt;
  final Duration? interval;
  final int? reviewCount;
  final bool isBurned;
  final bool isLearning;
  final bool isRelearning;
}

/// Counts from one export, after duplicate subject ids are collapsed.
class WaniKaniParse {
  const WaniKaniParse({
    required this.kanji,
    required this.vocabularyCount,
    required this.radicalCount,
    required this.otherNonKanjiCount,
    required this.malformedCount,
    required this.duplicateSubjects,
  });

  final List<WaniKaniKanji> kanji;
  final int vocabularyCount;
  final int radicalCount;
  final int otherNonKanjiCount;
  final int malformedCount;
  final int duplicateSubjects;

  int get ignoredVocabularyAndRadicals =>
      vocabularyCount + radicalCount + otherNonKanjiCount;
}

enum _Kind { subject, assignment, statistic, collection, other }

class _Subject {
  const _Subject({required this.character, this.id});

  final String? id;
  final String character;
}

class _Assignment {
  const _Assignment({
    required this.subjectId,
    this.subjectType,
    this.srsStage,
    this.availableAt,
    this.startedAt,
    this.passedAt,
    this.burnedAt,
    this.resurrectedAt,
    this.updatedAt,
    this.lastReviewedAt,
    this.interval,
  });

  final String subjectId;
  final String? subjectType;
  final int? srsStage;
  final DateTime? availableAt;
  final DateTime? startedAt;
  final DateTime? passedAt;
  final DateTime? burnedAt;
  final DateTime? resurrectedAt;
  final DateTime? updatedAt;
  final DateTime? lastReviewedAt;
  final Duration? interval;
}

class _Reader {
  final List<_Subject> _kanji = [];
  final Map<String, int> _kanjiIndexById = {};
  final Map<String, _Assignment> _assignments = {};
  final Map<String, int> _reviewCounts = {};
  int _vocabulary = 0;
  int _radicals = 0;
  int _other = 0;
  int _malformed = 0;
  int _duplicates = 0;

  static const _containerKeys = [
    'subjects',
    'assignments',
    'review_statistics',
    'reviewStatistics',
    'kanji',
    'radicals',
    'vocabulary',
    'kana_vocabulary',
    'requested_information',
    'data',
  ];

  void consume(Object? node, {bool expectRecord = false}) {
    if (node is List) {
      for (final item in node) {
        if (item is Map) {
          consume(item, expectRecord: true);
        } else {
          _malformed++;
        }
      }
      return;
    }
    final raw = _asMap(node);
    if (raw == null) {
      if (expectRecord && node != null) _malformed++;
      return;
    }

    try {
      final flat = _flatten(raw);
      switch (_kind(flat)) {
        case _Kind.collection:
          consume(raw['data'], expectRecord: true);
        case _Kind.subject:
          _addSubject(raw, flat);
        case _Kind.assignment:
          _addAssignment(flat);
        case _Kind.statistic:
          _addStatistic(flat);
        case _Kind.other:
          if (!descend(raw) && expectRecord) _malformed++;
      }
    } catch (_) {
      _malformed++;
    }
  }

  /// Walks known collection keys and id-keyed maps. Returns false when
  /// [raw] had nowhere further to look.
  bool descend(Map<String, dynamic> raw) {
    var walked = false;
    for (final key in _containerKeys) {
      if (!raw.containsKey(key)) continue;
      final value = raw[key];
      if (key == 'data' && value is Map) {
        final nested = _asMap(value);
        if (nested == null) continue;
        final nestedKind = _kind(_flatten(nested));
        if (nestedKind != _Kind.collection && !_isIdKeyed(nested)) continue;
      }
      if (value is Map && _isIdKeyed(_asMap(value) ?? const {})) {
        final keyed = _asMap(value)!;
        for (final entry in keyed.values) {
          consume(entry, expectRecord: true);
        }
      } else {
        consume(value, expectRecord: value is List);
      }
      walked = true;
    }
    if (walked) return true;
    if (_isIdKeyed(raw)) {
      for (final value in raw.values) {
        consume(value, expectRecord: true);
      }
      return raw.isNotEmpty;
    }
    return false;
  }

  void _addSubject(Map<String, dynamic> raw, Map<String, dynamic> flat) {
    final type = _subjectType(flat);
    if (type == 'vocabulary' || type == 'kana_vocabulary') {
      _vocabulary++;
      return;
    }
    if (type == 'radical') {
      _radicals++;
      return;
    }
    if (type != 'kanji') {
      _other++;
      return;
    }

    final character = _character(flat);
    if (character == null) {
      _malformed++;
      return;
    }

    final id = _id(flat['id']);
    final subject = _Subject(id: id, character: character);
    if (id != null) {
      final previous = _kanjiIndexById[id];
      if (previous != null) {
        _duplicates++;
        if (_kanji[previous].character.trim().isEmpty) {
          _kanji[previous] = subject;
        }
        return;
      }
      _kanjiIndexById[id] = _kanji.length;
    }
    _kanji.add(subject);

    final nested = raw['assignment'] ?? _nestedAssignment(raw['data']);
    if (nested != null) {
      final nestedFlat = _flatten(nested);
      _addAssignment({
        ...nestedFlat,
        'subject_id': nestedFlat['subject_id'] ?? id,
        'subject_type': nestedFlat['subject_type'] ?? 'kanji',
      });
    }
    if (_hasSchedulingFields(flat)) {
      _addAssignment({
        ...flat,
        'subject_id': flat['subject_id'] ?? id,
        'subject_type': 'kanji',
      });
    }
  }

  void _addAssignment(Map<String, dynamic> flat) {
    final id = _id(flat['subject_id']);
    if (id == null) {
      _malformed++;
      return;
    }
    final next = _Assignment(
      subjectId: id,
      subjectType: _subjectType(flat),
      srsStage: _int(flat['srs_stage']),
      availableAt: _date(flat['available_at']),
      startedAt: _date(flat['started_at']),
      passedAt: _date(flat['passed_at']),
      burnedAt: _date(flat['burned_at']),
      resurrectedAt: _date(flat['resurrected_at']),
      updatedAt: _date(flat['data_updated_at'] ?? flat['updated_at']),
      lastReviewedAt: _date(flat['last_reviewed_at'] ?? flat['last_review_at']),
      interval: _interval(flat),
    );
    final current = _assignments[id];
    if (current == null || _preferAssignment(next, current)) {
      _assignments[id] = next;
    }
  }

  void _addStatistic(Map<String, dynamic> flat) {
    final id = _id(flat['subject_id']);
    final count = _reviewCount(flat);
    if (id == null || count == null) return;
    _reviewCounts[id] = count;
  }

  WaniKaniParse finish() {
    final kanji = <WaniKaniKanji>[];
    for (final subject in _kanji) {
      final assignment = _assignmentFor(subject);
      kanji.add(_toKanji(subject, assignment));
    }
    return WaniKaniParse(
      kanji: kanji,
      vocabularyCount: _vocabulary,
      radicalCount: _radicals,
      otherNonKanjiCount: _other,
      malformedCount: _malformed,
      duplicateSubjects: _duplicates,
    );
  }

  _Assignment? _assignmentFor(_Subject subject) {
    final id = subject.id;
    if (id == null) return null;
    final assignment = _assignments[id];
    if (assignment == null) return null;
    final type = assignment.subjectType;
    if (type != null && type != 'kanji') return null;
    return assignment;
  }

  WaniKaniKanji _toKanji(_Subject subject, _Assignment? assignment) {
    final stage = assignment?.srsStage;
    final burnedAt = assignment?.burnedAt;
    final burned =
        stage == 9 || (burnedAt != null && (stage == null || stage >= 9));
    final resurrectedAt = assignment?.resurrectedAt;
    return WaniKaniKanji(
      subjectId: subject.id,
      character: subject.character,
      srsStage: stage,
      availableAt: assignment?.availableAt,
      startedAt: assignment?.startedAt,
      passedAt: assignment?.passedAt,
      burnedAt: burnedAt,
      resurrectedAt: resurrectedAt,
      updatedAt: assignment?.updatedAt,
      lastReviewedAt: assignment?.lastReviewedAt,
      interval: assignment?.interval,
      reviewCount: subject.id == null ? null : _reviewCounts[subject.id],
      isBurned: burned,
      isLearning: !burned && stage != null && stage >= 1 && stage < 5,
      isRelearning: resurrectedAt != null && !burned,
    );
  }
}

Map<String, dynamic>? _asMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return null;
}

Map<String, dynamic> _flatten(Map<String, dynamic> raw) {
  final data = raw['data'];
  if (data is! Map) return raw;
  final inner = _asMap(data);
  if (inner == null) return raw;
  if (inner['object'] == 'collection' || inner['data'] is List) return raw;
  final merged = Map<String, dynamic>.from(inner);
  for (final entry in raw.entries) {
    if (entry.key == 'data') continue;
    merged[entry.key] = entry.value;
  }
  return merged;
}

_Kind _kind(Map<String, dynamic> flat) {
  final object = flat['object']?.toString().toLowerCase().trim();
  if (object == 'collection') return _Kind.collection;
  if (flat['data'] is List &&
      (flat.containsKey('total_count') ||
          flat.containsKey('pages') ||
          flat.containsKey('url'))) {
    return _Kind.collection;
  }
  if (object == 'assignment') return _Kind.assignment;
  if (object == 'review_statistic') return _Kind.statistic;
  if (object == 'kanji' ||
      object == 'radical' ||
      object == 'vocabulary' ||
      object == 'kana_vocabulary') {
    return _Kind.subject;
  }

  final hasCharacter =
      flat.containsKey('characters') ||
      flat.containsKey('character') ||
      flat.containsKey('slug');
  final hasAssignmentBody =
      flat.containsKey('subject_id') &&
      (flat.containsKey('srs_stage') ||
          flat.containsKey('available_at') ||
          flat.containsKey('started_at') ||
          flat.containsKey('burned_at'));
  if (_hasReviewCounts(flat) && !hasCharacter && object != 'kanji') {
    return _Kind.statistic;
  }
  if (hasAssignmentBody && !hasCharacter) return _Kind.assignment;
  final type = flat['subject_type']?.toString().toLowerCase().trim();
  if (type != null && hasCharacter) return _Kind.subject;
  if (type != null) return _Kind.subject;
  return _Kind.other;
}

bool _isIdKeyed(Map<String, dynamic> raw) {
  if (raw.isEmpty) return false;
  for (final value in raw.values) {
    final map = _asMap(value);
    if (map == null) return false;
    if (_kind(_flatten(map)) == _Kind.other) return false;
  }
  return true;
}

Map<String, dynamic>? _nestedAssignment(Object? data) {
  final map = _asMap(data);
  if (map == null) return null;
  return _asMap(map['assignment']);
}

bool _hasSchedulingFields(Map<String, dynamic> flat) {
  return flat.containsKey('srs_stage') ||
      flat.containsKey('available_at') ||
      flat.containsKey('started_at') ||
      flat.containsKey('passed_at') ||
      flat.containsKey('burned_at');
}

bool _hasReviewCounts(Map<String, dynamic> flat) {
  return flat.containsKey('meaning_correct') ||
      flat.containsKey('meaning_incorrect') ||
      flat.containsKey('reading_correct') ||
      flat.containsKey('reading_incorrect');
}

String? _subjectType(Map<String, dynamic> flat) {
  final raw = flat['subject_type'] ?? flat['object'];
  if (raw == null) return null;
  final text = raw.toString().toLowerCase().trim();
  if (text.isEmpty ||
      text == 'assignment' ||
      text == 'collection' ||
      text == 'review_statistic' ||
      text == 'report') {
    return null;
  }
  return text;
}

String? _character(Map<String, dynamic> flat) {
  if (flat.containsKey('characters') || flat.containsKey('character')) {
    final raw = flat.containsKey('characters')
        ? flat['characters']
        : flat['character'];
    if (raw == null) return _slug(flat);
    if (raw is! String) return null;
    final text = raw.trim();
    if (text.isEmpty || text.toLowerCase() == 'null') return _slug(flat);
    return text;
  }
  return _slug(flat);
}

String? _slug(Map<String, dynamic> flat) {
  final slug = flat['slug'];
  if (slug is! String) return null;
  final text = slug.trim();
  if (text.isEmpty) return null;
  return text;
}

String? _id(Object? raw) {
  if (raw is int) return raw.toString();
  if (raw is num && raw == raw.roundToDouble()) return raw.toInt().toString();
  if (raw is String && raw.trim().isNotEmpty) return raw.trim();
  return null;
}

int? _int(Object? raw) {
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

DateTime? _date(Object? raw) {
  if (raw == null) return null;
  if (raw is num) {
    if (raw == 0) return null;
    final millis = raw.abs() < 100000000000 ? raw * 1000 : raw;
    return DateTime.fromMillisecondsSinceEpoch(millis.round(), isUtc: true);
  }
  if (raw is String) {
    final text = raw.trim();
    if (text.isEmpty || text.toLowerCase() == 'null') return null;
    return DateTime.tryParse(text)?.toUtc();
  }
  return null;
}

Duration? _interval(Map<String, dynamic> flat) {
  final seconds = flat['interval_seconds'] ?? flat['interval'];
  if (seconds is num && seconds > 0) {
    return Duration(seconds: seconds.round());
  }
  final last = _date(flat['last_reviewed_at'] ?? flat['last_review_at']);
  final available = _date(flat['available_at']);
  if (last != null && available != null && available.isAfter(last)) {
    return available.difference(last);
  }
  return null;
}

int? _reviewCount(Map<String, dynamic> flat) {
  final meaning = _pair(flat, 'meaning_correct', 'meaning_incorrect');
  if (meaning != null) return meaning;
  return _pair(flat, 'reading_correct', 'reading_incorrect');
}

int? _pair(Map<String, dynamic> flat, String correctKey, String incorrectKey) {
  if (!flat.containsKey(correctKey) && !flat.containsKey(incorrectKey)) {
    return null;
  }
  return (_int(flat[correctKey]) ?? 0) + (_int(flat[incorrectKey]) ?? 0);
}

bool _preferAssignment(_Assignment next, _Assignment current) {
  int score(_Assignment item) {
    var value = 0;
    if (item.availableAt != null) value += 4;
    if (item.burnedAt != null) value += 2;
    if (item.srsStage != null) value += 1;
    if (item.startedAt != null || item.passedAt != null) value += 1;
    return value;
  }

  final nextScore = score(next);
  final currentScore = score(current);
  if (nextScore != currentScore) return nextScore > currentScore;
  final nextUpdated = next.updatedAt;
  final currentUpdated = current.updatedAt;
  if (nextUpdated != null && currentUpdated != null) {
    return nextUpdated.isAfter(currentUpdated);
  }
  return nextUpdated != null && currentUpdated == null;
}
