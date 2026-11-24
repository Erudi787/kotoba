#!/usr/bin/env python3
"""Builds the offline dictionary: assets/seed/dictionary.sqlite.gz.

Separate from content.sqlite on purpose. content.sqlite is the small N5/N4
study deck the review loop draws from; this is the full lookup dictionary
(all of JMdict and all of KANJIDIC2) behind the Dictionary tab. Keeping them
apart means a dictionary rebuild never touches the study content, and the
study content stays tiny.

What's stored, and why:

- entry / form / sense: every JMdict entry with its written forms and
  senses. Senses keep their register and usage tags as compact codes (hon,
  hum, pol, col, sl, vulg, fam, derog, arch, ...) so the app can show "formal /
  casual / slang" and group alternatives by register. JMdict marks a neutral
  word by the *absence* of such a tag.
- gloss: one row per individual English gloss, normalised ("to eat" -> "eat"),
  so "other ways to say it" is a cheap lookup of entries sharing a gloss.
- gloss_fts: full-text search over each entry's English meanings.
- xref: JMdict's own cross-references and antonyms, kept as raw text.
- tag: code -> human description, for display.
- kanji_info: every KANJIDIC2 kanji (readings, meanings, strokes, grade,
  frequency) plus its KRADFILE components (same JSON as content.sqlite).

The result is gzipped: it's tens of MB raw, and the app inflates it once on
first run (the same copy-on-first-run step content.sqlite already uses).

Usage: python3 build_dictionary_db.py
Reads JMdict_e, kanjidic2.xml and kradfile-u from this directory (the same
files build_content_db.py uses). Writes ../../assets/seed/dictionary.sqlite.gz
and, for local inspection, out/dictionary.sqlite (gitignored).
"""
from __future__ import annotations

import gzip
import json
import re
import shutil
import sqlite3
from pathlib import Path

from lxml import etree

from build_content_db import (
    COMMON_PRIORITY_TAGS,
    components_for_kanji,
    frequency_rank,
    parse_all_kanji_info,
    parse_kradfile,
)

HERE = Path(__file__).parent
JMDICT_PATH = HERE / "JMdict_e"
KANJIDIC_PATH = HERE / "kanjidic2.xml"
KRADFILE_PATH = HERE / "kradfile-u"
OUT_DIR = HERE / "out"
RAW_PATH = OUT_DIR / "dictionary.sqlite"
GZ_PATH = HERE / ".." / ".." / "assets" / "seed" / "dictionary.sqlite.gz"

# Bump with DICTIONARY_SCHEMA_VERSION in lib/data/dictionary_database.dart
# whenever the shape or the format of a column changes.
DICTIONARY_SCHEMA_VERSION = 1

# Keep only the first few glosses of the first few senses in the gloss index;
# the long tail adds a lot of size for almost no extra "alternatives" value.
MAX_GLOSS_SENSES = 4
MAX_GLOSSES_PER_SENSE = 4

SCHEMA = f"""
CREATE TABLE entry (
    id INTEGER NOT NULL PRIMARY KEY,
    headword TEXT NOT NULL,
    reading TEXT NOT NULL,
    common INTEGER NOT NULL,
    freq_rank INTEGER NOT NULL
);
-- The big tables are WITHOUT ROWID (index-organised): a plain table plus a
-- separate index stores every string twice, and this is mostly strings.
CREATE TABLE form (
    entry_id INTEGER NOT NULL,
    text TEXT NOT NULL,
    kind INTEGER NOT NULL,
    common INTEGER NOT NULL,
    info TEXT NOT NULL,
    PRIMARY KEY (entry_id, text, kind)
) WITHOUT ROWID;
CREATE TABLE sense (
    entry_id INTEGER NOT NULL,
    idx INTEGER NOT NULL,
    pos TEXT NOT NULL,
    misc TEXT NOT NULL,
    field TEXT NOT NULL,
    dial TEXT NOT NULL,
    note TEXT NOT NULL,
    only_forms TEXT NOT NULL,
    glosses TEXT NOT NULL,
    PRIMARY KEY (entry_id, idx)
) WITHOUT ROWID;
-- Entry-level: which entries share an English gloss. An entry's own glosses
-- are recomputed from sense.glosses in the app, so no entry_id index is needed.
CREATE TABLE gloss (
    norm TEXT NOT NULL,
    entry_id INTEGER NOT NULL,
    PRIMARY KEY (norm, entry_id)
) WITHOUT ROWID;
CREATE TABLE xref (
    entry_id INTEGER NOT NULL,
    sense_idx INTEGER NOT NULL,
    kind TEXT NOT NULL,
    target TEXT NOT NULL,
    PRIMARY KEY (entry_id, sense_idx, kind, target)
) WITHOUT ROWID;
CREATE TABLE tag (
    code TEXT NOT NULL PRIMARY KEY,
    description TEXT NOT NULL
);
CREATE TABLE kanji_info (
    character TEXT NOT NULL PRIMARY KEY,
    meanings TEXT NOT NULL,
    onyomi TEXT NOT NULL,
    kunyomi TEXT NOT NULL,
    grade INTEGER NULL,
    strokes INTEGER NULL,
    jlpt_old INTEGER NULL,
    freq INTEGER NULL,
    components TEXT NOT NULL
);
-- Word search over an entry's English meanings. Contentless (the text itself
-- is not stored again; rowid IS the entry id) and detail=column (no phrase
-- positions: word / prefix / AND queries work, exact phrases don't).
CREATE VIRTUAL TABLE gloss_fts USING fts5(text, content='', detail=column, tokenize='unicode61');
PRAGMA user_version = {DICTIONARY_SCHEMA_VERSION};
"""

