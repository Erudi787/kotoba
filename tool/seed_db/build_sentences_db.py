#!/usr/bin/env python3
"""Builds the example sentences: assets/seed/sentences.sqlite.gz.

Japanese sentences with English translations from Tatoeba (https://tatoeba.org,
CC BY 2.0 FR), linked to dictionary entries so an entry page can show a few
real sentences using the word.

Linking uses Tatoeba's Japanese index (jpn_indices.csv, the "B-lines" of the
Tanaka Corpus), which lists the dictionary form of every word in a sentence,
conjugated ones included: 食べた is indexed as 食べる{食べた}. Plain text
matching would miss most verbs and adjectives, so this is what makes the
examples useful. A token looks like

    headword(reading){surface}[sense](#jmdict_seq)~

where everything after the headword is optional: (reading) disambiguates,
{surface} is how it appears in the sentence when that differs, [sense] is a
JMdict sense number, (#seq) pins an exact JMdict entry, and ~ marks a sentence
checked as a good example of that word.

Separate from dictionary.sqlite so neither rebuild touches the other.

Usage: python3 build_sentences_db.py
Reads from tatoeba/ (see tool/seed_db/README.md): jpn_sentences.tsv.bz2,
eng_sentences.tsv.bz2, jpn_indices.csv; and out/dictionary.sqlite (run
build_dictionary_db.py first). Writes ../../assets/seed/sentences.sqlite.gz and
out/sentences.sqlite for local inspection.
"""
from __future__ import annotations

import bz2
import gzip
import re
import shutil
import sqlite3
from collections import defaultdict
from pathlib import Path

HERE = Path(__file__).parent
SRC = HERE / "tatoeba"
JPN_PATH = SRC / "jpn_sentences.tsv.bz2"
ENG_PATH = SRC / "eng_sentences.tsv.bz2"
INDEX_PATH = SRC / "jpn_indices.csv"
DICT_PATH = HERE / "out" / "dictionary.sqlite"
OUT_DIR = HERE / "out"
RAW_PATH = OUT_DIR / "sentences.sqlite"
GZ_PATH = HERE / ".." / ".." / "assets" / "seed" / "sentences.sqlite.gz"

# Bump with sentencesSchemaVersion in lib/data/dictionary_database.dart.
SENTENCES_SCHEMA_VERSION = 2

# Examples kept per entry. Particles and です would otherwise link to tens of
# thousands of sentences each; a learner reads two or three.
MAX_PER_ENTRY = 5
# Very long sentences are hard to read on a phone and rarely the best example.
MAX_JP_CHARS = 40

# Insults and threats JMdict doesn't tag. Whole forms, not fragments: "ばか"
# alone would also catch every ばかり ("only").
HARSH_PHRASES = [
    '死ね', '殺す', '殺せ', '殺してやる', 'ぶっ殺', 'くたばれ', '消えろ', '黙れ',
    '馬鹿', 'バカ', 'ばかやろう', 'バカヤロー', 'くそったれ', 'クソ', '畜生', 'ちくしょう',
]
HARSH_TAGS = {'vulg', 'derog', 'X'}

SCHEMA = f"""
CREATE TABLE sentence (
    id INTEGER NOT NULL PRIMARY KEY,   -- Tatoeba Japanese sentence id
    jp TEXT NOT NULL,
    en TEXT NOT NULL,
    en_id INTEGER NOT NULL,            -- Tatoeba English sentence id
    everyday INTEGER NOT NULL          -- 1 = fine to show unasked (browse list, Today);
                                       -- 0 = harsh (vulgar/derogatory words, insults)
);
CREATE TABLE example (
    entry_id INTEGER NOT NULL,         -- JMdict entry id (= dictionary entry.id)
    rank INTEGER NOT NULL,             -- 0 = best
    sentence_id INTEGER NOT NULL,
    surface TEXT NOT NULL,             -- the word as it appears in jp, to highlight
    PRIMARY KEY (entry_id, rank)
) WITHOUT ROWID;
PRAGMA user_version = {SENTENCES_SCHEMA_VERSION};
"""

# headword, then any of (reading) (#seq) {surface} [sense] ~ in any order.
_TOKEN = re.compile(r"^([^(\[{~]+)((?:\([^)]*\)|\[[^\]]*\]|\{[^}]*\}|~)*)$")
_PART = re.compile(r"\(([^)]*)\)|\[([^\]]*)\]|\{([^}]*)\}|(~)")


def parse_token(token: str):
    """-> (headword, reading, surface, seq, good) or None."""
    m = _TOKEN.match(token)
    if not m:
        return None
    headword = m.group(1)
    reading = surface = None
    seq = None
    good = False
    for paren, _sense, brace, tilde in _PART.findall(m.group(2)):
        if paren:
            if paren.startswith("#"):
                seq = int(paren[1:]) if paren[1:].isdigit() else None
            else:
                reading = paren
        elif brace:
            surface = brace
        elif tilde:
            good = True
    return headword, reading, surface, seq, good


