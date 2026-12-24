import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import '../../models/import_deck.dart';
import '../../models/import_result.dart';
import 'anki_scheduler.dart';
import 'anki_text.dart';

/// A note and the cards generated from it, with field text already plain.
class AnkiNoteRecord {
  const AnkiNoteRecord({
    required this.id,
    required this.notetypeName,
    required this.fields,
    required this.cards,
  });

  final String id;
  final String notetypeName;
  final List<AnkiPlainField> fields;
  final List<AnkiScheduleCard> cards;
}

class AnkiCollectionData {
  const AnkiCollectionData({
    required this.createdSeconds,
    required this.decks,
    required this.notes,
    required this.malformed,
    required this.notesExamined,
    required this.cardsExamined,
  });

  final int createdSeconds;
  final List<ImportDeck> decks;
  final List<AnkiNoteRecord> notes;
  final int malformed;
  final int notesExamined;
  final int cardsExamined;
}

/// Reads an Anki SQLite collection. The file is a temporary copy and is
/// deleted before this returns. Rows are walked with a cursor.
class AnkiDatabaseReader {
  const AnkiDatabaseReader();

  AnkiCollectionData read(Uint8List sqliteBytes) {
    if (sqliteBytes.length < 16 ||
        String.fromCharCodes(sqliteBytes.take(15)) != 'SQLite format 3') {
      throw const ImportException("That Anki collection couldn't be read.");
    }
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}anki-import-${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 32)}.db',
    );
    Database? db;
    try {
      file.writeAsBytesSync(sqliteBytes, flush: true);
      db = sqlite3.open(file.path, mode: OpenMode.readOnly);
      _registerUnicase(db);
      if (!_hasTable(db, 'notes') || !_hasTable(db, 'cards')) {
        throw const ImportException(
          "This Anki export uses a collection format this app can't read yet.",
        );
      }
      if (_isPlaceholder(db)) {
        throw const ImportException(
          'This package only contains an Anki update notice. Export it again from Anki.',
        );
      }
      return _read(db);
    } on ImportException {
      rethrow;
    } catch (_) {
      throw const ImportException("That Anki collection couldn't be read.");
    } finally {
      db?.close();
      if (file.existsSync()) file.deleteSync();
    }
  }
}

void _registerUnicase(Database db) {
  db.createCollation(
    name: 'unicase',
    function: (a, b) =>
        (a ?? '').toLowerCase().compareTo((b ?? '').toLowerCase()),
  );
}

AnkiCollectionData _read(Database db) {
  final created = _createdSeconds(db);
  final notetypeNames = _notetypeNames(db);
  final fieldNames = _fieldNames(db);
  final deckNames = _deckNames(db);
  final reviews = _lastReviews(db);

  final notes = <String, _NoteBuild>{};
  var notesExamined = 0;
  var malformed = 0;
  for (final row in _rows(db, 'SELECT id, mid, flds FROM notes')) {
    notesExamined++;
    final id = _text(row['id']);
    final fieldsRaw = row['flds'];
    if (id == null || fieldsRaw is! String) {
      malformed++;
      continue;
    }
    final mid = _text(row['mid']) ?? '';
    final names = fieldNames[mid] ?? const <String>[];
    final parts = fieldsRaw.split('\x1f');
    final fields = <AnkiPlainField>[];
    for (var i = 0; i < parts.length; i++) {
      final name = i < names.length ? names[i] : 'Field ${i + 1}';
      fields.add(classifyAnkiField(name, parts[i]));
    }
    notes[id] = _NoteBuild(
      id: id,
      notetypeName: notetypeNames[mid] ?? '',
      fields: fields,
      cards: [],
    );
  }

  final deckCounts = <String, int>{};
  var cardsExamined = 0;
  for (final row in _rows(
    db,
    'SELECT id, nid, did, type, queue, due, ivl, reps, lapses, mod, odue, odid FROM cards',
  )) {
    cardsExamined++;
    final noteId = _text(row['nid']);
    final note = noteId == null ? null : notes[noteId];
    if (note == null) {
      malformed++;
      continue;
    }
    final did = _text(row['did']) ?? '';
    final odid = _int(row['odid']);
    final home = odid > 0 ? '$odid' : did;
    deckCounts[home] = (deckCounts[home] ?? 0) + 1;
    final cardId = _text(row['id']);
    if (cardId == null || home.isEmpty) {
      malformed++;
      continue;
    }
    final reviewed = reviews[cardId];
    // In a filtered deck `due` is only a place in line. The real day waits in
    // `odue`, except for a learning card, whose `due` is still a time.
    final due = _int(row['due']);
    final homeDue = _int(row['odue']);
    final borrowed = odid > 0 && homeDue != 0 && due < 1000000000;
    note.cards.add(
      AnkiScheduleCard(
        id: cardId,
        deckId: home,
        type: _int(row['type']),
        queue: _int(row['queue']),
        due: borrowed ? homeDue : due,
        intervalDays: _int(row['ivl']),
        reps: _int(row['reps']),
        lapses: _int(row['lapses']),
        modSeconds: _int(row['mod']),
        lastReviewedAt: reviewed,
      ),
    );
  }

  final decks = <ImportDeck>[];
  final seen = <String>{};
  for (final deck in deckNames.entries) {
    seen.add(deck.key);
    decks.add(
      ImportDeck(
        id: deck.key,
        name: deck.value,
        cardCount: deckCounts[deck.key] ?? 0,
      ),
    );
  }
  for (final entry in deckCounts.entries) {
    if (seen.contains(entry.key)) continue;
    decks.add(
      ImportDeck(
        id: entry.key,
        name: 'Deck ${entry.key}',
        cardCount: entry.value,
      ),
    );
  }
  decks.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  return AnkiCollectionData(
    createdSeconds: created,
    decks: decks,
    notes: [for (final note in notes.values) note.finish()],
    malformed: malformed,
    notesExamined: notesExamined,
    cardsExamined: cardsExamined,
  );
}

