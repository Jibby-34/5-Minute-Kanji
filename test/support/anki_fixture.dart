import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:sqlite3/sqlite3.dart';

/// Builds an Anki collection and wraps it in an `.apkg` zip.
///
/// The schema matches the columns Anki reads: legacy JSON models, or the
/// schema 18 tables for notetypes, fields, and decks.
class AnkiFixture {
  AnkiFixture({
    this.created = 1577836800,
    this.schema18 = false,
    this.unicase = false,
  });

  /// Unix seconds. 1577836800 is 2020-01-01 UTC.
  final int created;
  final bool schema18;
  final bool unicase;

  final List<_Deck> _decks = [];
  final List<_Note> _notes = [];

  void deck(int id, String name) {
    _decks.add(_Deck(id, name));
  }

  void note({
    required int id,
    required List<String> fields,
    List<String> fieldNames = const ['Expression', 'Meaning'],
    String notetype = 'Kanji',
    int notetypeId = 100,
    required List<AnkiFixtureCard> cards,
  }) {
    _notes.add(
      _Note(
        id: id,
        fields: fields,
        fieldNames: fieldNames,
        notetype: notetype,
        notetypeId: notetypeId,
        cards: cards,
      ),
    );
  }

  Uint8List sqliteBytes() {
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}anki-fixture-${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}.db',
    );
    if (file.existsSync()) file.deleteSync();
    final db = sqlite3.open(file.path);
    try {
      if (unicase) {
        db.createCollation(
          name: 'unicase',
          function: (a, b) =>
              (a ?? '').toLowerCase().compareTo((b ?? '').toLowerCase()),
        );
      }
      _create(db);
      _insert(db);
    } finally {
      db.close();
    }
    final bytes = file.readAsBytesSync();
    file.deleteSync();
    return bytes;
  }

  Uint8List apkg({
    bool compressCollection = false,
    bool includeDummyAnki2 = false,
    bool pathTraversal = false,
    Uint8List? media,
    String collectionName = 'collection.anki21',
  }) {
    final db = sqliteBytes();
    final stored = compressCollection
        ? Uint8List.fromList(ZstdEncoder().encode(db))
        : db;
    final name = pathTraversal ? '../$collectionName' : collectionName;
    final archive = Archive()
      ..addFile(ArchiveFile(name, stored.length, stored))
      ..addFile(ArchiveFile('media', 2, utf8.encode('{}')));
    if (media != null) {
      archive.addFile(ArchiveFile('0', media.length, media));
    }
    if (includeDummyAnki2) {
      final dummy = _dummySqlite();
      archive.addFile(ArchiveFile('collection.anki2', dummy.length, dummy));
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  void _create(Database db) {
    final collate = unicase ? ' collate unicase' : '';
    db.execute('''
      CREATE TABLE col (
        id integer primary key,
        crt integer not null,
        mod integer not null,
        scm integer not null,
        ver integer not null,
        dty integer not null,
        usn integer not null,
        ls integer not null,
        conf text not null,
        models text not null,
        decks text not null,
        dconf text not null,
        tags text not null
      )
    ''');
    db.execute('''
      CREATE TABLE notes (
        id integer primary key,
        guid text not null,
        mid integer not null,
        mod integer not null,
        usn integer not null,
        tags text not null,
        flds text not null,
        sfld text not null,
        csum integer not null,
        flags integer not null,
        data text not null
      )
    ''');
    db.execute('''
      CREATE TABLE cards (
        id integer primary key,
        nid integer not null,
        did integer not null,
        ord integer not null,
        mod integer not null,
        usn integer not null,
        type integer not null,
        queue integer not null,
        due integer not null,
        ivl integer not null,
        factor integer not null,
        reps integer not null,
        lapses integer not null,
        left integer not null,
        odue integer not null,
        odid integer not null,
        flags integer not null,
        data text not null
      )
    ''');
    db.execute('''
      CREATE TABLE revlog (
        id integer primary key,
        cid integer not null,
        usn integer not null,
        ease integer not null,
        ivl integer not null,
        lastIvl integer not null,
        factor integer not null,
        time integer not null,
        type integer not null
      )
    ''');
    if (!schema18) return;
    db.execute('''
      CREATE TABLE notetypes (
        id integer primary key,
        name text$collate,
        mtime_secs integer not null,
        usn integer not null,
        config blob
      )
    ''');
    db.execute('''
      CREATE TABLE fields (
        ntid integer not null,
        ord integer not null,
        name text$collate,
        config blob,
        primary key (ntid, ord)
      )
    ''');
    db.execute('''
      CREATE TABLE decks (
        id integer primary key,
        name text$collate,
        mtime_secs integer not null,
        usn integer not null,
        common blob,
        kind blob
      )
    ''');
  }

  void _insert(Database db) {
    final models = <String, Object?>{};
    final seenTypes = <int>{};
    for (final note in _notes) {
      if (!seenTypes.add(note.notetypeId)) continue;
      models['${note.notetypeId}'] = {
        'id': note.notetypeId,
        'name': note.notetype,
        'flds': [
          for (var i = 0; i < note.fieldNames.length; i++)
            {'name': note.fieldNames[i], 'ord': i},
        ],
      };
    }
    final decks = <String, Object?>{
      for (final deck in _decks)
        '${deck.id}': {'id': deck.id, 'name': deck.name},
    };
    db.execute(
      'INSERT INTO col VALUES (?, ?, 0, 0, ?, 0, 0, 0, ?, ?, ?, ?, ?)',
      [
        1,
        created,
        schema18 ? 18 : 11,
        '',
        schema18 ? '' : jsonEncode(models),
        schema18 ? '' : jsonEncode(decks),
        '',
        '',
      ],
    );
    if (schema18) {
      final inserted = <int>{};
      for (final note in _notes) {
        if (!inserted.add(note.notetypeId)) continue;
        db.execute('INSERT INTO notetypes VALUES (?, ?, 0, 0, x\'\')', [
          note.notetypeId,
          note.notetype,
        ]);
        for (var i = 0; i < note.fieldNames.length; i++) {
          db.execute('INSERT INTO fields VALUES (?, ?, ?, x\'\')', [
            note.notetypeId,
            i,
            note.fieldNames[i],
          ]);
        }
      }
      for (final deck in _decks) {
        db.execute('INSERT INTO decks VALUES (?, ?, 0, 0, x\'\', x\'\')', [
          deck.id,
          deck.name,
        ]);
      }
    }
    for (final note in _notes) {
      db.execute(
        'INSERT INTO notes VALUES (?, ?, ?, ?, -1, ?, ?, ?, 0, 0, ?)',
        [
          note.id,
          'guid${note.id}',
          note.notetypeId,
          1600000000,
          '',
          note.fields.join('\x1f'),
          note.fields.first,
          '',
        ],
      );
      for (final card in note.cards) {
        db.execute(
          'INSERT INTO cards VALUES (?, ?, ?, ?, ?, -1, ?, ?, ?, ?, 2500, ?, ?, 0, ?, ?, 0, ?)',
          [
            card.id,
            note.id,
            card.deckId,
            card.ord,
            card.modSeconds,
            card.type,
            card.queue,
            card.due,
            card.interval,
            card.reps,
            card.lapses,
            card.odue,
            card.odid,
            '{}',
          ],
        );
        if (card.reviewedAtMillis != null) {
          db.execute(
            'INSERT INTO revlog VALUES (?, ?, -1, 3, ?, ?, 2500, 1000, 1)',
            [card.reviewedAtMillis, card.id, card.interval, card.interval],
          );
        }
      }
    }
  }
}

class AnkiFixtureCard {
  const AnkiFixtureCard({
    required this.id,
    this.deckId = 1,
    this.ord = 0,
    this.type = 2,
    this.queue = 2,
    this.due = 0,
    this.interval = 0,
    this.reps = 0,
    this.lapses = 0,
    this.modSeconds = 1600000000,
    this.odue = 0,
    this.odid = 0,
    this.reviewedAtMillis,
  });

  final int id;
  final int deckId;
  final int ord;
  final int type;
  final int queue;
  final int due;
  final int interval;
  final int reps;
  final int lapses;
  final int modSeconds;
  final int odue;
  final int odid;
  final int? reviewedAtMillis;
}

class _Deck {
  const _Deck(this.id, this.name);
  final int id;
  final String name;
}

class _Note {
  const _Note({
    required this.id,
    required this.fields,
    required this.fieldNames,
    required this.notetype,
    required this.notetypeId,
    required this.cards,
  });

  final int id;
  final List<String> fields;
  final List<String> fieldNames;
  final String notetype;
  final int notetypeId;
  final List<AnkiFixtureCard> cards;
}

Uint8List _dummySqlite() {
  final fixture = AnkiFixture()..deck(1, 'Default');
  fixture.note(
    id: 1,
    fields: const [
      'Please update to the latest Anki version, then import the file again.',
    ],
    fieldNames: const ['Front'],
    cards: const [AnkiFixtureCard(id: 1, type: 0, queue: 0)],
  );
  return fixture.sqliteBytes();
}