def read_tsv_bz2(path: Path, wanted: set[int] | None = None) -> dict[int, str]:
    out: dict[int, str] = {}
    with bz2.open(path, "rt", encoding="utf-8") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 3 or not parts[0].isdigit():
                continue
            sid = int(parts[0])
            if wanted is None or sid in wanted:
                out[sid] = parts[2]
    return out


def main() -> None:
    for p in (JPN_PATH, ENG_PATH, INDEX_PATH, DICT_PATH):
        if not p.exists():
            raise SystemExit(f"Missing {p} (see tool/seed_db/README.md).")

    print("Reading dictionary forms...")
    d = sqlite3.connect(str(DICT_PATH))
    by_form: dict[str, set[int]] = defaultdict(set)
    for entry_id, text in d.execute("SELECT entry_id, text FROM form"):
        by_form[text].add(entry_id)
    order = {eid: (0 if common else 1, rank) for eid, common, rank in d.execute("SELECT id, common, freq_rank FROM entry")}
    # Entries whose main sense is vulgar, derogatory or X-rated.
    harsh_entries = {
        eid for eid, misc in d.execute("SELECT entry_id, misc FROM sense WHERE idx = 0")
        if HARSH_TAGS & set(misc.split(',')) if misc
    }
    d.close()
    print(f"  {len(order)} entries")

    def resolve(headword: str, reading: str | None, seq: int | None) -> int | None:
        if seq is not None and seq in order:
            return seq
        ids = by_form.get(headword, set())
        if reading:
            narrowed = ids & by_form.get(reading, set())
            ids = narrowed or ids
        if not ids:
            return None
        return min(ids, key=lambda i: order[i])

    print("Reading the index...")
    index: list[tuple[int, int, str]] = []
    with INDEX_PATH.open(encoding="utf-8") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) == 3 and parts[0].isdigit() and parts[1].isdigit():
                index.append((int(parts[0]), int(parts[1]), parts[2]))
    print(f"  {len(index)} indexed sentences")

    print("Reading sentences (the English file is large)...")
    jp = read_tsv_bz2(JPN_PATH, {j for j, _, _ in index})
    en = read_tsv_bz2(ENG_PATH, {e for _, e, _ in index})
    print(f"  {len(jp)} Japanese, {len(en)} English")

    # entry -> candidates (good?, length, sentence id, surface)
    candidates: dict[int, list[tuple[int, int, int, str]]] = defaultdict(list)
    # Sentences using a harsh word anywhere (every indexed word, not just the
    # ones kept as examples) or a harsh phrase.
    harsh: set[int] = {j for j, t in jp.items() if any(w in t for w in HARSH_PHRASES)}
    unresolved = 0
    for jid, eid, bline in index:
        text = jp.get(jid)
        if text is None or eid not in en or len(text) > MAX_JP_CHARS:
            continue
        seen: set[int] = set()
        for token in bline.split():
            parsed = parse_token(token)
            if parsed is None:
                continue
            headword, reading, surface, seq, good = parsed
            entry_id = resolve(headword, reading, seq)
            if entry_id is None:
                unresolved += 1
                continue
            if entry_id in harsh_entries:
                harsh.add(jid)
            if entry_id in seen:
                continue
            seen.add(entry_id)
            candidates[entry_id].append((0 if good else 1, len(text), jid, surface or headword))
    print(f"  {len(candidates)} entries with examples ({unresolved} tokens not in the dictionary)")

    OUT_DIR.mkdir(exist_ok=True)
    RAW_PATH.unlink(missing_ok=True)
    conn = sqlite3.connect(str(RAW_PATH))
    conn.executescript(SCHEMA)

    used: set[int] = set()
    rows = []
    for entry_id, cands in candidates.items():
        # Checked-good examples first, then shorter (easier) sentences.
        cands.sort()
        for rank, (_, _, jid, surface) in enumerate(cands[:MAX_PER_ENTRY]):
            rows.append((entry_id, rank, jid, surface))
            used.add(jid)
    conn.executemany("INSERT INTO example VALUES (?,?,?,?)", rows)

    # A sentence can appear on several index lines (one per translation, some
    # with none); keep the first that has an English sentence.
    en_of: dict[int, int] = {}
    for j, e, _ in index:
        if e in en:
            en_of.setdefault(j, e)
    conn.executemany(
        "INSERT INTO sentence VALUES (?,?,?,?,?)",
        ((j, jp[j], en[en_of[j]], en_of[j], 0 if j in harsh else 1) for j in sorted(used)),
    )
    print(f"  {len(used & harsh)} kept as word examples but marked not-everyday (harsh)")
    conn.commit()
    conn.execute("VACUUM")
    conn.close()
    print(f"  {len(rows)} examples over {len(used)} sentences")

    GZ_PATH.parent.mkdir(parents=True, exist_ok=True)
    with RAW_PATH.open("rb") as src, gzip.open(GZ_PATH, "wb", compresslevel=9) as dst:
        shutil.copyfileobj(src, dst)
    print(f"Done: raw {RAW_PATH.stat().st_size / 1e6:.1f} MB -> gz {GZ_PATH.stat().st_size / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
