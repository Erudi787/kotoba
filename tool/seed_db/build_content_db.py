#!/usr/bin/env python3
"""Builds assets/seed/content.sqlite from JMdict + KANJIDIC2 + KRADFILE-U,
filtered to JLPT N5/N4 tier. See tool/seed_db/README.md for source file
provenance.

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

Kanji also get a "components" breakdown for the app's learn-a-new-word
flow (word -> kanji -> components), sourced from KRADFILE-U's radical
decomposition. This is deliberately NOT an etymology/mnemonic generator:
most kanji are phono-semantic compounds (one component hints pronunciation,
not meaning), so asserting a causal "X + Y = meaning" story for all of them
would often just be wrong. Instead each kanji gets its real visual
components with their real dictionary meanings -- factual and sourced, not
invented. A handful of KRADFILE components are pure radical/stroke forms
with no KANJIDIC2 entry of their own (e.g. ⺅, the person-radical variant
"人べん"); those are glossed from RADICAL_NAMES below, a small
manually-verified table (not fetched -- there's no machine-readable EDRDG
file mapping these forms to English names).

Usage: python3 build_content_db.py
Reads JMdict_e, kanjidic2.xml, and kradfile-u from this directory
(gunzip'd already). Writes ../../assets/seed/content.sqlite.
"""
from __future__ import annotations

import json
import sqlite3
from pathlib import Path

from lxml import etree

HERE = Path(__file__).parent
JMDICT_PATH = HERE / "JMdict_e"
KANJIDIC_PATH = HERE / "kanjidic2.xml"
KRADFILE_PATH = HERE / "kradfile-u"
OUT_PATH = HERE / ".." / ".." / "assets" / "seed" / "content.sqlite"

# Bumped whenever this script changes the DB's shape -- read by
# lib/data/content_database.dart to invalidate stale on-device copies.
CONTENT_SCHEMA_VERSION = 4

# Legacy kanjidic2 <jlpt> levels: 4 = easiest (~old N5), 1 = hardest (~old N1).
OLD_LEVEL_TO_TIER = {4: "N5", 3: "N4"}

COMMON_PRIORITY_TAGS = {"news1", "ichi1", "spec1", "spec2", "gai1"}

# KRADFILE-U components that are pure radical/stroke forms, not standalone
# kanji -- so they have no KANJIDIC2 entry to pull a meaning from. Verified
# by hand against standard Kangxi radical references; kept small
# deliberately (only what our N5/N4 kanji set actually uses).
RADICAL_NAMES = {
    "⺅": "person",  # variant of 人, left-side form (にんべん)
    "⺌": "small",  # variant of 小, top form
    "⺹": "old",  # variant of 老, top form
    "⺾": "grass",  # variant of 艸, top form (くさかんむり)
    "⻏": "village, town",  # variant of 邑, right-side form (おおざと)
    "⻖": "hill, mound",  # variant of 阜, left-side form (こざとへん)
    "ノ": "stroke (slanting line)",
    "ハ": "eight; divide",  # variant of 八
    "マ": "stroke (hook)",
    "ヨ": "snout, hand",  # variant of 彐
    "辶": "movement, road",  # variant of 辵, left-side form (しんにょう)
    "｜": "stroke (vertical line)",
    "\U000201a2": "person",  # variant of 人, top form (ひとがしら)
}

