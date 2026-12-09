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
CONTENT_SCHEMA_VERSION = 5

# Legacy kanjidic2 <jlpt> levels: 4 = easiest (~old N5), 1 = hardest (~old N1).
OLD_LEVEL_TO_TIER = {4: "N5", 3: "N4"}

# N3: the legacy tags stop at 4 levels, and old level 2 is really N3 and N2
# together (739 kanji; the commonly cited sizes are ~370 each). So N3 is the
# N3_KANJI_COUNT most frequent (KANJIDIC2 newspaper rank) of old level 2.
OLD_LEVEL_N3_N2 = 2
N3_KANJI_COUNT = 370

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
    """Returns {character: {level, meanings, onyomi, kunyomi, freq}} for N5/N4/N3 kanji."""
    result: dict[str, dict] = {}
    n3_candidates: list[tuple[int, str]] = []  # (frequency rank, character), old level 2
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
        old_level = int(jlpt_el.text)
        tier = OLD_LEVEL_TO_TIER.get(old_level)
        if tier is None and old_level == OLD_LEVEL_N3_N2:
            tier = "N3?"  # decided below, once all of old level 2 has been seen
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

        if tier == "N3?":
            if freq is not None:
                n3_candidates.append((freq, literal_el.text))
            else:
                elem.clear()
                continue  # no frequency: can't rank it, leave it out of N3

        result[literal_el.text] = {
            "level": tier,
            "meanings": ", ".join(meanings),
            "onyomi": ", ".join(onyomi),
            "kunyomi": ", ".join(kunyomi),
            "freq": freq,
        }
        elem.clear()

    # The N3_KANJI_COUNT most frequent old-level-2 kanji are N3; the rest are N2
    # (out of scope, dropped).
    n3_candidates.sort()
    keep = {ch for _, ch in n3_candidates[:N3_KANJI_COUNT]}
    for _, ch in n3_candidates:
        if ch in keep:
            result[ch]["level"] = "N3"
        else:
            del result[ch]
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
TIER_RANK = {"N5": 0, "N4": 1, "N3": 2}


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


def load_previous_ids(path: Path):
    """Reads the previous build (the committed asset) so existing rows KEEP their
    ids. review_cards.content_id in people's review history points at these
    ids, so a rebuild that renumbered them would silently attach their history
    to the wrong words.

    Returns (kanji, vocab): {character: row} and {(kanji_form, reading, meaning):
    [rows in id order]}, each row a full tuple including its id. Empty on a first
    build.
    """
    kanji: dict[str, tuple] = {}
    vocab: dict[tuple, list[tuple]] = {}
    if not path.exists():
        return kanji, vocab
    old = sqlite3.connect(str(path))
    try:
        for row in old.execute(
            "SELECT id, character, meanings, onyomi, kunyomi, jlpt_level, components, "
            "frequency_rank FROM kanji ORDER BY id"
        ):
            kanji[row[1]] = row
        for row in old.execute(
            "SELECT id, kanji_form, reading, meaning, jlpt_level, frequency_rank "
            "FROM vocab ORDER BY id"
        ):
            vocab.setdefault((row[1] or "", row[2], row[3]), []).append(row)
    finally:
        old.close()
    return kanji, vocab


def main() -> None:
    if not JMDICT_PATH.exists() or not KANJIDIC_PATH.exists() or not KRADFILE_PATH.exists():
        raise SystemExit(
            f"Missing source files. Expected {JMDICT_PATH}, {KANJIDIC_PATH}, and "
            f"{KRADFILE_PATH} (gunzip the .gz files fetched into this directory first)."
        )

    print("Parsing KANJIDIC2...")
    kanji_levels = parse_kanjidic(KANJIDIC_PATH)
    print(f"  {len(kanji_levels)} kanji in N5/N4/N3 tiers")
    all_info = parse_all_kanji_info(KANJIDIC_PATH)

    print("Parsing KRADFILE-U...")
    decomp = parse_kradfile(KRADFILE_PATH)
    missing = [ch for ch in kanji_levels if ch not in decomp]
    if missing:
        print(f"  warning: {len(missing)} kanji have no KRADFILE-U decomposition: {missing}")

    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    old_kanji, old_vocab = load_previous_ids(OUT_PATH)
    print(f"  previous build: {len(old_kanji)} kanji, {sum(len(v) for v in old_vocab.values())} vocab (ids are kept)")
    if OUT_PATH.exists():
        OUT_PATH.unlink()

    conn = sqlite3.connect(str(OUT_PATH))
    conn.executescript(SCHEMA)

    next_kanji_id = max((r[0] for r in old_kanji.values()), default=0) + 1
    kanji_rows = []
    kept = new = 0
    for ch, info in kanji_levels.items():
        if ch in old_kanji:
            kid = old_kanji[ch][0]
            kept += 1
        else:
            kid = next_kanji_id
            next_kanji_id += 1
            new += 1
        kanji_rows.append((
            kid, ch, info["meanings"], info["onyomi"], info["kunyomi"], info["level"],
            components_for_kanji(ch, decomp, all_info), info["freq"],
        ))
    # A kanji in the previous build that this one no longer produces keeps its
    # row, unchanged: review history may point at it.
    carried = [r for ch, r in old_kanji.items() if ch not in kanji_levels]
    if carried:
        print(f"  warning: carrying over {len(carried)} previous kanji not in this build: "
              f"{[r[1] for r in carried]}")
    conn.executemany(
        "INSERT INTO kanji (id, character, meanings, onyomi, kunyomi, jlpt_level, components, "
        "frequency_rank) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
        sorted(kanji_rows + carried),
    )
    conn.commit()
    print(f"  wrote {len(kanji_rows) + len(carried)} kanji rows ({kept} kept their id, {new} new)")

    print("Parsing JMdict (this takes a minute, it's a big file)...")
    next_vocab_id = max((r[0] for rows in old_vocab.values() for r in rows), default=0) + 1
    # Previous rows still to be matched, per key, in id order (a few words share
    # a form and reading and differ only in meaning/order).
    pending = {k: list(v) for k, v in old_vocab.items()}
    vocab_rows = []
    kept = new = 0
    for kanji_form, reading, meaning, tier, freq in parse_jmdict(JMDICT_PATH, kanji_levels):
        key = (kanji_form or "", reading, meaning)
        if pending.get(key):
            vid = pending[key].pop(0)[0]
            kept += 1
        else:
            vid = next_vocab_id
            next_vocab_id += 1
            new += 1
        vocab_rows.append((vid, kanji_form, reading, meaning, tier, freq))
    carried = [r for rows in pending.values() for r in rows]
    if carried:
        print(f"  warning: carrying over {len(carried)} previous vocab rows not in this build "
              f"(e.g. {[(r[1], r[2]) for r in carried[:5]]})")
    insert_vocab = (
        "INSERT INTO vocab (id, kanji_form, reading, meaning, jlpt_level, frequency_rank) "
        "VALUES (?, ?, ?, ?, ?, ?)"
    )
    all_vocab = sorted(vocab_rows + carried)
    for i in range(0, len(all_vocab), 5000):
        conn.executemany(insert_vocab, all_vocab[i : i + 5000])
        conn.commit()
    print(f"  wrote {len(all_vocab)} vocab rows ({kept} kept their id, {new} new)")

    conn.execute("CREATE INDEX idx_vocab_jlpt ON vocab (jlpt_level)")
    conn.execute("CREATE INDEX idx_kanji_jlpt ON kanji (jlpt_level)")
    conn.commit()
    conn.close()
    print(f"Done: {OUT_PATH}")


if __name__ == "__main__":
    main()
