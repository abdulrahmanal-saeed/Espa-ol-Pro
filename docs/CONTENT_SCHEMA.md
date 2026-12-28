# Content package schema

Location: `assets/content/v1/`. The JSON files are the source of truth.

```
curriculum.json          version, sources, levels → units (map of the whole course)
units/<unit_id>.json     grammar notes + lessons of one *available* unit
```

## curriculum.json

```jsonc
{
  "version": "1.0.0",                       // semantic; stored with each completion
  "sources": [{ "id", "title", "license", "attribution",
                "review_status": "author_reviewed|native_reviewed|unreviewed" }],
  "levels": [{
    "id": "pre_a1|a1|a2|b1|b2|c1|c2",       // exactly these, in this order
    "code": "A1", "title_ar", "description_ar", "can_do_ar": ["…"],
    "preparatory": false,                   // true only for pre_a1
    "requires_pass": "lvl_a2",              // optional (content ≥ 1.11.0)
    "strict_accents": true,                 // optional (content ≥ 1.12.0)
    "spanish_prompts": true,                // optional (content ≥ 1.12.0)
    "units": [{ "id", "title_ar", "description_ar", "objectives_ar": ["…"],
                "status": "available|planned" }]
  }]
}
```

`requires_pass` names the level assessment of an EARLIER level that must be
passed once before any lesson of this level opens (B1 → `lvl_a2`). An
attempt opens the level only when it is **complete** and passes:

- complete: it answers exactly the questions of the assessment at the
  attempt's version (the current one, or one listed in `retired_versions`),
  once each, with the defined can-do on every answer;
- passes: every can-do is met (`CanDoEvidence`, threshold 0.75).

The gate is derived from stored attempts: no extra learner state. Restore
rejects a backup whose attempt at a gating assessment (known version) is
partial, before anything is deleted (REVIEW-017 P2). Validation: the id is
an assessment, of kind `level`, of an earlier level.

`strict_accents` (B1–C2): a typed answer whose only difference is written
accents (á é í ó ú ü) is **wrong**, with the correct form and an Arabic
explanation. This covers lesson typing, dictation and replies, practice,
dialogue dictation, checkpoints and level tests (outcome still stored as
`missing_accents`), and production review cards. Without the flag (Pre-A1
to A2) the answer is accepted with a reminder. ñ and meaning-bearing accents
(sí/si, está/esta…) are wrong at every level. Stored attempts are never
regraded.

`spanish_prompts` (B1–C2): `choice` and `respond` activities, checkpoint
questions and dialogue `choice` questions may add `prompt_es`. It is shown
first, with «عرض بالعربية» revealing `prompt_ar`, which stays required.
Validation: `prompt_es` only where the level has the flag, only on those
types, no Arabic script, balanced ¿ ? / ¡ !. Both flags, once on, must stay
on for every later level.

## units/<unit_id>.json

```jsonc
{
  "grammar": [{ "id", "title_ar", "body_ar", "examples": [{ "es", "ar" }] }],
  "lessons": [{
    "id", "title_ar", "title_es", "objectives_ar": ["…"],
    "prerequisites": ["earlier_lesson_id"], "minutes": 12,
    "work_relevance_ar": "…", "source": "source_id", "grammar": ["grammar_id"],
    "items": [{
      "id", "es", "ar", "en", "pos",
      "examples": [{ "es", "ar" }],          // ≥ 1
      "note_ar", "tags": [], "work": true,
      "alt": ["other accepted written forms"],
      "syn": "group",                        // near-synonyms: never mutual distractors
      "connections": [{ "type": "arabic_origin|cognate|false_friend|pronunciation|grammar|usage", "ar" }]
    }],
    "activities": [ /* in teaching order */ ]
  }]
}
```

## Activity types

