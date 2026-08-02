# seed_db

Builds `assets/seed/content.sqlite` from JMdict + KANJIDIC2, filtered to
JLPT N5/N4 tier.

Source files (not committed — see `.gitignore` — refetch as needed):

- JMdict (XML) — http://ftp.edrdg.org/pub/Nihongo/JMdict_e.gz
- KANJIDIC2 (XML) — http://www.edrdg.org/kanjidic/kanjidic2.xml.gz

Both are EDRDG dictionary files, free under their license (attribution
required — see http://www.edrdg.org/jmdict/edict_doc.html and
http://www.edrdg.org/kanjidic/kanjidic2/00_LICENCE.html).

## Leveling heuristic

JMdict itself has no JLPT field (that project was dropped from the
format). KANJIDIC2 still carries the legacy 4-level JLPT tag, so:

- **Kanji**: leveled directly from KANJIDIC2's legacy tag — old level 4
  → N5, old level 3 → N4. Untagged/higher-level kanji are dropped.
- **Vocab**: a kanji-containing word is N5 if every kanji in it is N5,
  N4 if every kanji is N5 or N4, otherwise dropped (out of tier). It
  also needs a JMdict priority tag (`news1`/`ichi1`/`spec1`/`spec2`/
  `gai1`) to be included, to keep the deck to common words. Kana-only
  words are kept as N5 if they carry a priority tag.

This is an approximation, not authoritative JLPT word lists — acceptable
for a personal v1 deck, not for a general-market product.

## Running it

```
curl -fLO http://ftp.edrdg.org/pub/Nihongo/JMdict_e.gz
curl -fLO http://www.edrdg.org/kanjidic/kanjidic2.xml.gz
gunzip -k JMdict_e.gz kanjidic2.xml.gz
python3 -m pip install lxml
python3 build_content_db.py
```

Writes `../../assets/seed/content.sqlite` (schema matches
`lib/data/content_database.dart` — Vocab, Kanji tables). Current output:
~7.6k vocab rows, 284 kanji rows.
