#!/usr/bin/env python3
"""Builds stroke order data: assets/seed/strokes.sqlite.gz.

From KanjiVG (https://kanjivg.tagaini.net, CC BY-SA 3.0, by Ulrich Apel and
contributors): for each kanji (and kana), its strokes as SVG path data, in
the order they're written, on KanjiVG's 109x109 grid. The app draws them one
by one on the kanji page.

Only the standard form of each character is kept (KanjiVG ids with a suffix,
like "-Kaisho", are alternative styles). Paths are stored as KanjiVG wrote
them, one stroke per line.

Separate from dictionary.sqlite so neither rebuild touches the other; the app
attaches it to the dictionary connection like the example sentences.

Usage: python3 build_strokes_db.py
Reads kanjivg/kanjivg-*.xml.gz (see tool/seed_db/README.md). Writes
../../assets/seed/strokes.sqlite.gz and out/strokes.sqlite for inspection.
"""
from __future__ import annotations

import gzip
import re
import shutil
import sqlite3
from pathlib import Path

from lxml import etree

HERE = Path(__file__).parent
SRC_DIR = HERE / "kanjivg"
OUT_DIR = HERE / "out"
RAW_PATH = OUT_DIR / "strokes.sqlite"
GZ_PATH = HERE / ".." / ".." / "assets" / "seed" / "strokes.sqlite.gz"

# Bump with strokesSchemaVersion in lib/data/dictionary_database.dart.
STROKES_SCHEMA_VERSION = 1

SCHEMA = f"""
-- A plain rowid table: rows are ~1 KB of path text, and WITHOUT ROWID spills
-- rows that size into overflow pages (it tripled the file).
CREATE TABLE stroke (
    ch TEXT NOT NULL PRIMARY KEY,   -- the character
    paths TEXT NOT NULL             -- SVG path data, one stroke per line, in order
);
PRAGMA user_version = {STROKES_SCHEMA_VERSION};
"""

_ID = re.compile(r"^kvg:kanji_([0-9a-f]{5})$")
_SPACES = re.compile(r"\s+")


def keep(cp: int) -> bool:
    """Kanji (CJK blocks) and kana; not ASCII, punctuation or symbols."""
    return (
        0x3041 <= cp <= 0x30FF  # hiragana, katakana
        or 0x3400 <= cp <= 0x4DBF  # CJK extension A
        or 0x4E00 <= cp <= 0x9FFF  # CJK unified
        or cp == 0x3005  # 々
    )


def main() -> None:
    sources = sorted(SRC_DIR.glob("kanjivg-*.xml.gz"))
    if not sources:
        raise SystemExit(f"No kanjivg-*.xml.gz in {SRC_DIR} (see tool/seed_db/README.md).")
    src = sources[-1]
    print(f"Reading {src.name}...")

    rows = []
    with gzip.open(src, "rb") as f:
        for _, el in etree.iterparse(f, events=("end",), tag="kanji"):
            m = _ID.match(el.get("id", ""))
            if m:
                cp = int(m.group(1), 16)
                if keep(cp):
                    # Every <path> under the kanji, in document order = stroke order.
                    paths = [_SPACES.sub(" ", p.get("d").strip()) for p in el.iter("path")]
                    if paths:
                        rows.append((chr(cp), "\n".join(paths)))
            el.clear()
    print(f"  {len(rows)} characters")

    OUT_DIR.mkdir(exist_ok=True)
    RAW_PATH.unlink(missing_ok=True)
    conn = sqlite3.connect(str(RAW_PATH))
    conn.executescript(SCHEMA)
    conn.executemany("INSERT INTO stroke VALUES (?,?)", rows)
    conn.commit()
    conn.execute("VACUUM")
    conn.close()

    GZ_PATH.parent.mkdir(parents=True, exist_ok=True)
    with RAW_PATH.open("rb") as s, gzip.open(GZ_PATH, "wb", compresslevel=9) as d:
        shutil.copyfileobj(s, d)
    print(f"Done: raw {RAW_PATH.stat().st_size / 1e6:.1f} MB -> gz {GZ_PATH.stat().st_size / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
