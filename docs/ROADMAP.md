# Roadmap

> Short overview. The authoritative, per-requirement plan with status is
> [`AI_BRIDGE/PROJECT_PLAN.md`](../AI_BRIDGE/PROJECT_PLAN.md).

A phase is done only when its acceptance criteria are verified by tests or a
documented manual check — never because screens exist.

| Phase | Scope | State |
|---|---|---|
| 1 | Lesson engine, FSRS, progress, library, backup | built |
| 1.x | Reminders, listening library, checkpoints, saved phrases, verbs, A1 | built |
| 2 | AI tutor with limits and kill switch, recording and comparison | built; live services not tested (needs keys) |
| 3 | Curriculum to B2, readings, level tests | built; native review pending |
| 4 | Work missions, interview coach | built |
| 5 | C1, C2, accents | built; DELE-style practice not started |

## Before a release

1. Device checks ([`RELEASE.md`](RELEASE.md)).
2. Native Spanish review: the owner has a teacher who will do it at the end.
3. Owner's approval to merge, and a signing key.

## Later, if wanted

- DELE-style original practice.
- Interview practice from a pasted job description (the tutor's recruiter mode
  covers part of this).
- Real pronunciation assessment: needs a paid phoneme-level service. The app
  shows no pronunciation score until then.
- Recorded human voices for regional accents.
- FSRS parameters tuned from the learner's own history.

## Owner decisions

| Decision | Answer |
|---|---|
| AI services | ChatGPT, Claude, Google API and OpenCode, all four |
| Budget | No amount given; daily and monthly limits are set in the app |
| Spanish review | A teacher the owner knows, at the very end |
| Repository visibility | Stays public |
| Default voice | es-MX, changeable in Settings |
