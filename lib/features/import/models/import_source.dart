/// Where a batch of kanji progress came from.
///
/// The shared matcher and migration do not branch on this. A new source adds
/// a value here and an importer that fills [ImportedKanji].
enum ImportSource {
  wanikani,
  anki;

  String get label => switch (this) {
    ImportSource.wanikani => 'WaniKani',
    ImportSource.anki => 'Anki',
  };
}

/// How an importer can receive data.
///
/// [api] is a token the source's own API accepts. [jsonFile] is a local text
/// export. [archiveFile] is a local package such as an Anki deck. All of
/// them end as the same normalized records.
enum ImportMethod { jsonFile, api, archiveFile }
