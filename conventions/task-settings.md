# Task Settings

`scripts/resolve-settings.sh` is the one reader of a task's settings — the only code that opens
`Task.md` and the project config to decide what a run does. Every other surface takes the
value already resolved: from the Outbound Contract when it is a workflow script or a Method B
skill dispatched by the orchestrator, or from the script's own `json` / `show` / `raw`
subcommands when it is a standalone tool such as `docs-route.sh` or `lint-artifact-readability.sh`. A
consumer that walks `Task.md` or the config itself, instead of reading the value it was handed, is
a second reader — and the orchestrator-contract test suite treats that as a defect, not a style
choice.

## Project config

**project config** — `SPINE.md` in the nearest directory at or above the task that holds either
file, or `CLAUDE-spine-toolkit.md` in that same directory where no `SPINE.md` exists. Never both,
never merged. `CLAUDE-spine-toolkit.md` is the name every project carried before the toolkit ran in
more than one runtime; `setup` renames it on request, and a project that keeps it runs exactly as
before.

The lookup, in `scripts/resolve-settings.sh`:

1. From the task directory upward, the first directory holding `SPINE.md` **or**
   `CLAUDE-spine-toolkit.md` is the configuration boundary. Nothing above it is read.
2. In that directory: `SPINE.md` when present, else `CLAUDE-spine-toolkit.md`.
3. Both present: `SPINE.md`, and one stderr line —
   `project config: <abs>/SPINE.md selected, <abs>/CLAUDE-spine-toolkit.md ignored`. The two files
   are not compared: a project that keeps a stale copy beside the real one is told so, not stopped.
4. Neither, up to the filesystem root: no config. A folder holding `Task.md` is then a stop —
   exit 2 and `resolve-settings.sh: no project config (SPINE.md) at or above <dir>` — because a
   task with no config above it was reached by a path that missed its project. Any other folder
   takes every field's default.

So a legacy file in the task's own directory beats a `SPINE.md` above it: the boundary is the
nearest directory holding either name. The resolver's `json` carries the selected file as
`project_config`, an absolute path or `null` (`null` only for a folder that is not a task); a
consumer that needs the file itself — not a value from it — takes the path from there rather than
looking the name up a second time. `raw` reads the same file `json` selects.

A task reached through a symlink — a link on the way to the task root from a checkout into a shared task repository,
or a chain of them — is looked up along the path as given: the walk upward passes the link, not
its target, and `project_config` names the file under the link. So a shared task repository with
no config of its own takes the config of whichever checkout the task was opened through. Opened
directly, it has no config above it and the resolver stops; the orchestrator never hands it such a
path, because Resolution step 1 spells the task folder through the session's task root
(`scripts/task-dir.sh`). Give the task repository its own `SPINE.md` and the settings stop depending
on the way in. The relative paths of
`## Paths` are another matter. They are resolved from the directory holding the config, the way the
filesystem resolves them: through a link, then `..`. Every folder `roots` names is one that exists,
and the same folder whichever way the task was reached — written without `..` where that names the
same folder, as its physical path where it would not. A `SPINE.md` that is itself a link keeps the
directory it sits in as the base: resolving the file does not move every relative path of the
project to wherever the file is stored.

## Runtime

The runtime is the host the toolkit runs in — Claude Code, or another CLI that loads the same
skills. What differs between runtimes, as far as settings go, is the vocabulary of `models` and
`effort` and the model defaults, and that lives in one small file per runtime,
`runtimes/<id>.json`:

| Field | Meaning |
|---|---|
| `id` | the runtime id, equal to the file's name |
| `models` | the list of values `[MODELS]` may take, or the string `"any"`: any token matching `[A-Za-z0-9][A-Za-z0-9._:/+-]*` passes through as written, for the runtime to check when it spawns |
| `model_defaults` | the keys whose default is not `session`, as a value of `models` or a tier (`fast`); every key absent here defaults to `session` |
| `effort` | the list of values `[EFFORT]` may take; the default is always `session` |
| `as_session` | optional: model names another runtime uses, read here as `session` so one project config serves both — a name ending in `*` covers every value that starts with it (`claude-*`); the resolver says so on stderr, `'<entry>' is not a <id> model, read as session` |