INDEXES = """
CREATE INDEX idx_form_text ON form (text, entry_id);
"""

_PAREN = re.compile(r"\([^)]*\)")
_LEAD = re.compile(r"^(to|a|an|the) ")


def normalise_gloss(g: str) -> str:
    """'to eat (esp. a meal)' -> 'eat'; so the verb "to eat" and the noun
    "eat" meet, which is what a synonym lookup wants."""
    s = _PAREN.sub("", g).strip().lower()
    s = _LEAD.sub("", s)
    return re.sub(r"\s+", " ", s).strip()


def read_entities(path: Path) -> dict[str, str]:
    """{code: description} from the <!ENTITY ...> declarations in JMdict's
    DOCTYPE header, e.g. hon -> 'honorific or respectful (sonkeigo) language'."""
    pattern = re.compile(r'<!ENTITY\s+(\S+)\s+"([^"]*)">')
    entities: dict[str, str] = {}
    with path.open(encoding="utf-8") as f:
        for line in f:
            m = pattern.match(line)
            if m:
                entities[m.group(1)] = m.group(2)
            elif line.startswith("]>"):
                break
    return entities


def build_kanji_info(conn: sqlite3.Connection) -> int:
    all_info = parse_all_kanji_info(KANJIDIC_PATH)
    decomp = parse_kradfile(KRADFILE_PATH)

    rows = []
    context = etree.iterparse(str(KANJIDIC_PATH), events=("end",), tag="character")
    for _, elem in context:
        literal = elem.findtext("literal")
        if not literal:
            elem.clear()
            continue

        def intval(path: str) -> int | None:
            t = elem.findtext(path)
            return int(t) if t and t.isdigit() else None

        readings = elem.findall("reading_meaning/rmgroup/reading")
        meanings = [
            m.text
            for m in elem.findall("reading_meaning/rmgroup/meaning")
            if m.text and "m_lang" not in m.attrib
        ]
        rows.append(
            (
                literal,
                ", ".join(meanings),
                ", ".join(r.text for r in readings if r.get("r_type") == "ja_on" and r.text),
                ", ".join(r.text for r in readings if r.get("r_type") == "ja_kun" and r.text),
                intval("misc/grade"),
                intval("misc/stroke_count"),
                intval("misc/jlpt"),
                intval("misc/freq"),
                components_for_kanji(literal, decomp, all_info),
            )
        )
        elem.clear()

    conn.executemany("INSERT INTO kanji_info VALUES (?,?,?,?,?,?,?,?,?)", rows)
    return len(rows)


