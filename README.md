# kotoba

Personal JP language app, ADHD-friendly. Not a general-market product —
built for one user's daily use.

See [ARCHITECTURE.md](ARCHITECTURE.md) for the directory map, data flow,
dev environment setup, and the detailed progress checklist.

## Design principles

- Zero friction start: app open → review card, <2 taps.
- Sessions capped at 15 cards or 5 min, hard stop.
- One card, one action per screen. No forms mid-review.
- Immediate feedback (color + audio), no delay.
- Soft streaks — missed day dims, doesn't reset.

## Core loop (v1)

SRS review engine (FSRS), vocab + kanji combined in one deck, JLPT
N5/N4 tier. New vocab words get a one-time learn walkthrough (word →
each component kanji → its real components, from KRADFILE/KANJIDIC2 —
not invented etymology) before their first graded rep; everything else
goes straight to reveal/rate. No grammar, listening, or speaking output
in v1 — see non-goals below.

## Stack

Flutter (mobile), local-first via `drift`/sqlite. No backend for v1 —
network round-trips are friction. Two on-device DBs:

- `content.sqlite` — read-only, bundled asset, built offline by
  `tool/seed_db` from JMdict + KANJIDIC2.
- `kotoba_review_state.sqlite` — read-write, app-owned, holds FSRS
  scheduling state + review logs.

## Non-goals (v1)

Grammar drills, listening/immersion, kana drills, speaking/output,
gamification beyond soft streaks, multi-deck management, cloud sync.

## Phases

0. Repo scaffold, Flutter init, seed-data build script — **done**.
1. Core SRS loop MVP: FSRS engine, review screen, session cap, local
   persistence. Ship when usable daily. — **built, Android build
   pipeline verified, not yet run on an actual device** (see
   [ARCHITECTURE.md](ARCHITECTURE.md) for the detailed checklist).
1.5. Home screen (done) and an offline dictionary: look up words, kanji and
   phrases, see register (formal / casual / slang) and alternatives, example
   sentences (Tatoeba), and add words to your study list. See
   [ARCHITECTURE.md](ARCHITECTURE.md) for the checklist.
2. N3 tier expansion.
3. Grammar points as reviewable cards (same engine, new content type).
4. Listening cards, optional cloud sync.

## Status

Short version: functionally complete end to end for Phase 1, UI is
intentionally bare (default Material 3, minimal theming) and is the
open lane for whoever picks this up next. Full breakdown — directory
map, data flow, dev environment gotchas, detailed checklist — in
[ARCHITECTURE.md](ARCHITECTURE.md).