`session` is in every list and means what it always did: pass nothing, run on the session's own
model or effort. `scripts/resolve-settings.sh json|show|open <task-dir> --runtime <id>` selects the
file; without the flag the resolver answers as `claude-code`, so every caller that predates the
flag — the opening-block hook, `docs-route.sh`, the workflow scripts — gets the result it always
got. `raw` and `open --contract` take no flag. An id with no file is a usage error (exit 2) naming
the missing `runtimes/<id>.json`. The id is given by the caller, which knows the host it runs in —
the orchestrator passes `--runtime claude-code` in Claude Code and `--runtime codex-cli` in Codex CLI
(its Runtime paragraph); nothing infers a runtime from the
environment or a process name. A value outside the runtime's list is reported and skipped like any
other unrecognized value, and the chain goes on.

## The chain

```
run  →  Task.md  →  the epic's Task.md for a .step/ folder  →  the project config at or above the task dir  →  the default
```

First hit wins. `run` is what the owner said for this run alone — `--set <field>=<value>`, or
`--set <field>.<key>=<value>` for one key of a map, as many as the run names. A run may set exactly
the fields a task may: every field below with a `Task.md` column. Anything else is named on stderr
as `--set <field>: not a field a run can set, skipped`; a value the field does not take is reported
as a typo in `Task.md` is, and the chain goes on. Nothing here writes the value anywhere: it lives
in the run, and the orchestrator keeps it in `Run.json` through `scripts/run-file.sh` until the range it was said for is done.
One exception: `--set scale=lite` never lowers a `[SCALE] = [full]` the task's or the epic's
`Task.md` carries (`conventions/task-scale.md` → The ratchet). `walkthrough` inserts one step between the task and the config, ahead of it rather
than instead of it:

```
run  →  Task.md [WALKTHROUGH]  →  off when scale resolved to lite  →  the project config [WALKTHROUGH]  →  deep
```

The task's own `[WALKTHROUGH]` is checked before the `lite` gate and wins outright; the project's
config is checked *after* the gate, so it never overrides `lite` the way the task's own line can
(the second decision below).

`resolve-settings.sh write <task-dir> --to project|task [--runtime <id>] --set <field>[.<key>]=<value>` sets one field,
or one key of a map, in the project config (`--to project`) or in the task's `Task.md` (`--to task`;
a step writes its epic's), and prints the path of the file it wrote. It refuses, with exit 2 and no
file changed, a pair `--set` would not apply: an unknown field, a project-only field, a value the
field does not take, a `scale=lite` the ratchet would not honour. The check is the resolver's own
`json --set`, run with the same `--runtime`, so no rule is kept twice; a refusal prints only what
that check said about the field. A field with a fixed list of values is written as the resolver
reads it, lowercased and with an older spelling mapped (`walkthrough=on` → `[deep]`); an open field,
a number and a map value go in as given, a tier such as `fast` too. A line already in the file keeps
its comment and changes only its bracket; a missing one is added after the file's last field line. It is the only way the
orchestrator writes a setting (`skills/orchestrator/SKILL.md` → Resolution step 3.5).

`walkthrough_check` follows the depth it checks. Its chain is the ordinary one and ends at `auto`,
but only `on`, `once`, `gist` or `off` leaves the resolver: `auto` becomes `once` where `walkthrough` resolved
to `deep` and `off` where it resolved to `brief`. `once` is one read and one revision; `on` adds a
second round when the first read named more than three places; `gist` is one read and one revision of the top of the file only,
`## What changed` and `## Summary`, at either depth. Wherever `walkthrough` resolves to `off` — the `lite`
gate included — `walkthrough_check` is `off` as well, there being no file to check. Where that
overrode a chosen `on`, or where the value came from `auto`, the source reads `walkthrough`, and
`show` names the value that was displaced.

