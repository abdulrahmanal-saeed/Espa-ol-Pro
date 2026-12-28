# AI tutor

Optional. Off by default. Everything else in the app works without it and
without a network.

## How it works

The learner picks a service, pastes **their own** API key, accepts a notice
about what is sent, and turns the tutor on. The app then calls the service
directly from the phone.

| Service | Endpoint | Default model |
|---|---|---|
| ChatGPT (OpenAI) | Responses API, `store: false` | `gpt-6.2-sol` |
| Claude (Anthropic) | Messages API | `claude-opus-5-6` |
| Gemini (Google) | `generateContent` | `gemini-3.8-flash` |
| OpenCode | chat completions | `glm-5.3-flash` |

Model names change often, so the name is editable and «اجلب النماذج المتاحة»
reads the list the key can use (free, generates nothing).

Modes: chat, client, purchasing manager, recruiter, writing correction.

## Why there is no backend proxy

The earlier plan put the key on a proxy, which protects a key **shared by many
users of one app**. This app has one user, who owns both the phone and the key.
A proxy would add a server to run, pay for and secure without removing any
exposure the owner cares about. If the app is ever given to other people, each
person needs their own key, or the proxy becomes necessary.

## Keys

- Stored only by `flutter_secure_storage` (Android Keystore). Never in SQLite,
  settings, JSON backups, logs, error messages, the APK or this repository.
- Android cloud backup and device transfer exclude shared preferences
  (`res/xml/backup_rules.xml`, `data_extraction_rules.xml`).
- Sent in a header, only to the constant host of the chosen service, with
  redirects refused.
- Errors shown to the learner are the app's own words; the service's text is
  never shown because it can echo part of a key.

## Cost controls

- Main switch: off stops every request.
- Daily messages (default 40) and monthly tokens (default 500,000), both set by
  the learner. A request is counted **before** it is sent, so failures and
  crashes count too. The last answer can pass the monthly token limit slightly.
- No automatic retry: a retry costs money, so it is a button.
- At most 12 recent messages are sent, so a long chat does not get more
  expensive with every turn.
- The counter (`ai_usage`, schema v6) is not in backups and is not cleared by
  "reset progress" or restore.
- The app does not show prices: it cannot know them. The settings tell the
  learner to set a hard spending cap in the service's own account.

## What the model may and may not do

- It returns JSON (`reply_es`, `reply_ar`, `corrections[]`). The app checks
  the shape and drops anything unusable.
- It never writes learner data. A correction reaches the error notebook only
  when the learner taps «أضف إلى دفتر أخطائي». Practising it later updates the
  notebook but is stored as unmeasured, so it is not evidence of ability.
- It is told not to judge pronunciation: it never receives audio.
- Conversations are kept in memory and disappear when the screen closes.

## Claude specifics

- `claude-opus-5-6` requires 30-day data retention on the Anthropic side.
- Server-side fallback (`fallbacks: "default"`) is on for models that support
  it: if a safety check declines a message, another Claude model may answer.

## Not verified

No live call was made: that needs the owner's keys. Requests, replies, limits
and failures are tested against fake HTTP responses written from the
services' documentation (`test/ai_provider_test.dart`,
`test/tutor_screen_test.dart`).
