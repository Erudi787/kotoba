# kotoba

A personal Japanese-learning app for Android, built to be ADHD-friendly: open
it, do a few minutes, done. Not a general-market product; built for one
person's daily use (and their brother's UI polish).

Everything runs on the phone. No account, no server, no network needed after
install.

See [ARCHITECTURE.md](ARCHITECTURE.md) for the directory map, data flow,
schemas, dev setup and the detailed progress checklist.

## What it does

**Home** — today at a glance: what's due, what's new, a soft streak and the
last 7 days, words you met today, and your "tricky" words. One button starts a
session. Gear → Settings, chart → Stats.

**Reviews** — spaced repetition with FSRS-4.5 over JLPT N5, N4 and N3 vocabulary
and kanji (about 17,000 words and 654 kanji, most common first), plus any words you
add from the Dictionary. A new word gets a short walkthrough first: the word
with a real example sentence, then each of its kanji and what they're made of.
Then flashcards: show the answer, rate it Missed / Struggled / Got it / Easy.
Sessions are short by design (15 cards or 5 minutes by default, adjustable).
Words you keep missing get a "Tricky word" badge and extra help on the back.
🔊 says the reading aloud.

**Dictionary** — all of JMdict (218k entries) and KANJIDIC2 (13k kanji),
offline. Search in kanji, kana, English, or romaji (`taberu` finds 食べる).
Entries show readings with romaji, meanings with usage tags, real example
sentences (Tatoeba), and **other ways to say it**, grouped from polite and
honorific to casual and slang. Kanji pages show readings, components, words
using the kanji, and **animated stroke order**. "Add to my study list" puts
any word into your reviews. Before you search, it offers something to explore:
today's word, phrase, real sentence and kanji (or "Show me others"), and you
can **browse** it like a book: by kind of word (verbs, adjectives, phrases,
four-character idioms, proverbs, onomatopoeia, polite or casual words,
loanwords, counters, particles...) in あいうえお order with a kana index, kanji
by school grade, or all 61k example sentences, shortest first.

**Quiz** — short, low-stakes rounds on words you've met. Eight modes: Mixed,
Multiple choice, Fill the gap (real sentences), Formal or casual, My misses,
My added words, Matching (pairs), and Typing (type the reading in kana or
romaji). Hints (3, one back every 15 minutes) cross out a wrong answer and
explain why it's wrong. A miss brings that word's review forward; nothing is
scored over time.

**Stats** — how many words and kanji you know, how much you'd likely remember
right now (the scheduler's own estimate), 30-day retention, reviews per day
and what's due this week. Informational only: no goals, no "you're behind".

**Settings** — cards per session, session time limit, light/dark theme, show
romaji, an optional gentle daily reminder (skipped once you've studied that
day), backup and restore (with undo), and credits.

## Design principles

- **Zero friction start**: open the app, one tap to a review.
- **Short sessions with a real end**: a card or time cap, then a clear "done".
  Studying more is offered quietly, never pushed.
- **One thing per screen**, one action at a time. No forms mid-review.
- **Immediate feedback**: color and sound on every rating.
- **No guilt**: a missed day is an empty circle, not a reset. No scores to
  keep up, no nagging (the reminder is off unless you turn it on).
- **Real data over invented content**: meanings, registers, sentences,
  components and stroke order all come from established open datasets, not
  made-up mnemonics or etymology.
- **Never lose progress**: additive database migrations tested on real files,
  backups with undo, and all-or-nothing restores.

## Stack

Flutter (Android), local-first:

- `drift` + SQLite for your progress (`kotoba_review_state.sqlite`: review
  state and history, study list, recent lookups, settings).
- Read-only bundled data, built offline by Python scripts in `tool/seed_db/`:
  the N5-N3 study deck (`content.sqlite`), the full dictionary, example
  sentences and stroke order (`*.sqlite.gz`, unpacked on first use).
- The phone's own text-to-speech for pronunciation; local notifications for
  the reminder. No backend.

## Data sources and licences

| Data | Source | Licence |
|---|---|---|
| Dictionary, kanji, components | [JMdict, KANJIDIC2, KRADFILE](https://www.edrdg.org/) (EDRDG) | CC BY-SA 4.0 |
| Example sentences | [Tatoeba](https://tatoeba.org) (+ Tanaka Corpus word index) | CC BY 2.0 FR |
| Stroke order | [KanjiVG](https://kanjivg.tagaini.net) (Ulrich Apel and contributors) | CC BY-SA 3.0 |

All are credited in the app (Settings → Credits & licences). Source files are
downloaded at build time and not committed; see
[tool/seed_db/README.md](tool/seed_db/README.md).

## Building

```
flutter pub get
flutter test
flutter build apk --release --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

On Windows with a space in the user name, delete `build/app/intermediates/flutter`
before each build (see ARCHITECTURE.md → Dev environment). `adb install -r`
keeps your data: release builds are signed with the same debug key.

## Non-goals

Speaking/output practice, kana drills, gamification beyond a soft streak,
multiple decks, accounts or cloud sync (backups cover moving phones), iOS
and web (Android is the only target that's been run).

## Phases

0. Scaffold, Flutter init, seed-data build — **done**.
1. Core SRS loop: FSRS, review screen, session cap, local persistence —
   **done**, in daily use on a real phone since 2026-11.
1.5. Home, offline dictionary, quiz — **done**.
1.6. Quality of life (backup, audio, settings, stats, reminder, tricky words,
   stroke order) — **done**.
2. N3 tier expansion — **done** (study deck now N5-N3).
3. Grammar points as reviewable cards.
4. Listening cards.

## Status

Functionally complete for everything above, with 338 tests (many against the
real shipped data files) and checked on the phone. The visuals are still
mostly default Material 3 with an indigo seed color and the default Flutter app
icon: that's the open lane for UI polish (GitHub issues #1–#6).