`walkthrough_when` says which stage writes `Walkthrough.md`. Its chain is the ordinary one and ends at
`done`: the file is written once, at Done, over the task's whole range. `stage` writes it at the end of
the implementing stage too, so it is readable before Validation and Review, and Done refreshes it. It
has no effect where `walkthrough` is `off`, and none on an epic, whose file Done alone writes.

`plan_check` and `done_check` follow the scale, each on its own. Each chain is the ordinary one and ends at
`auto`, but only `on` or `off` leaves the resolver: `auto` becomes `on` where `scale` resolved to `full` and `off` where it
resolved to `lite`. It reads the scale after the `QUICK` rule and the scale ratchet have been applied,
so a `QUICK` task, always `lite`, checks nothing unless it says `on`. The value is fixed when a run is
dispatched: a task raised to `full` mid-run is checked from the next run on, once `[SCALE] = [full]`
stands in its `Task.md`. An explicit `on` or `off` stands at either scale. Where the value
came from `auto`, the source reads `scale` and `show` names the scale it followed.
`[ARTIFACT_CHECK]` is their pre-split spelling: at each link both chains read the field's own line first
and `[ARTIFACT_CHECK]` after it, so a nearer pre-split line beats a farther split one. A hit on it that
says `on` or `off` is reported once per source (an `auto` is what the two say by default, so it is
read without a word), the source keeps its name, and `show` marks it `artifact_check`.

`estimation` follows the scale the same way: its chain is the ordinary one and ends at `auto`, and only `on` or
`off` leaves the resolver, `on` where `scale` resolved to `full` and `off` where it resolved to `lite`. An explicit
`on` stands at `lite`, so a light task can carry a forecast, and an explicit `off` stands at `full`. Where the value
came from `auto`, the source reads `scale`. `estimation_unit` has no derivation: it is `agent-run` unless a link
says `days` or `both`, and the `## DeliveryMode` section of the config never changes it; that section only refines
the days, and is read when the unit is `days` or `both`.

`report` follows the profile. Its chain is the ordinary one and ends at `auto`. `auto` leaves the resolver
as `auto` for `TEST`, `FEATURE`, `RESEARCH` and `EPIC`, and the Plan stage decides by `task-report` →
`## When`. For `QUICK`, `BUG` and `REFACTOR` an `auto` becomes `off`; an explicit `on` or `off` stands.
`REVIEW` is always `off`: it has no Plan to decide a report, so a chosen `on` is ignored with one stderr
line. Where the profile changed the value, the source reads `type` and `show` names the type.

**A missing field is the default, not an error.** A task file that never names the field, a config
that does not name it either — each is a link that contributes nothing and hands the question to
the next. Nothing stops because a setting was left unwritten, and a project that has never opened
its config runs on the defaults of the release it is on.

**An unrecognized value is reported, and the chain continues past it.** The resolver names the
entry on stderr and moves to the next link, so a typo in a task's `[DRIVE_APP]` lands on the
project's choice rather than on the built-in default. This is what the two map fields always did,
and it is the less surprising of the two outcomes: silently preferring the built-in default to the
value a project wrote down looks, from the project's side, like its config being ignored. The
warning is printed either way. Two entries are not covered by it: `progress`, whose resolved value
the opening block prints anyway, is skipped in silence; and `[WALKTHROUGH] = [on]`, the pre-depth
spelling, is read as `deep` and reported in words of its own, because a migration is not a typo — as is
`[ARTIFACT_CHECK]`, the pre-split spelling of `[PLAN_CHECK]` and `[DONE_CHECK]`.