| type | fields | graded | skill |
|---|---|---|---|
| `teach` | `item` | – | – |
| `note` | `title_ar`, `body_ar`, `examples` | – | – |
| `mcq_meaning` | `item` (ES → choose AR) | ✓ | vocabulary |
| `mcq_reverse` | `item` (AR → choose ES) | ✓ | vocabulary |
| `listen_choose` | `item` (audio → choose AR) | ✓ | listening |
| `listen_pick_es` | `item` (audio → choose ES) | ✓ | listening |
| `type_es` | `item` (AR → type ES) | ✓ production | writing |
| `dictation` | `item` or `es`+`ar` | ✓ production | listening |
| `fill` | `es` with one `___`, `answer`, `ar`, optional `options`, `alt`, `explain_ar` | ✓ production | grammar / writing |
| `order` | `es`, `ar`, optional `distractors` | ✓ production | writing |
| `match` | `items` (≥ 3) | ✓ | vocabulary |
| `choice` | `prompt_ar`, `choices`, `answer` (index), optional `stimulus_es`, `audio_es`, `skill`, `choices_es`, `explain_ar` | ✓ | as given |
| `respond` | `prompt_ar`, `accepted` (≥ 1), optional `audio_es` | ✓ production | writing |
| `speak` | `item` or `es`+`ar` | self-assessed, never scored | speaking |

Activity IDs default to `<lesson_id>#<n>`; give an explicit `id` to keep
history stable when reordering.

## Validation (`dart run tool/validate_content.dart`)

Fails CI on: non-semantic version · missing licence / attribution / review
status · wrong CEFR ladder · duplicate unit / lesson / item / grammar /
activity IDs · duplicate Spanish text · missing translation, part of speech or
example · Arabic script in a Spanish field (or none in an Arabic field) ·
unbalanced `¿ ?` / `¡ !` · unknown source or grammar reference · prerequisite
that is not an earlier lesson · reference to an unknown or later item ·
practice before teach · item never taught or never practised · malformed
activity fields · fewer than 6 graded activities or 4 graded types · no
production or no listening activity.

Content ≥ 1.7.0 adds one more rule. Any answer word of 5+ letters that ends
in a stressed é/ó must be one of two things:

- a verb form from the verb reference, or from an item whose part of speech
  is a verb;
- a word on the evaluator's non-verb list (`finalStressNonVerbs`).

Answers are item forms, fill answers, respond answers and checkpoint
answers. The evaluator treats such a missing accent as a different word and
explains it as a change of tense. The rule keeps that explanation true
(REVIEW-015 P3).

What validation cannot prove: that the Spanish is natural and the Arabic
accurate. That is tracked by `review_status` (see `CURRICULUM.md`).

## Adding content

1. Add or edit a `units/<id>.json`; set the unit `status` to `available`.
2. Bump `version` (patch for fixes, minor for new lessons).
3. Run the validator and `flutter test`.
4. Never reuse or repurpose an existing item ID: review cards point at it.

## Dialogues (listening library, content ≥ 1.1.0)

`curriculum.json` lists dialogue files in `dialogue_files`
(`dialogues/<level>.json`). Each file holds `{ "dialogues": [ … ] }`:

```jsonc
{
  "id": "dlg_pa1_saludo",            // stable; attempts reference question ids
  "level": "pre_a1", "unit": "pa1_u2",
  "lessons": ["pa1_u2_l1", "pa1_u2_l2"], // unlocks when ALL are completed
  "title_es": "…", "title_ar": "…", "scenario_ar": "…",
  "objectives_ar": ["…"],
  "speakers": [{ "id": "laura", "name": "Laura", "role_ar": "…" }],
  "turns": [{ "id": "dlg_pa1_saludo.t1", "speaker": "laura",
              "es": "…", "ar": "…", "en": "…" }],   // only `es` is ever spoken
  "items": ["buenas_tardes"],        // vocabulary the dialogue practises
  "grammar": ["g_greetings_time"],
  "questions": [ /* see below */ ],
  "source": "original-v1"
}
```

| question `type` | fields | what the learner sees |
|---|---|---|
| `choice` | `prompt_ar`, `choices`, `answer` (index), optional `turn`, `choices_es`, `skill`, `explain_ar` | the turn's Spanish is **played, not shown**; choose |
| `speaker` | `turn` | "who said this?"; choices are the dialogue's speakers |
| `dictation` | `turn` | type what was heard |

