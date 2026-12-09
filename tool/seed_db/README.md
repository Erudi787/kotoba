# seed_db

Offline builders for the app's bundled, read-only data. Run by hand when the
data should change, never at app build time; outputs land in `assets/seed/`
and are committed.

| Script | Output | From |
|---|---|---|
| `build_content_db.py` | `content.sqlite`: the N5-N3 study deck | JMdict + KANJIDIC2 + KRADFILE-U |
| `build_dictionary_db.py` | `dictionary.sqlite.gz`: full dictionary + kanji | same files, unfiltered |
| `build_sentences_db.py` | `sentences.sqlite.gz`: example sentences | Tatoeba (see below) |
| `build_strokes_db.py` | `strokes.sqlite.gz`: stroke order | KanjiVG (see below) |

Each stamps a schema version (`PRAGMA user_version`) that must match a
constant in the Dart code; bump both together. The first sections below are
about `build_content_db.py`.

Source files (not committed — see `.gitignore` — refetch as needed):

- JMdict (XML) — http://ftp.edrdg.org/pub/Nihongo/JMdict_e.gz
- KANJIDIC2 (XML) — http://www.edrdg.org/kanjidic/kanjidic2.xml.gz
- KRADFILE-U (kanji radical decomposition) —
  http://ftp.edrdg.org/pub/Nihongo/kradfile-u.gz