**A line in another form is reported and sets nothing.** The one form is `[FIELD] = [value]` from the
first column. A line that starts, after any indentation, with a known field and an equals sign but is
not in it — a value without brackets, an indented line — is named on stderr with its file and line
number: `<file>:<line> [FIELD]: '<value>' is not in the form the resolver reads, skipped; write
[FIELD] = [<value>] at the start of the line`. The value is not guessed at, so there is one spelling to
read and to write. The line is said whichever source decides the field, `progress` included. In a
`Task.md` only the fields a task can set are looked at. An unknown field, a commented-out line
(`#`, `<!-- -->`) and a line in a fenced code block are not reported.

## Fields

Both files spell a field the same way; a `—` in the `Task.md` column is a field the config alone
answers.

| Field | `Task.md` | Config | Values | Default |
|---|---|---|---|---|
| `lang` | — | `[LANG]` | `en` `ru` | `en` |
| `mode` | `[WORKFLOW_MODE]` | `[WORKFLOW_MODE]` | `manual` `auto` | `manual` |
| `progress` | — | `[PROGRESS]` | `quiet` `normal` `live` | `normal` |
| `settings_report` | — | `[SETTINGS_REPORT]` | `diff` `full` `off` | `diff` |
| `scale` | `[SCALE]` | `[SCALE]` | `lite` `full` | `full`; always `lite` for a `QUICK` task |
| `walkthrough` | `[WALKTHROUGH]` | `[WALKTHROUGH]` | `brief` `deep` `off` | `off` when `scale` is `lite`, else `deep` |
| `walkthrough_when` | `[WALKTHROUGH_WHEN]` | `[WALKTHROUGH_WHEN]` | `stage` `done` | `done` |
| `walkthrough_check` | `[WALKTHROUGH_CHECK]` | `[WALKTHROUGH_CHECK]` | `auto` `on` `once` `gist` `off` | `auto`: `once` at `deep`, `off` at `brief`; `gist` reads and revises only the top of the file; `off` wherever `walkthrough` is `off` |
| `plan_check` | `[PLAN_CHECK]` | `[PLAN_CHECK]` | `auto` `on` `off` | `auto`: `on` at `full`, `off` at `lite` |
| `done_check` | `[DONE_CHECK]` | `[DONE_CHECK]` | `auto` `on` `off` | `auto`: `on` at `full`, `off` at `lite` |
| `estimation` | `[ESTIMATION]` | `[ESTIMATION]` | `auto` `on` `off` | `auto`: `on` at `full`, `off` at `lite` |
| `estimation_unit` | `[ESTIMATION_UNIT]` | `[ESTIMATION_UNIT]` | `agent-run` `days` `both` | `agent-run` |
| `report` | `[REPORT]` | `[REPORT]` | `auto` `on` `off` | `auto`: stays `auto` for `TEST`, `FEATURE`, `RESEARCH`, `EPIC`; `off` for `QUICK`, `BUG`, `REFACTOR`; always `off` for `REVIEW` |
| `drive_app` | `[DRIVE_APP]` | `[DRIVE_APP]` | `auto` `off` | `auto` |
| `questions_dialog` | `[QUESTIONS_DIALOG]` | `[QUESTIONS_DIALOG]` | `buttons` `discuss` `explain` | `buttons` |
| `manual_checks` | `[MANUAL_CHECKS]` | `[MANUAL_CHECKS]` | `auto` `always` | `auto` |
| `manual_checks_check` | `[MANUAL_CHECKS_CHECK]` | `[MANUAL_CHECKS_CHECK]` | `on` `off` | `on` |
| `manual_checks_style` | `[MANUAL_CHECKS_STYLE]` | `[MANUAL_CHECKS_STYLE]` | `brief` `full` | `brief` |
| `manual_checks_pass` | `[MANUAL_CHECKS_PASS]` | `[MANUAL_CHECKS_PASS]` | `per-step` `end` | `per-step` |
| `evidence_cleanup` | `[EVIDENCE_CLEANUP]` | `[EVIDENCE_CLEANUP]` | `done` `keep` | `done` |
| `evidence_commit` | `[EVIDENCE_COMMIT]` | `[EVIDENCE_COMMIT]` | `all` `text` `none` | `all` |
| `task_size` | `[TASK_SIZE]` | `[TASK_SIZE]`, entries `<key>: <MB>` | keys `git` `disk`, a whole number of MB ≥ 0 (1 MB = 1 000 000 bytes); `0` turns a key off | `git: 10, disk: 200` |
| `driver` | `[DRIVER]` | `[DRIVER]` | a plugin name, `auto`, `—` | `auto` |
| `device` | `[DEVICE]` | `[DEVICE]` | `auto`, or a device in the platform's own terms | `auto` |
| `phase_verification` | `[PHASE_VERIFICATION]` | `[PHASE_VERIFICATION]` | `proportional` `full` | `proportional` |
| `fix_rounds` | `[FIX_ROUNDS]` | `[FIX_ROUNDS]` | a whole number ≥ 0 | `2` |
| `security` | `[SECURITY]` | `[SECURITY]` | `auto` `on` `off` | `auto` |
| `docs_lever` | `[DOCS]` | `[DOCS]` | `on` `off` | `on` |
| `docs_map` | — | `[DOCS_MAP]` | a path | `DocsMap.md` |
| `docs_strictness` | — | `[DOCS_STRICTNESS]` | `blocking` `advisory` `off` | `advisory` |
| `docs_freshness` | — | `[DOCS_FRESHNESS]` | `on` `off` | `on` |
| `device_source` | — | `[DEVICE_SOURCE]` | a command run from the project root, `—` | `—` |
| `budgets` | `[BUDGETS]`, entry `words-per-sentence: <n>` | `[BUDGETS]`, entry `words-per-sentence: <n>` | key `words-per-sentence` (words), a positive integer; a run sets it as `--set budgets.words-per-sentence=<n>`, and the contract and the resolver's `json` carry it as `words_per_sentence`; an old line-ceiling key is reported as no longer read | `30` |
| `models` | `[MODELS]` | `[MODELS]`, entries `<key>: <value>` | the runtime's `models` list (`runtimes/<id>.json`); `session` always | the runtime's `model_defaults`, `session` elsewhere: in Claude Code `fast` for `light` and `validator`, which `[MODEL_TIERS]` turns into a model |
| `model_tiers` | — | `[MODEL_TIERS]`, entries `fast@<runtime>: <model>`; the project config only | tier `fast`; a runtime with a `runtimes/<id>.json`; a model of that runtime's `models`, not one it reads as `session`, or `session` itself | none: a `fast` with no line for the runtime reads as `session` |
| `effort` | `[EFFORT]` | `[EFFORT]`, entries `<key>: <value>` | the runtime's `effort` list (`runtimes/<id>.json`); `session` always | `session` |
| `long_run` | `[LONG_RUN]` | `[LONG_RUN]`, entries `<key>: <minutes>` | keys `stall` `max`, a whole number of minutes > 0 | `stall: 5, max: 30` |
| `tasks_root` | — | `## Paths`, line `- Tasks: <path>`, else `<Work>/tasks` from the line `- Work: <path>` or `- Work: <path> -> <target>` | a path from the project root, a leading `/` included, inside the project, not the project root, not the `Directions` folder or inside it; never `~`; a `Work` declared as a link is checked when the root lies under it | `<project root>/Tasks` where that exists and neither line is there (the old layout), else `<project root>/Work/tasks`; `""` with no config |
| `known_failures` | — | `## Paths`, line `- Known failures: <path>` | a path from the project root, a leading `/` included, or from `~`; the file need not exist | `KnownFailures.md` in the task root; `""` with no config |
| `scene_data` | — | `## Paths`, line `- Scene data: <path>` | a path from the project root, a leading `/` included, or from `~`; the file need not exist | `""`: no line, an empty one, or no config |
| `test_scopes` | — | `## TestScopes`, a table of `Module`, `Parts below`, `Always` | one row per module; `Parts below` a path from the module's source root, no leading, trailing or doubled `/`, no `.` or `..` segment, no `~`; a line that does not parse stops the run | `[]`: no block, an empty one, or no config |

