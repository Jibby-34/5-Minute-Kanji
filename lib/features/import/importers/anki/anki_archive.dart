import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../models/import_result.dart';

/// Pulls the collection database out of an `.apkg` or `.colpkg` zip.
///
/// Media files are not decompressed. Entry names are not used as filesystem
/// paths, so a zip-slip name cannot write outside the archive.
class AnkiArchive {
  const AnkiArchive();

  static const maxCollectionBytes = 256 * 1024 * 1024;

  Uint8List collectionBytes(Uint8List package) {
    if (package.isEmpty) {
      throw const ImportException("That file isn't an Anki package.");
    }
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(package);
    } catch (_) {
      throw const ImportException("That file isn't an Anki package.");
    }

    final found = <String, Uint8List>{};
    for (final entry in archive) {
      if (!entry.isFile) continue;
      final base = _collectionBase(entry.name);
      if (base == null) continue;
      if (entry.size > maxCollectionBytes) {
        throw const ImportException(
          'That Anki collection is too large to import.',
        );
      }
      final bytes = entry.readBytes();
      if (bytes == null) continue;
      if (bytes.length > maxCollectionBytes) {
        throw const ImportException(
          'That Anki collection is too large to import.',
        );
      }
      found[base] = bytes;
    }
    if (found.isEmpty) {
      throw const ImportException(
        "That package doesn't contain an Anki collection.",
      );
    }

    final newest = found['collection.anki21b'];
    if (newest != null) return _sqlite('collection.anki21b', newest);
    for (final name in ['collection.anki21', 'collection.anki2']) {
      final bytes = found[name];
      if (bytes == null) continue;
      return _sqlite(name, bytes);
    }
    throw const ImportException(
      "That package doesn't contain an Anki collection.",
    );
  }
}

const List<int> _sqliteMagic = [
  83,
  81,
  76,
  105,
  116,
  101,
  32,
  102,
  111,
  114,
  109,
  97,
  116,
];
const List<int> _zstdMagic = [0x28, 0xB5, 0x2F, 0xFD];

String? _collectionBase(String raw) {
  final name = raw.replaceAll('\\', '/');
  if (name.split('/').contains('..')) return null;
  final base = name.split('/').last;
  const allowed = {
    'collection.anki21b',
    'collection.anki21',
    'collection.anki2',
  };
  if (!allowed.contains(base)) return null;
  return base;
}

Uint8List _sqlite(String name, Uint8List bytes) {
  if (_startsWith(bytes, _sqliteMagic)) return bytes;
  if (name == 'collection.anki21b' && _startsWith(bytes, _zstdMagic)) {
    try {
      final decoded = ZstdDecoder().decodeBytes(bytes);
      if (decoded.length > AnkiArchive.maxCollectionBytes) {
        throw const ImportException(
          'That Anki collection is too large to import.',
        );
      }
      if (!_startsWith(decoded, _sqliteMagic)) {
        throw const ImportException("That Anki collection couldn't be read.");
      }
      return decoded;
    } on ImportException {
      rethrow;
    } catch (_) {
      throw const ImportException("That Anki collection couldn't be read.");
    }
  }
  throw const ImportException(
    "This Anki export uses a collection format this app can't read yet.",
  );
}

bool _startsWith(List<int> bytes, List<int> magic) {
  if (bytes.length < magic.length) return false;
  for (var i = 0; i < magic.length; i++) {
    if (bytes[i] != magic[i]) return false;
  }
  return true;
}
