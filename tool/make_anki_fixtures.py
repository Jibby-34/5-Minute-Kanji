"""Build .apkg and .colpkg files with the installed Anki library.

Run with Anki's bundled Python. The files are fixtures for the importer tests.
"""

import os
import shutil
import sys

from anki.collection import Collection, DeckIdLimit, ExportAnkiPackageOptions

out_dir = sys.argv[1]
os.makedirs(out_dir, exist_ok=True)
work = os.path.join(out_dir, "_build")
os.makedirs(work, exist_ok=True)
col_path = os.path.join(work, "source.anki2")
if os.path.exists(col_path):
    os.remove(col_path)

col = Collection(col_path)
kanji = col.decks.id("Kanji Writing")
vocab = col.decks.id("Vocabulary")
basic = col.models.by_name("Basic")
assert basic is not None


def add(deck, front, back):
    note = col.new_note(basic)
    note["Front"] = front
    note["Back"] = back
    col.add_note(note, deck)
    return note


sun = add(kanji, "日", "sun")
add(kanji, "山に行きます。", "I go to the mountain.")
add(vocab, "山道", "mountain path")

card = col.get_card(col.find_cards(f"nid:{sun.id}")[0])
card.type = 2
card.queue = 2
card.ivl = 21
card.due = 10
card.reps = 4
card.factor = 2500
col.update_card(card)

modern = ExportAnkiPackageOptions(
    with_scheduling=True,
    with_deck_configs=False,
    legacy=False,
)
legacy = ExportAnkiPackageOptions(
    with_scheduling=True,
    with_deck_configs=False,
    legacy=True,
)
apkg = os.path.join(out_dir, "kanji.apkg")
legacy_apkg = os.path.join(out_dir, "kanji-legacy.apkg")
col.export_anki_package(out_path=apkg, options=modern, limit=DeckIdLimit(kanji))
col.export_anki_package(
    out_path=legacy_apkg,
    options=legacy,
    limit=DeckIdLimit(kanji),
)
col.close()

# Collection export closes the collection, so reopen it.
col = Collection(col_path)
colpkg = os.path.join(out_dir, "collection.colpkg")
legacy_colpkg = os.path.join(out_dir, "collection-legacy.colpkg")
col.export_collection_package(colpkg, include_media=False, legacy=False)
col = Collection(col_path)
col.export_collection_package(legacy_colpkg, include_media=False, legacy=True)
shutil.rmtree(work, ignore_errors=True)
print("wrote", out_dir)
