# seed_db

Builds `assets/seed/content.sqlite` from JMdict + KANJIDIC2 + KRADFILE-U,
filtered to JLPT N5/N4 tier.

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

- **Kanji**: leveled directly from KANJIDIC2's legacy tag — old level 4
  → N5, old level 3 → N4. Untagged/higher-level kanji are dropped.
- **Vocab**: a kanji-containing word is N5 if every kanji in it is N5,
  N4 if every kanji is N5 or N4, otherwise dropped (out of tier). It
  also needs a JMdict priority tag (`news1`/`ichi1`/`spec1`/`spec2`/
  `gai1`) to be included, to keep the deck to common words. Kana-only
  words are kept as N5 if they carry a priority tag.

This is an approximation, not authoritative JLPT word lists — acceptable
for a personal v1 deck, not for a general-market product.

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
~9.2k vocab rows, 284 kanji rows. Changing the DB's shape *or the format of a
column* (as with `components` moving from a string to JSON) means bumping
`CONTENT_SCHEMA_VERSION` in this script and the matching
`_expectedContentSchemaVersion` in `content_database.dart`, together, so
on-device copies get replaced. Currently 4.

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