Validation adds: unique dialogue / turn / question ids; level, unit and
lessons exist and agree; every vocabulary item exists **and is taught by the
linked lessons or earlier**; grammar references exist; known speakers, at
least two of whom speak; Spanish has no Arabic script and balanced `¿ ?` /
`¡ !`; Arabic fields contain Arabic; at least 3 questions; valid answer
indices, distinct choices, and existing turn references.

Learner state is not stored separately. A dialogue's progress is derived
from `activity_attempts` rows with `context = 'listening'` whose
`activity_id` is a question id (first attempts only, most recent run).

## Assessments (checkpoints, content ≥ 1.1.0)

`curriculum.json` lists assessment files in `assessment_files`
(`assessments/<level>.json`), each `{ "assessments": [ … ] }`:

```jsonc
{
  "id": "chk_pa1_u1", "version": 1,      // bump version when questions change
  "kind": "unit",                        // unit | level
  "level": "pre_a1", "unit": "pa1_u1",   // a level assessment has no unit
  "title_ar": "…", "intro_ar": "…",
  "can_do": [{ "id": "cd_pa1_u1_hear", "ar": "أميّز …",
               "lessons": ["pa1_u1_l1"] }],   // lessons to revisit when weak
  "questions": [{
    "id": "chk_pa1_u1.q1", "type": "choice", // choice | type | dictation
    "skill": "listening",                     // vocabulary | reading | listening | writing | grammar
    "can_do": "cd_pa1_u1_hear",
    "prompt_ar": "…", "audio_es": "perro",    // or stimulus_es / stimulus_ar
    "choices": ["perro", "pero"], "answer": 0, "choices_es": true
  }],
  "source": "original-v1"
}
```

| `type` | required | graded by |
|---|---|---|
| `choice` | `prompt_ar`, ≥ 2 distinct `choices`, valid `answer` | exact option text; options are shown in a per-attempt shuffled order, so authored order never reveals the answer |
| `type` | `prompt_ar`, `accepted` | the answer evaluator; missing accents = meaning right, spelling recorded apart |
| `dictation` | `audio_es` | as `type`, against `audio_es` |

Optional on any question:

- `dialogue_turn`: the id of a dialogue turn (content ≥ 1.1.1). The question
  plays exactly that sentence (it becomes `audio_es`). The dialogue must
  belong to the checkpoint's unit (or level for a level assessment), and the
  question must measure listening.
- `explain_ar`: shown on the result screen after a wrong answer, never
  during the checkpoint. Every grammar question has one.

Changing a checkpoint's questions requires bumping its `version`; results
taken against an earlier version are shown as recorded, with a note.

A level assessment named by `requires_pass` must also keep its old question
sets, so a complete pass at an older version keeps the level open:

```jsonc
"version": 2,
"retired_versions": [
  { "version": 1, "questions": { "lvl_a2.q1": "cd_lvl_a2_services", … } }
]
```

Validation: each retired version is ≥ 1 and below `version`, with at least
one question, and question and can-do ids are not empty.

Validation: unique ids; `version ≥ 1`; title and intro present; known source;
a `unit` checkpoint names an available unit of its level, one per unit; a
`level` assessment names no unit; each can-do has Arabic text, lessons inside
its unit/level, and **at least 2 questions** as evidence; at least 8 questions
covering at least 3 skills; speaking is rejected (not objectively measurable);
Spanish fields have no Arabic script and balanced `¿ ?` / `¡ !`. Every rule is
proven on a broken copy in `test/assessment_content_test.dart`.

## Verb reference (content ≥ 1.4.0)

`curriculum.json` names one file in `verb_file` (`verbs.json`):

