#!/usr/bin/env python3
"""Builds assets/seed/content.sqlite from JMdict + KANJIDIC2, filtered to
JLPT N5/N4 tier. See tool/seed_db/README.md for source file provenance.

JMdict has no JLPT field (the JLPT project was dropped from the format).
KANJIDIC2 still carries the legacy 4-level JLPT tag though, so kanji are
leveled directly from that (old level 4 -> N5, old level 3 -> N4; higher
levels and untagged kanji are out of v1's scope). Vocab entries are leveled
by the level of their component kanji: a word is N5 only if every kanji in
it is N5, otherwise N4 if every kanji is N5 or N4; words with any kanji
outside that set, or with no legacy JLPT tag at all, are dropped. Kana-only
words are kept as N5 if they carry a JMdict priority tag (common-word
marker) since elementary-level kana vocab typically isn't kanji-written.
Words with kanji but no priority tag are also dropped -- this is a personal
N5/N4 deck, not a full dictionary.

Usage: python3 build_content_db.py
Reads JMdict_e and kanjidic2.xml from this directory (gunzip'd already).
Writes ../../assets/seed/content.sqlite.
"""
from __future__ import annotations

import sqlite3
from pathlib import Path

from lxml import etree

HERE = Path(__file__).parent
JMDICT_PATH = HERE / "JMdict_e"
KANJIDIC_PATH = HERE / "kanjidic2.xml"
OUT_PATH = HERE / ".." / ".." / "assets" / "seed" / "content.sqlite"

# Legacy kanjidic2 <jlpt> levels: 4 = easiest (~old N5), 1 = hardest (~old N1).
OLD_LEVEL_TO_TIER = {4: "N5", 3: "N4"}

COMMON_PRIORITY_TAGS = {"news1", "ichi1", "spec1", "spec2", "gai1"}

SCHEMA = """
CREATE TABLE vocab (
    id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
    kanji_form TEXT NULL,
    reading TEXT NOT NULL,
    meaning TEXT NOT NULL,
    jlpt_level TEXT NOT NULL,
    frequency_rank INTEGER NULL
);
CREATE TABLE kanji (
    id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
    character TEXT NOT NULL,
    meanings TEXT NOT NULL,
    onyomi TEXT NOT NULL,
    kunyomi TEXT NOT NULL,
    jlpt_level TEXT NOT NULL
);
"""


def parse_kanjidic(path: Path) -> dict[str, dict]:
    """Returns {character: {level, meanings, onyomi, kunyomi}} for N5/N4 kanji."""
    result: dict[str, dict] = {}
    context = etree.iterparse(str(path), events=("end",), tag="character")
    for _, elem in context:
        literal_el = elem.find("literal")
        if literal_el is None or not literal_el.text:
            elem.clear()
            continue
        jlpt_el = elem.find("misc/jlpt")
        if jlpt_el is None or jlpt_el.text is None:
            elem.clear()
            continue
        tier = OLD_LEVEL_TO_TIER.get(int(jlpt_el.text))
        if tier is None:
            elem.clear()
            continue

        meanings = [
            m.text
            for m in elem.findall("reading_meaning/rmgroup/meaning")
            if m.text and "m_lang" not in m.attrib
        ]
        onyomi = [
            r.text
            for r in elem.findall("reading_meaning/rmgroup/reading")
            if r.get("r_type") == "ja_on" and r.text
        ]
        kunyomi = [
            r.text
            for r in elem.findall("reading_meaning/rmgroup/reading")
            if r.get("r_type") == "ja_kun" and r.text
        ]

        result[literal_el.text] = {
            "level": tier,
            "meanings": ", ".join(meanings),
            "onyomi": ", ".join(onyomi),
            "kunyomi": ", ".join(kunyomi),
        }
        elem.clear()
    return result


# Old-tier rank so "worst kanji in the word wins" comparisons are simple.
TIER_RANK = {"N5": 0, "N4": 1}


