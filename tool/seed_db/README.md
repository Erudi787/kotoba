# seed_db

Builds `assets/seed/content.sqlite` from JMdict + KANJIDIC2, filtered to
JLPT N5/N4 tier. Not written yet — needs two source files first:

- JMdict (XML) — http://www.edrdg.org/jmdict/edict_doc.html
- KANJIDIC2 (XML) — http://www.edrdg.org/kanjidic/kanjidic2/00_LICENCE.html

Both are EDRDG dictionary files, free under their license (attribution
required — see their license pages). Not fetched automatically; ask
before downloading anything into this repo.

Plan: parser script (Python, easier XML handling than Dart) reads both
files, filters entries to N5/N4 frequency tier, joins vocab entries to
their component kanji, writes `content.sqlite` matching the schema in
`lib/data/content_database.dart` (Vocab, Kanji tables).