```jsonc
{ "verbs": [{
  "id": "hablar", "infinitive": "hablar", "ar": "يتكلم",
  "regular": true,                      // regular verbs are machine-checked
  "present": { "yo": "hablo", "tu": "hablas", "el": "habla",
               "nosotros": "hablamos", "vosotros": "habláis", "ellos": "hablan" },
  "note_ar": "…", "examples": [{ "es": "…", "ar": "…" }],
  "lessons": ["a1_u1_l1"]               // where it is taught
}] }
```

Content ≥ 1.6.0 may add the pretérito indefinido:

```jsonc
  "preterite": { "yo": "volví", "tu": "volviste", "el": "volvió",
                 "nosotros": "volvimos", "vosotros": "volvisteis", "ellos": "volvieron" },
  "preterite_regular": true   // optional; defaults to "regular"
```

Both keys are optional, so older files keep loading. When `preterite` is
given, all six persons are required. A regular past must equal the rules,
including the yo spelling changes (-car → qué, -gar → gué, -zar → cé).

Content ≥ 1.11.0 may add the B1 tenses, each optional and complete when
given, each with a `<tense>_regular` override that defaults to `regular`:

```jsonc
  "imperfect":   { "yo": "hablaba", … },   // -aba… / -ía…
  "conditional": { "yo": "hablaría", … },  // infinitive + -ía…
  "subjunctive": { "yo": "hable", … },     // swapped vowel; -car → que,
                                           // -gar → gue, -zar → ce, -ger → ja
  "conditional_regular": true              // e.g. ser: irregular present,
                                           // regular conditional (sería)
```

A regular form must equal its rule exactly (`Verb.regularImperfect`,
`regularConditional`, `regularSubjunctive`). The library shows each tense a
verb has after the present and the past (`verb-imperfect-…`,
`verb-conditional-…`, `verb-subjunctive-…`; `verb-form-…` and
`verb-past-…` are unchanged). A tense is added to the file only with the
unit that teaches it.

Validation: unique ids; Arabic gloss; all six persons present, no Arabic
script, no unknown person keys; **a regular verb's six forms must equal the
-ar / -er / -ir rules exactly** (so a typo such as *hablámos* is rejected);
at least one existing lesson and one example. Irregular verbs are entered by
hand and marked `"regular": false`.

## Level assessments

`"kind": "level"` with no `unit`. Its can-dos may point at lessons anywhere in
the level. It opens only when every available lesson of the level is
completed, and appears at the end of the level on the learning path.

## Skills content (content ≥ 1.26.0)

`curriculum.json` → `skill_files` names three optional files. A reading or a
mission opens when every lesson in `lessons` is completed; interview questions
are always open. Validated by `lib/core/content/skills_validator.dart`.

```jsonc
// skills/readings.json
{ "readings": [{
  "id": "read_dia_normal", "level": "a1", "unit": "a1_u3",
  "lessons": ["a1_u3_l4"], "title_es", "title_ar", "intro_ar",
  "paragraphs": [{ "es", "ar" }],
  "glossary": [{ "es", "ar" }],        // words the lessons have not taught
  "steps": [ … ]                        // `choice` only, at least 3
}]}
// skills/missions.json: same header with "scenario_ar", "goals_ar", "steps"
// skills/interview.json
{ "questions": [{ "id", "level", "es", "ar", "tips_ar": [], "frames": [{ "es", "ar" }],
                  "model_es", "model_ar" }]}
```

| Step type | Fields | Becomes |
|---|---|---|
| `choice` | `prompt_ar`, `text_es?`, `choices` (≥ 3), `answer`, `choices_es`, `explain_ar` | choice; options are shuffled per step |
| `write` | `prompt_ar`, `accepted` (model first), `template_es?` with one `___` | typed answer, strict accents from B1 |
| `order` | `prompt_ar` (the Arabic sentence), `words`, `extra?` | sentence ordering |
| `speak` | `es`, `ar` | listen, record, compare; never measured |

Step ids start with their parent's id. A mission needs at least one `write` or
`order` step. Answers are stored as attempts with context `reading` or
`mission`; completion is derived from them, not stored.

Readings and model answers are `author_reviewed`, like all other content.