def build_entries(conn: sqlite3.Connection, code_of: dict[str, str]) -> tuple[int, int]:
    def codes(elems) -> list[str]:
        return [code_of.get(e.text, e.text) for e in elems if e.text]

    n_entries = n_senses = 0
    entry_rows, form_rows, sense_rows = [], [], []
    gloss_rows, xref_rows, fts_rows = [], [], []

    # OR IGNORE: JMdict can repeat a form or xref within an entry, and these
    # tables' primary keys are the (de-duplicating) storage order.
    def flush() -> None:
        conn.executemany("INSERT INTO entry VALUES (?,?,?,?,?)", entry_rows)
        conn.executemany("INSERT OR IGNORE INTO form VALUES (?,?,?,?,?)", form_rows)
        conn.executemany("INSERT OR IGNORE INTO sense VALUES (?,?,?,?,?,?,?,?,?)", sense_rows)
        conn.executemany("INSERT OR IGNORE INTO gloss VALUES (?,?)", gloss_rows)
        conn.executemany("INSERT OR IGNORE INTO xref VALUES (?,?,?,?)", xref_rows)
        conn.executemany("INSERT INTO gloss_fts (rowid, text) VALUES (?,?)", fts_rows)
        for rows in (entry_rows, form_rows, sense_rows, gloss_rows, xref_rows, fts_rows):
            rows.clear()

    context = etree.iterparse(str(JMDICT_PATH), events=("end",), tag="entry")
    for _, e in context:
        ent_id = int(e.findtext("ent_seq"))

        pri_tags: list[str] = []
        forms = []
        for k in e.findall("k_ele"):
            pri = [p.text for p in k.findall("ke_pri") if p.text]
            pri_tags += pri
            forms.append((k.findtext("keb"), 0, bool(pri), ",".join(codes(k.findall("ke_inf")))))
        for r in e.findall("r_ele"):
            pri = [p.text for p in r.findall("re_pri") if p.text]
            pri_tags += pri
            forms.append((r.findtext("reb"), 1, bool(pri), ",".join(codes(r.findall("re_inf")))))
        forms = [f for f in forms if f[0]]
        if not forms:
            e.clear()
            continue

        kanji_forms = [f for f in forms if f[1] == 0]
        reading_forms = [f for f in forms if f[1] == 1]
        reading = reading_forms[0][0] if reading_forms else forms[0][0]
        headword = kanji_forms[0][0] if kanji_forms else reading
        common = any(t in COMMON_PRIORITY_TAGS or t.startswith("nf") for t in pri_tags)
        entry_rows.append((ent_id, headword, reading, int(common), frequency_rank(pri_tags) if pri_tags else 99))
        for text, kind, is_common, info in forms:
            form_rows.append((ent_id, text, kind, int(is_common), info))

        # JMdict convention: a sense with no <pos> inherits the previous one's.
        last_pos = ""
        all_glosses: list[str] = []
        for idx, s in enumerate(e.findall("sense")):
            pos = ",".join(codes(s.findall("pos"))) or last_pos
            last_pos = pos
            glosses = [g.text for g in s.findall("gloss") if g.text]
            all_glosses += glosses
            only = [x.text for x in s.findall("stagk") + s.findall("stagr") if x.text]
            sense_rows.append(
                (
                    ent_id,
                    idx,
                    pos,
                    ",".join(codes(s.findall("misc"))),
                    ",".join(codes(s.findall("field"))),
                    ",".join(codes(s.findall("dial"))),
                    "; ".join(x.text for x in s.findall("s_inf") if x.text),
                    ",".join(only),
                    "; ".join(glosses),
                )
            )
            for kind in ("xref", "ant"):
                for x in s.findall(kind):
                    if x.text:
                        xref_rows.append((ent_id, idx, kind, x.text))
            if idx < MAX_GLOSS_SENSES:
                for g in glosses[:MAX_GLOSSES_PER_SENSE]:
                    n = normalise_gloss(g)
                    if n:
                        gloss_rows.append((n, ent_id))
            n_senses += 1

        fts_rows.append((ent_id, " | ".join(all_glosses)))
        n_entries += 1
        if len(entry_rows) >= 5000:
            flush()
        e.clear()

    flush()
    return n_entries, n_senses


def main() -> None:
    for p in (JMDICT_PATH, KANJIDIC_PATH, KRADFILE_PATH):
        if not p.exists():
            raise SystemExit(f"Missing source file {p} (see tool/seed_db/README.md).")

    OUT_DIR.mkdir(exist_ok=True)
    RAW_PATH.unlink(missing_ok=True)
    conn = sqlite3.connect(str(RAW_PATH))
    conn.executescript(SCHEMA)

    print("Reading JMdict tag codes...")
    entities = read_entities(JMDICT_PATH)
    code_of = {desc: code for code, desc in entities.items()}
    conn.executemany("INSERT INTO tag VALUES (?,?)", entities.items())
    print(f"  {len(entities)} tags")

    print("Parsing JMdict (a minute or two)...")
    n_entries, n_senses = build_entries(conn, code_of)
    conn.commit()
    print(f"  {n_entries} entries, {n_senses} senses")

    print("Parsing KANJIDIC2 + KRADFILE...")
    n_kanji = build_kanji_info(conn)
    conn.commit()
    print(f"  {n_kanji} kanji")

    print("Indexing and compacting...")
    conn.executescript(INDEXES)
    conn.execute("INSERT INTO gloss_fts(gloss_fts) VALUES('optimize')")
    conn.commit()
    conn.execute("VACUUM")
    conn.close()

    GZ_PATH.parent.mkdir(parents=True, exist_ok=True)
    with RAW_PATH.open("rb") as src, gzip.open(GZ_PATH, "wb", compresslevel=9) as dst:
        shutil.copyfileobj(src, dst)

    raw_mb = RAW_PATH.stat().st_size / 1e6
    gz_mb = GZ_PATH.stat().st_size / 1e6
    print(f"Done: raw {raw_mb:.1f} MB -> gz {gz_mb:.1f} MB at {GZ_PATH.resolve()}")


if __name__ == "__main__":
    main()