class _NoteBuild {
  _NoteBuild({
    required this.id,
    required this.notetypeName,
    required this.fields,
    required this.cards,
  });

  final String id;
  final String notetypeName;
  final List<AnkiPlainField> fields;
  final List<AnkiScheduleCard> cards;

  AnkiNoteRecord finish() {
    return AnkiNoteRecord(
      id: id,
      notetypeName: notetypeName,
      fields: fields,
      cards: cards,
    );
  }
}

int _createdSeconds(Database db) {
  if (!_hasTable(db, 'col')) return 0;
  for (final row in _rows(db, 'SELECT crt FROM col LIMIT 1')) {
    return _int(row['crt']);
  }
  return 0;
}

Map<String, String> _notetypeNames(Database db) {
  if (_hasTable(db, 'notetypes') && _hasColumn(db, 'notetypes', 'name')) {
    final names = <String, String>{};
    for (final row in _rows(db, 'SELECT id, name FROM notetypes')) {
      final id = _text(row['id']);
      final name = row['name'];
      if (id == null || name is! String) continue;
      names[id] = name;
    }
    if (names.isNotEmpty) return names;
  }
  return _namesFromModels(db);
}

Map<String, List<String>> _fieldNames(Database db) {
  if (_hasTable(db, 'fields') && _hasColumn(db, 'fields', 'name')) {
    final grouped = <String, List<(int, String)>>{};
    for (final row in _rows(db, 'SELECT ntid, ord, name FROM fields')) {
      final id = _text(row['ntid']);
      final name = row['name'];
      if (id == null || name is! String) continue;
      grouped.putIfAbsent(id, () => []).add((_int(row['ord']), name));
    }
    if (grouped.isNotEmpty) {
      return grouped.map((id, pairs) {
        pairs.sort((a, b) => a.$1.compareTo(b.$1));
        return MapEntry(id, [for (final pair in pairs) pair.$2]);
      });
    }
  }
  return _fieldsFromModels(db);
}

Map<String, String> _deckNames(Database db) {
  if (_hasTable(db, 'decks') && _hasColumn(db, 'decks', 'name')) {
    final names = <String, String>{};
    for (final row in _rows(db, 'SELECT id, name FROM decks')) {
      final id = _text(row['id']);
      final name = row['name'];
      if (id == null || name is! String || name.isEmpty) continue;
      names[id] = name;
    }
    if (names.isNotEmpty) return names;
  }
  return _decksFromJson(db);
}