`<tasks_root>` is the task root: the absolute path in the `tasks_root` field (`resolve-settings.sh json`) or
printed by `resolve-settings.sh tasks-root`. It is found in this order: the `- Tasks:` line of `## Paths`;
else `<Work>/tasks`, from the `- Work:` line; else `<project root>/Tasks` when that folder or link exists and
neither line is there, the old layout; else `<project root>/Work/tasks`. `resolve-settings.sh tasks-layout`
says which of the four chose it (`tasks-line`, `work`, `legacy`, `default`), and a `Work` declared as a link
that is not in place stops the resolver with exit 2 (`docs/configuration.md`). The status folders lie directly in it. Every skill, convention, command and doc
writes the task root as `<tasks_root>`, and a lint (`tests/foundation/lib/tasks-root-text.test.bats`) keeps
the default root spelled as a path out of them.

`driver` walks this same chain but never rides the Outbound Contract: a workflow script must not
gate on it, so it stays a pre-flight concern of the orchestrator alone
(`conventions/driver-contract.md`; `tests/foundation/lib/orchestrator-contract.test.bats` — "the
driver does not travel").

`fix_rounds` is the orchestrator's alone too: how many `fix-review` rounds `auto` runs by itself
after Review returns `CHANGES_REQUESTED`, `0` for none. It never rides the Outbound Contract; the
loop is in the orchestrator's Gating.

`task_size` is the orchestrator's alone as well: how many MB a task folder may take in git (`git`) and
on disk (`disk`). It never rides the Outbound Contract.

`model_tiers` is not a chain of its own. The project config alone writes it, so no `Task.md`, epic or
`--set` reaches it. A `models` value of `fast` is looked up in it for the runtime the call is for:
`models` holds the model that came out, `session` when the project has no `fast@<runtime>` line, and
`model_tiers` in the JSON records, per key that resolved through a tier, the tier, the model and
whether a project line gave it (`project`) or none did (`unset`). `show` names such a key as
`<key>: fast → <model>`, or `<key>: fast → session, no fast@<runtime>`. A key decided by a name the
runtime reads as `session` (its `as_session`) is named as `<key>: <value as written> → session`, as
`light: sonnet → session` in Codex CLI. A key is named when the run set it or it differs from its
default, and always when its tier has no line or its value was read as `session`; a key at its
default `fast` with a project line is left out, and `--all` names every key.

## Two decisions

**A step inherits the epic, key by key.** A `.step/` folder's own `Task.md` overrides any field it
names; a field it does not name reaches it from the epic's own resolved value, not from the
project default directly — the epic is the step's config, one layer closer than
the project config. `profile-epic.js`'s `stepArgs()` is this rule for the fields a script
forwards; a step's own `resolve-settings.sh` run is the same rule for the fields it reads for
itself.

**`walkthrough`'s task override beats `lite`; the project's config does not.** The chain above
checks the task's own `[WALKTHROUGH]` before it checks whether `scale` resolved to `lite` — an
explicit `[WALKTHROUGH] = [deep]` writes the file on a `lite` run. The project's own
`[WALKTHROUGH]` sits *after* the `lite` step, not before it: a config that turns the file on cannot
out-rank the `lite` floor the way the task's own line can. Only the task's own word on its own file
beats the axis (`conventions/task-scale.md` → Explicit beats the axis).

An epic's `[WALKTHROUGH]` beats the gate at the same rank, for a step that names none of its own:
it is a task file, read before the gate, and the first decision above is what makes the epic the
step's own word rather than its config.
