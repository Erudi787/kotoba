# kotoba

Personal JP language app, ADHD-friendly. Not a general-market product —
built for one user's daily use.

## Design principles

- Zero friction start: app open → review card, <2 taps.
- Sessions capped at 15 cards or 5 min, hard stop.
- One card, one action per screen. No forms mid-review.
- Immediate feedback (color + audio), no delay.
- Soft streaks — missed day dims, doesn't reset.

## Core loop (v1)

SRS review engine (FSRS), vocab + kanji combined in one deck, JLPT
N5/N4 tier. No grammar, listening, or speaking output in v1 — see
non-goals below.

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
   persistence. Ship when usable daily. — **next**.
2. Example sentences (Tatoeba), N3 tier expansion.
3. Grammar points as reviewable cards (same engine, new content type).
4. Listening cards, optional cloud sync.

## Status

- Flutter project scaffolded, `drift` schemas for both DBs defined and
  code-generated.
- FSRS scheduler (`lib/core/fsrs.dart`) implements FSRS-4.5's Review-state
  formulas (no separate Learning/Relearning sub-day scheduling — doesn't
  fit the 15-card/5-min session cap). Verified against py-fsrs 3.1.0
  reference values in `test/fsrs_test.dart`; an earlier port had a wrong
  forgetting-curve exponent and a non-standard difficulty formula, both
  fixed.
- `content.sqlite` built (`tool/seed_db/build_content_db.py`) from
  JMdict + KANJIDIC2, ~7.6k vocab / 284 kanji rows across N5/N4 —
  see `tool/seed_db/README.md` for the leveling heuristic (JMdict has
  no native JLPT field, so this is an approximation, not authoritative).