SCHEMA = f"""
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
    jlpt_level TEXT NOT NULL,
    components TEXT NOT NULL,
    frequency_rank INTEGER NULL
);
PRAGMA user_version = {CONTENT_SCHEMA_VERSION};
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

        # KANJIDIC2's <freq> is a newspaper-frequency rank, 1 = most common
        # (about 2,500 kanji have one); missing for the rest.
        freq_el = elem.find("misc/freq")
        freq = int(freq_el.text) if freq_el is not None and freq_el.text else None

        result[literal_el.text] = {
            "level": tier,
            "meanings": ", ".join(meanings),
            "onyomi": ", ".join(onyomi),
            "kunyomi": ", ".join(kunyomi),
            "freq": freq,
        }
        elem.clear()
    return result


def parse_all_kanji_info(path: Path) -> dict[str, dict[str, str]]:
    """Returns {character: {meaning, on, kun}} for every kanji in KANJIDIC2
    (not just N5/N4) -- used to gloss component kanji that may themselves be
    outside our tier (e.g. 門, which only appears in more advanced words).
    `meaning` is the first English gloss; `on`/`kun` are the comma-joined
    on'yomi (katakana) and kun'yomi (hiragana) readings, '' if none."""
    result: dict[str, dict[str, str]] = {}
    context = etree.iterparse(str(path), events=("end",), tag="character")
    for _, elem in context:
        literal_el = elem.find("literal")
        if literal_el is None or not literal_el.text:
            elem.clear()
            continue
        meaning_el = elem.find("reading_meaning/rmgroup/meaning")
        if meaning_el is not None and meaning_el.text and "m_lang" not in meaning_el.attrib:
            readings = elem.findall("reading_meaning/rmgroup/reading")
            result[literal_el.text] = {
                "meaning": meaning_el.text,
                "on": ", ".join(r.text for r in readings if r.get("r_type") == "ja_on" and r.text),
                "kun": ", ".join(r.text for r in readings if r.get("r_type") == "ja_kun" and r.text),
            }
        elem.clear()
    return result


def parse_kradfile(path: Path) -> dict[str, list[str]]:
    """Returns {kanji: [component_char, ...]} from KRADFILE-U's
    'kanji : comp1 comp2 ...' lines."""
    result: dict[str, list[str]] = {}
    with path.open(encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line or line.startswith("#") or " : " not in line:
                continue
            kanji, comps = line.split(" : ", 1)
            result[kanji.strip()] = comps.strip().split()
    return result


def components_for_kanji(
    character: str,
    decomp: dict[str, list[str]],
    all_info: dict[str, dict[str, str]],
) -> str:
    """JSON list for one kanji's components, e.g. for 明:
    [{"c":"日","m":"day","on":"ニチ, ジツ","kun":"ひ, -び, -か"}, {"c":"月",...}].
    The app parses this (lib/data/study_session.dart) to show each
    component's meaning and, on tap, its readings in hiragana/katakana/romaji.
    Pure radical/stroke forms with no KANJIDIC2 entry fall back to
    RADICAL_NAMES and carry empty readings; a component is dropped only if
    it's the kanji's own sole self-entry (KRADFILE lists a few that way).
    Returns '' when there are no components (atomic kanji)."""
    parts = []
    for comp in decomp.get(character, []):
        if comp == character:
            continue
        info = all_info.get(comp)
        if info is not None:
            parts.append({"c": comp, "m": info["meaning"], "on": info["on"], "kun": info["kun"]})
        elif comp in RADICAL_NAMES:
            parts.append({"c": comp, "m": RADICAL_NAMES[comp], "on": "", "kun": ""})
    if not parts:
        return ""
    return json.dumps(parts, ensure_ascii=False, separators=(",", ":"))


# Old-tier rank so "worst kanji in the word wins" comparisons are simple.
TIER_RANK = {"N5": 0, "N4": 1}


def is_kanji(ch: str) -> bool:
    """True for CJK Unified Ideographs (kanji), false for kana, katakana,
    punctuation, digits, etc. `str.isalpha()` is NOT this -- it's True for
    hiragana/katakana too, which used to make this function treat okurigana
    (e.g. the きい in 大きい) as an untiered kanji and drop the whole word."""
    return "一" <= ch <= "鿿" or "㐀" <= ch <= "䶿"


def vocab_tier_for_kanji(kanji_form: str, kanji_levels: dict[str, dict]) -> str | None:
    """Highest (hardest) tier among the word's kanji, or None if any kanji
    is untiered (out of N5/N4 scope). Non-kanji characters (okurigana,
    punctuation) are ignored."""
    worst = "N5"
    for ch in kanji_form:
        if not is_kanji(ch):
            continue
        info = kanji_levels.get(ch)
        if info is None:
            return None
        if TIER_RANK[info["level"]] > TIER_RANK[worst]:
            worst = info["level"]
    return worst


def frequency_rank(pri_tags: list[str]) -> int:
    """Lower = more common; the app introduces new words in this order.

    JMdict's nfNN tags put the ~24,000 most common words into bands of 500
    (nf01 = the top 500), so the rank is simply the best band an entry has.
    Entries with a common-word tag but no nf band rank just after the last
    band (49), and anything else that merely carries a priority tag after
    that (50). Within a rank, order falls back to JMdict's own entry order
    -- the granularity is 500 words, not a strict per-word ranking."""
    bands = [int(t[2:]) for t in pri_tags if t.startswith("nf") and t[2:].isdigit()]
    if bands:
        return min(bands)
    if any(t in COMMON_PRIORITY_TAGS for t in pri_tags):
        return 49
    return 50


def parse_jmdict(path: Path, kanji_levels: dict[str, dict]):
    """Yields (kanji_form|None, reading, meaning, jlpt_level, frequency_rank)
    for entries that fall within the N5/N4 tier per the module-level
    heuristic."""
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

        pri_tags = [e.text for e in elem.xpath("k_ele/ke_pri | r_ele/re_pri") if e.text]
        has_priority = bool(pri_tags)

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

        yield (kanji_form, reading, meaning, tier, frequency_rank(pri_tags))
        elem.clear()


def main() -> None:
    if not JMDICT_PATH.exists() or not KANJIDIC_PATH.exists() or not KRADFILE_PATH.exists():
        raise SystemExit(
            f"Missing source files. Expected {JMDICT_PATH}, {KANJIDIC_PATH}, and "
            f"{KRADFILE_PATH} (gunzip the .gz files fetched into this directory first)."
        )

    print("Parsing KANJIDIC2...")
    kanji_levels = parse_kanjidic(KANJIDIC_PATH)
    print(f"  {len(kanji_levels)} kanji in N5/N4 tier")
    all_info = parse_all_kanji_info(KANJIDIC_PATH)

    print("Parsing KRADFILE-U...")
    decomp = parse_kradfile(KRADFILE_PATH)
    missing = [ch for ch in kanji_levels if ch not in decomp]
    if missing:
        print(f"  warning: {len(missing)} kanji have no KRADFILE-U decomposition: {missing}")

    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    if OUT_PATH.exists():
        OUT_PATH.unlink()

    conn = sqlite3.connect(str(OUT_PATH))
    conn.executescript(SCHEMA)

    conn.executemany(
        "INSERT INTO kanji (character, meanings, onyomi, kunyomi, jlpt_level, components, "
        "frequency_rank) VALUES (?, ?, ?, ?, ?, ?, ?)",
        [
            (
                ch,
                info["meanings"],
                info["onyomi"],
                info["kunyomi"],
                info["level"],
                components_for_kanji(ch, decomp, all_info),
                info["freq"],
            )
            for ch, info in kanji_levels.items()
        ],
    )
    conn.commit()
    print(f"  wrote {len(kanji_levels)} kanji rows")

    print("Parsing JMdict (this takes a minute, it's a big file)...")
    vocab_count = 0
    batch = []
    insert_vocab = (
        "INSERT INTO vocab (kanji_form, reading, meaning, jlpt_level, frequency_rank) "
        "VALUES (?, ?, ?, ?, ?)"
    )
    for row in parse_jmdict(JMDICT_PATH, kanji_levels):
        batch.append(row)
        vocab_count += 1
        if len(batch) >= 5000:
            conn.executemany(insert_vocab, batch)
            conn.commit()
            batch.clear()
    if batch:
        conn.executemany(insert_vocab, batch)
        conn.commit()
    print(f"  wrote {vocab_count} vocab rows")

    conn.execute("CREATE INDEX idx_vocab_jlpt ON vocab (jlpt_level)")
    conn.execute("CREATE INDEX idx_kanji_jlpt ON kanji (jlpt_level)")
    conn.commit()
    conn.close()
    print(f"Done: {OUT_PATH}")


if __name__ == "__main__":
    main()