def vocab_tier_for_kanji(kanji_form: str, kanji_levels: dict[str, dict]) -> str | None:
    """Highest (hardest) tier among the word's kanji, or None if any kanji
    is untiered (out of N5/N4 scope)."""
    worst = "N5"
    for ch in kanji_form:
        info = kanji_levels.get(ch)
        if info is None:
            if not ch.isalpha():
                continue  # punctuation/iteration marks etc, ignore
            return None
        if TIER_RANK[info["level"]] > TIER_RANK[worst]:
            worst = info["level"]
    return worst


def parse_jmdict(path: Path, kanji_levels: dict[str, dict]):
    """Yields (kanji_form|None, reading, meaning, jlpt_level) for entries
    that fall within the N5/N4 tier per the module-level heuristic."""
    context = etree.iterparse(str(path), events=("end",), tag="entry")
    for _, elem in context:
        k_ele = elem.find("k_ele")
        r_ele = elem.find("r_ele")
        if r_ele is None:
            elem.clear()
            continue
        reb_el = r_ele.find("reb")
        if reb_el is None or not reb_el.text:
            elem.clear()
            continue
        reading = reb_el.text

        gloss_el = elem.find("sense/gloss")
        if gloss_el is None or not gloss_el.text:
            elem.clear()
            continue
        meaning = gloss_el.text

        has_priority = bool(elem.xpath("k_ele/ke_pri | r_ele/re_pri"))

        if k_ele is not None:
            keb_el = k_ele.find("keb")
            kanji_form = keb_el.text if keb_el is not None else None
        else:
            kanji_form = None

        if kanji_form:
            tier = vocab_tier_for_kanji(kanji_form, kanji_levels)
            if tier is None or not has_priority:
                elem.clear()
                continue
        else:
            if not has_priority:
                elem.clear()
                continue
            tier = "N5"

        yield (kanji_form, reading, meaning, tier)
        elem.clear()


def main() -> None:
    if not JMDICT_PATH.exists() or not KANJIDIC_PATH.exists():
        raise SystemExit(
            f"Missing source files. Expected {JMDICT_PATH} and {KANJIDIC_PATH} "
            "(gunzip the .gz files fetched into this directory first)."
        )

    print("Parsing KANJIDIC2...")
    kanji_levels = parse_kanjidic(KANJIDIC_PATH)
    print(f"  {len(kanji_levels)} kanji in N5/N4 tier")

    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    if OUT_PATH.exists():
        OUT_PATH.unlink()

    conn = sqlite3.connect(str(OUT_PATH))
    conn.executescript(SCHEMA)

    conn.executemany(
        "INSERT INTO kanji (character, meanings, onyomi, kunyomi, jlpt_level) "
        "VALUES (?, ?, ?, ?, ?)",
        [
            (ch, info["meanings"], info["onyomi"], info["kunyomi"], info["level"])
            for ch, info in kanji_levels.items()
        ],
    )
    conn.commit()
    print(f"  wrote {len(kanji_levels)} kanji rows")

    print("Parsing JMdict (this takes a minute, it's a big file)...")
    vocab_count = 0
    batch = []
    for kanji_form, reading, meaning, tier in parse_jmdict(JMDICT_PATH, kanji_levels):
        batch.append((kanji_form, reading, meaning, tier))
        vocab_count += 1
        if len(batch) >= 5000:
            conn.executemany(
                "INSERT INTO vocab (kanji_form, reading, meaning, jlpt_level) "
                "VALUES (?, ?, ?, ?)",
                batch,
            )
            conn.commit()
            batch.clear()
    if batch:
        conn.executemany(
            "INSERT INTO vocab (kanji_form, reading, meaning, jlpt_level) "
            "VALUES (?, ?, ?, ?)",
            batch,
        )
        conn.commit()
    print(f"  wrote {vocab_count} vocab rows")

    conn.execute("CREATE INDEX idx_vocab_jlpt ON vocab (jlpt_level)")
    conn.execute("CREATE INDEX idx_kanji_jlpt ON kanji (jlpt_level)")
    conn.commit()
    conn.close()
    print(f"Done: {OUT_PATH}")


if __name__ == "__main__":
    main()