Map<String, DateTime> _lastReviews(Database db) {
  if (!_hasTable(db, 'revlog')) return const {};
  final reviews = <String, DateTime>{};
  for (final row in _rows(
    db,
    'SELECT cid, MAX(id) AS reviewed FROM revlog GROUP BY cid',
  )) {
    final id = _text(row['cid']);
    final stamp = _int(row['reviewed']);
    if (id == null || stamp < 100000000000) continue;
    reviews[id] = DateTime.fromMillisecondsSinceEpoch(stamp, isUtc: true);
  }
  return reviews;
}

Map<String, String> _namesFromModels(Database db) {
  final names = <String, String>{};
  for (final model in _models(db)) {
    names[model.id] = model.name;
  }
  return names;
}

Map<String, List<String>> _fieldsFromModels(Database db) {
  final fields = <String, List<String>>{};
  for (final model in _models(db)) {
    fields[model.id] = model.fields;
  }
  return fields;
}

Map<String, String> _decksFromJson(Database db) {
  final raw = _colText(db, 'decks');
  if (raw == null || raw.isEmpty) return const {};
  final decoded = _jsonMap(raw);
  if (decoded == null) return const {};
  final names = <String, String>{};
  for (final entry in decoded.entries) {
    final value = entry.value;
    if (value is! Map) continue;
    final name = value['name'];
    if (name is! String || name.isEmpty) continue;
    final id = value['id']?.toString() ?? entry.key;
    names[id] = name;
  }
  return names;
}

class _Model {
  const _Model({required this.id, required this.name, required this.fields});

  final String id;
  final String name;
  final List<String> fields;
}

List<_Model> _models(Database db) {
  final raw = _colText(db, 'models');
  if (raw == null || raw.isEmpty) return const [];
  final decoded = _jsonMap(raw);
  if (decoded == null) return const [];
  final models = <_Model>[];
  for (final entry in decoded.entries) {
    final value = entry.value;
    if (value is! Map) continue;
    final id = value['id']?.toString() ?? entry.key;
    final name = value['name'];
    final flds = value['flds'];
    final fields = <(int, String)>[];
    if (flds is List) {
      for (final field in flds) {
        if (field is! Map) continue;
        final fieldName = field['name'];
        if (fieldName is! String) continue;
        fields.add((_int(field['ord']), fieldName));
      }
    }
    fields.sort((a, b) => a.$1.compareTo(b.$1));
    models.add(
      _Model(
        id: id,
        name: name is String ? name : '',
        fields: [for (final field in fields) field.$2],
      ),
    );
  }
  return models;
}

String? _colText(Database db, String column) {
  if (!_hasTable(db, 'col') || !_hasColumn(db, 'col', column)) return null;
  for (final row in _rows(db, 'SELECT $column AS value FROM col LIMIT 1')) {
    final value = row['value'];
    if (value is String) return value;
  }
  return null;
}

Map<String, Object?>? _jsonMap(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    return decoded.map((key, value) => MapEntry(key.toString(), value));
  } catch (_) {
    return null;
  }
}

bool _isPlaceholder(Database db) {
  final rows = _rows(db, 'SELECT flds FROM notes LIMIT 4');
  if (rows.isEmpty || rows.length > 3) return false;
  return rows.every((row) {
    final fields = row['flds'];
    return fields is String &&
        fields.toLowerCase().contains('please update to the latest anki');
  });
}

bool _hasTable(Database db, String name) {
  final rows = _rows(
    db,
    "SELECT 1 AS present FROM sqlite_master WHERE type = 'table' AND name = ?",
    [name],
  );
  return rows.isNotEmpty;
}

bool _hasColumn(Database db, String table, String column) {
  for (final row in _rows(db, 'PRAGMA table_info($table)')) {
    if (row['name'] == column) return true;
  }
  return false;
}

List<Row> _rows(
  Database db,
  String sql, [
  List<Object?> parameters = const [],
]) {
  final stmt = db.prepare(sql);
  try {
    final cursor = stmt.selectCursor(parameters);
    final rows = <Row>[];
    while (cursor.moveNext()) {
      rows.add(cursor.current);
    }
    return rows;
  } finally {
    stmt.close();
  }
}

String? _text(Object? value) {
  if (value == null) return null;
  final text = value.toString();
  if (text.isEmpty) return null;
  return text;
}

int _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}