All three are EDRDG dictionary files, free under their license
(attribution required — see http://www.edrdg.org/jmdict/edict_doc.html,
http://www.edrdg.org/kanjidic/kanjidic2/00_LICENCE.html, and
http://www.kanjicafe.com/kradfile_license.htm).

## Leveling heuristic

JMdict itself has no JLPT field (that project was dropped from the
format). KANJIDIC2 still carries the legacy 4-level JLPT tag, so:

- **Kanji**: leveled from KANJIDIC2's legacy tag. Old level 4 → N5, old
  level 3 → N4. Old level 2 is really N3 and N2 together (739 kanji), so N3
  is its `N3_KANJI_COUNT` (370, the commonly cited N3 size) most frequent
  kanji by KANJIDIC2's newspaper rank. Untagged or harder kanji are dropped.
- **Vocab**: a kanji-containing word gets the level of its hardest kanji (N5,
  N4 or N3), or is dropped if any kanji is out of tier. It also needs a JMdict
  priority tag (`news1`/`ichi1`/`spec1`/`spec2`/`gai1`) to be included, to keep
  the deck to common words. Kana-only words are kept as N5 if they carry a
  priority tag.

This is an approximation, not authoritative JLPT word lists — acceptable
for a personal deck, not for a general-market product.

## Row ids are stable (important)

`review_cards.content_id` in the app's progress database is `vocab.id` /
`kanji.id` from this file. If a rebuild renumbered rows, everyone's review
history would silently attach to the wrong words. So the builder reads the
previous `assets/seed/content.sqlite` first: rows it still produces (matched
on kanji form + reading + meaning, in id order for the few exact duplicates)
keep their id, new rows are numbered after the highest existing id, and any
old row it no longer produces is carried over unchanged with a warning.
`test/content_asset_test.dart` checks every id in
`test/fixtures/content_ids_v4.tsv` against the shipped file. When the deck
grows, add a newer fixture; never edit old rows. Always run the builder from a
checkout whose `assets/seed/content.sqlite` is the committed one.

## Kanji component breakdown

Each kanji also gets a `components` field for the app's learn-a-new-word
flow (word → kanji → components). It's a JSON list, e.g. for 間:

```json
[{"c":"日","m":"day","on":"ニチ, ジツ","kun":"ひ, -び, -か"},
 {"c":"門","m":"gate","on":"モン","kun":"かど, と"}]
```

(`c` character, `m` meaning, `on`/`kun` on'yomi and kun'yomi; `''` for a kanji
with no components.) The app shows the meanings in the walkthrough and, when
a component is tapped, its readings in hiragana, katakana and romaji, which is
why the readings travel with each component: many components (門 above) are
outside the N5/N4 kanji table, so the app couldn't look them up at runtime.

This is deliberately **not** an etymology or mnemonic generator: most kanji
are phono-semantic compounds (one component hints pronunciation, not
meaning), so asserting a causal "sun + moon = bright" story for every
kanji would often just be wrong. Instead each kanji gets its real visual
components (from KRADFILE-U) paired with their real dictionary meanings and
readings (from KANJIDIC2) — factual and sourced, not invented.

A handful of KRADFILE-U components (⺅, ⺌, ⺹, ⺾, ⻏, ⻖, ノ, ハ, マ, ヨ, 辶,
｜, 𠆢) are pure radical/stroke forms with no KANJIDIC2 entry of their
own, so they're glossed from `RADICAL_NAMES` in the script — a small
hand-verified table, since there's no machine-readable EDRDG file mapping
these forms to English names. They carry empty readings (about 119 of the
~714 component entries), and the app says "no reading" for them.

## Running it

```
curl -fLO http://ftp.edrdg.org/pub/Nihongo/JMdict_e.gz
curl -fLO http://www.edrdg.org/kanjidic/kanjidic2.xml.gz
curl -fLO http://ftp.edrdg.org/pub/Nihongo/kradfile-u.gz
gunzip -k JMdict_e.gz kanjidic2.xml.gz kradfile-u.gz
python3 -m pip install lxml
python3 build_content_db.py
```

Writes `../../assets/seed/content.sqlite` (schema matches
`lib/data/content_database.dart` — Vocab, Kanji tables). Current output:
~17.1k vocab rows, 654 kanji rows (N5-N3). Changing the DB's shape *or the format of a
column* (as with `components` moving from a string to JSON) means bumping
`CONTENT_SCHEMA_VERSION` in this script and the matching
`_expectedContentSchemaVersion` in `content_database.dart`, together, so
on-device copies get replaced. Currently 5.

## Introduction order (`frequency_rank`)

The app introduces new cards by `frequency_rank`, ascending, so day one is
everyday words rather than whatever happens to sort first.

- **Vocab:** JMdict's `nfNN` priority tags split the ~24,000 most common words
  into bands of 500 (`nf01` = top 500). `frequency_rank` is the best band an
  entry has (1–48). Words tagged common but with no band get 49, and anything
  else that just carries a priority tag gets 50. Granularity is therefore a
  500-word band, not a strict per-word ranking; within a band the order is
  JMdict's own (kana) order. Ordering ignores the N5/N4 tier on purpose: the
  vocab tier is a heuristic, and N5-first would mean ~6,000 mostly uncommon
  kana-only "N5" words before the first common N4 one.
- **Kanji:** KANJIDIC2's `<freq>` (newspaper-frequency rank, 1 = most common).
  Kanji keep N5-before-N4 (the legacy JLPT tag is a real signal there), then
  by this rank.

## Example sentences (`build_sentences_db.py`)

Builds `assets/seed/sentences.sqlite.gz`: Japanese sentences with English
translations from [Tatoeba](https://tatoeba.org), licensed **CC BY 2.0 FR**
(attribution required; the app's credits screen names Tatoeba and its
contributors). Source files go in `tatoeba/` (gitignored):

```
mkdir -p tatoeba && cd tatoeba
curl -fLO https://downloads.tatoeba.org/exports/per_language/jpn/jpn_sentences.tsv.bz2   # ~3.4 MB
curl -fLO https://downloads.tatoeba.org/exports/per_language/eng/eng_sentences.tsv.bz2   # ~25 MB
curl -fLO https://downloads.tatoeba.org/exports/per_language/jpn/jpn-eng_links.tsv.bz2   # ~1.5 MB
curl -fLO https://downloads.tatoeba.org/exports/jpn_indices.tar.bz2                      # ~2.9 MB
tar -xjf jpn_indices.tar.bz2
cd .. && python3 build_sentences_db.py   # needs out/dictionary.sqlite: run build_dictionary_db.py first
```

Sentences are linked to dictionary entries through `jpn_indices.csv` (the
Tanaka Corpus "B-lines"), which gives the dictionary form of every word in a
sentence, conjugated ones included (`食べる{食べた}`), so verbs and adjectives
get examples, not just nouns. Per entry: at most 5, sentences checked as good
examples (`~`) first, then shorter ones; sentences over 40 characters are
skipped. `jpn-eng_links` is not read by the builder (the index carries the
English id) but is kept for reference. Output (2026-11): 28k entries with
examples, 61k sentences, 8.6 MB raw / 3.9 MB gzipped. Each sentence carries
`everyday` (0 for 248 harsh ones: a vulgar/derogatory/X-tagged word anywhere in
it per the word index, or an insult from `HARSH_PHRASES`); schema version 2. Changing its shape means
bumping `SENTENCES_SCHEMA_VERSION` here and `sentencesSchemaVersion` in
`lib/data/dictionary_database.dart` together.

## Stroke order (`build_strokes_db.py`)

Builds `assets/seed/strokes.sqlite.gz`: each kanji's (and kana's) strokes, in
writing order, as SVG path data on a 109x109 grid, from
[KanjiVG](https://kanjivg.tagaini.net) (CC BY-SA 3.0, Ulrich Apel and
contributors; credited on the app's Credits screen). Source in `kanjivg/`
(gitignored):

```
mkdir -p kanjivg && cd kanjivg
curl -fLO https://github.com/KanjiVG/kanjivg/releases/download/r20260714/kanjivg-20260714.xml.gz   # ~3.6 MB
cd .. && python3 build_strokes_db.py
```

Only standard forms are kept (ids without a style suffix), kanji and kana
only. Output (2026-11): 6,601 characters, 7.6 MB raw / 2.7 MB gzipped. A
plain rowid table on purpose: WITHOUT ROWID spilled the ~1 KB rows into
overflow pages and tripled the file. Bump `STROKES_SCHEMA_VERSION` here and
`strokesSchemaVersion` in `lib/data/dictionary_database.dart` together.
