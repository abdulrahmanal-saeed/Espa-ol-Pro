# Español Pro

A private, single-user, offline-first Android app that takes an Arabic-speaking
professional from zero Spanish toward working proficiency (Pre-A1 → C2 roadmap,
B2 as the first professional milestone). Arabic RTL interface, Spanish LTR
content, FSRS spaced repetition, no accounts, no ads, no tracking.

> **Status: feature-complete release candidate.** All seven levels, the
> skills library and the optional AI tutor are built and tested automatically.
> Still open: checks on a real phone, a native Spanish review of the content,
> live tests of the AI services with the owner's keys, and release signing.
> Details: [`docs/IMPLEMENTATION_STATUS.md`](docs/IMPLEMENTATION_STATUS.md).

| Home | Learning path | Lesson | Feedback |
|---|---|---|---|
| ![](docs/screenshots/02_home_in_progress.png) | ![](docs/screenshots/03_learning_path.png) | ![](docs/screenshots/09_lesson_teach_card.png) | ![](docs/screenshots/11_feedback_incorrect.png) |

## What works today

- 140 original lessons from Pre-A1 to C2 in 28 units: 1138 vocabulary items,
  2671 graded exercises, 148 grammar notes, 86 dialogues, 34 checkpoints and
  level tests, and a 182-verb conjugation reference.
- From B1, missing written accents count as mistakes, and selected
  instructions are in Spanish first (Arabic one tap away). Each level from B1
  opens only after passing the previous level's test.
- Lesson engine with 11 exercise types. Wrong answers are explained, retried
  and logged.
- 17 graded readings, 8 work missions (reception, complaint, delay,
  negotiation…) and an interview coach with 12 questions and model answers.
- Record yourself and compare with the model by ear. The recording stays on
  the phone, is deleted when you leave, and is never scored.
- Optional AI tutor with your own key (ChatGPT, Claude, Gemini or OpenCode):
  chat, role-play, writing correction. Off by default, with daily and monthly
  limits. See [`docs/AI_TUTOR.md`](docs/AI_TUTOR.md).
- FSRS-6 spaced repetition (recognition + active-production cards).
- Deterministic, explainable daily plan for 20 / 45 / 60-minute sessions.
- Personal dictionary, grammar reference, error notebook, progress analytics.
- Spanish audio through the device text-to-speech engine (offline).
- JSON backup export / restore; SQLite with tested migrations.

## Build and run

Requirements: Flutter **3.50.0** (stable), Android SDK, JDK 17.

```bash
flutter pub get
flutter run                 # on a connected Android device / emulator
flutter build apk --debug   # build/app/outputs/flutter-apk/app-debug.apk
```

For Spanish audio the device needs a Spanish text-to-speech voice
(Android: Settings → System → Languages → Text-to-speech output → install
Spanish voice data). Without it the app still works and says so.

## Verify

```bash
dart format --output=none --set-exit-if-changed lib test tool test_screenshots
flutter analyze --fatal-infos
dart run tool/validate_content.dart   # content package validation
flutter test                          # unit + widget tests
flutter test test_screenshots --update-goldens   # regenerate docs/screenshots
```

After changing `lib/core/db/database.dart`: `dart run build_runner build`.

CI (`.github/workflows/ci.yml`) runs all of the above and builds the debug APK.

## Documentation

| Document | Contents |
|---|---|
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | Requirements, structure, dependency decisions, security, testing |
| [`docs/CURRICULUM.md`](docs/CURRICULUM.md) | Curriculum map, lesson model, pedagogy |
| [`docs/CONTENT_SCHEMA.md`](docs/CONTENT_SCHEMA.md) | Content package format and validation rules |
| [`docs/DATABASE.md`](docs/DATABASE.md) | Schema diagram, migrations, backup format |
| [`docs/AI_TUTOR.md`](docs/AI_TUTOR.md) | AI tutor: services, keys, limits, privacy |
| [`docs/RELEASE.md`](docs/RELEASE.md) | Signing, updating, release checklist |
| [`docs/ROADMAP.md`](docs/ROADMAP.md) | Phases 1–5 with acceptance criteria |
| [`docs/IMPLEMENTATION_STATUS.md`](docs/IMPLEMENTATION_STATUS.md) | Implemented / tested / incomplete / blocked |
| [`docs/REVIEW_HANDOFF.md`](docs/REVIEW_HANDOFF.md) | How to inspect, build, test and evaluate |
| [`AI_BRIDGE/PROJECT_PLAN.md`](AI_BRIDGE/PROJECT_PLAN.md) | Full project plan: every requirement with done / partial / not started / blocked |
| [`AI_BRIDGE/`](AI_BRIDGE/) | Implementer ↔ reviewer handoff protocol |

## Privacy

Learning data stays on the device: no account, no analytics, no ads. The only
network use is the AI tutor, which is off until you turn it on. It sends what
you write to it, recent messages of that chat and your level to the service
you chose. The repository needs no secrets.
