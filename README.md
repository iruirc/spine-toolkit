# spine-toolkit

[![release](https://img.shields.io/github/v/tag/iruirc/spine-toolkit?sort=semver&label=release&color=0969da)](https://github.com/iruirc/spine-toolkit)
[![license](https://img.shields.io/github/license/iruirc/spine-toolkit?color=555)](LICENSE)
[![install from iruirc/spine-marketplace](https://img.shields.io/badge/install%20from-iruirc%2Fspine--marketplace-6f42c1)](https://github.com/iruirc/spine-marketplace)

A task lifecycle orchestrator for Claude Code: stages, the artifacts that travel between them, and
the rules for moving from one to the next. It knows nothing about any programming language or
framework — stack knowledge arrives from a **platform plugin** it invokes across the plugin
boundary.

Install it alone to see the process on its own — commands, artifacts, dispatch — with no ecosystem
baked in. Configuring an actual project still needs at least one platform plugin installed alongside
it; `/setup` stops and says so if none is found.

## Install

```
/plugin marketplace add iruirc/spine-marketplace
/plugin install spine-toolkit
```

Then, in a project:

```
/setup
```

`setup` writes `SPINE.md` in the project root, inserts an
`@./SPINE.md` import into your `CLAUDE.md`, and offers to create the task folders and the
`DocsMap.md` registry — it asks before creating either, and never touches an existing one. It
asks which platform plugin serves this project — the candidates are the installed plugins that
expose a `manifest` skill, and with one installed it asks you to confirm that one — and writes
the answer into `## Platform`. Nothing is inferred from the repository, and no block is left for
you to fill in by hand.

From there, tasks are managed with `/spine-toolkit:task-new`, `:task-run`, `:task-continue`,
`:task-redo`, `:task-restart`, `:task-move`, `:task-status`, and, for directions of work,
`:direction-new` and `:direction-assign`, or the equivalent natural-language
phrases ("create task: …", "run 001", "status 001").

Write the `spine-toolkit:` prefix and you are always right. The short `/task-new`, `/task-move`,
`/task-status`, `/direction-new`, `/direction-assign`, `/setup`, `/lang` and `/agent-status` also work, because each has a skill of the
same name to catch them;
`/task-run`, `/task-continue`, `/task-redo` and `/task-restart` are commands with no matching skill,
and bare they resolve to nothing — verified in both an interactive and a headless session.

The plugin's hooks run in every session where it is enabled, inside a task or not. One of them,
`long-sleep-guard`, refuses a foreground `sleep` over 60 s: it would wait its whole length after the
job it waits for has finished, and in Claude Code it holds back that job's completion notification
until it ends. Set `SPINE_SLEEP_LIMIT` (seconds) in the environment to raise the limit.
Another, `walkthrough-stale`, speaks after a `git commit` that changes a finished task's `Done.md`,
`ManualChecks.md` or `Questions.md`: when that task's `Walkthrough.md` is older than them, it tells
the session to refresh the file (`task-walkthrough` → `## After Done`). It never blocks.

### Codex CLI

For a Kotlin project replace the third line with `codex plugin add spine-platform-kotlin@spine`.
The last line is optional: with the driver, Validation drives the running app. The block carries no
comments on purpose: zsh, the macOS default, passes a pasted `#` and the words after it on as
arguments.

```bash
codex plugin marketplace add iruirc/spine-marketplace
codex plugin add spine-toolkit@spine
codex plugin add spine-platform-swift@spine
codex plugin add spine-driver-mobile@spine
```

Start a new Codex session in the project, then run `$spine-toolkit:setup`. Besides `SPINE.md`, it
offers Codex's own settings: rules in `.codex/rules/` that let builds, tests, the simulator or
emulator and `git commit` run without a question and outside the sandbox, and the question menu.
Restart Codex the way its report says. Tasks then run as `$spine-toolkit:orchestrator run 001`, and
`$spine-toolkit:task-new <description>` creates one.
After every Spine update Codex shows "Hooks need review" for its hooks, though they did not change: Codex fingerprints the whole plugin. Trust them (`t`).

What differs from Claude Code: each stage runs as a Codex subagent, one at a time (Codex has no
`Workflow` tool, so a run is always Method B), and an EPIC dispatches its steps one by one.
`/agent-status` reads Claude Code transcripts and has nothing to show in Codex. The stages,
artifacts and questions are the same.

## How a task runs

A task lives in `<tasks_root>/<STATUS>/<id>-<slug>/`, where `<tasks_root>` is the task root: `Work/tasks` in the project, where `Work` is a folder of the project or a link to a task repository of its own, as the `- Work:` line of `## Paths` in `SPINE.md` says; a `- Tasks:` line names another folder, and a project set up earlier keeps its `Tasks` in the project root (`docs/configuration.md`). Its `Task.md` names a `[TASK_TYPE]`, which selects one
of eight profiles:

| Profile | Stages |
|---|---|
| FEATURE | Research → Plan → Execute → Validation → Review → Done |
| BUG | Reproduce → Diagnose → Plan → Fix → Validation → Review → Done |
| REFACTOR | Analyze → Plan → Refactor → Validation → Review → Done |
| TEST | Analyze → Plan → Write → Validation → Review → Done |
| QUICK | Edit → Validation → Review → Done — for a small change `Task.md` already locates, chosen only by the user; Edit checks that it is one before changing anything |
| EPIC | Research → Plan → Execute → Acceptance → Done — Execute is one nested profile run per `.step/`, and each step carries its own Validation and Review; Acceptance runs only under `[MANUAL_CHECKS_PASS] = end`, walking every step's manual checks in one pass |
| RESEARCH | Research → Review → Done |
| REVIEW | Review — single stage, then an auto-move driven by `[REVIEW_STATUS]` |

`skills/orchestrator/SKILL.md` resolves everything a profile needs — profile, mode, progress
verbosity, per-axis stack, start stage, and the role→agent map — then hands a filled contract to the
profile. Each profile ships twice: as a `workflow-*` skill (a procedure a model follows) and as a
script under `workflows/` (the same stages as code the runtime executes).
`scripts/lint-workflows.sh` fails the build if the two drift apart.

Every stage names its owner as a **role**, never as an agent: `[reviewer]`, `[developer]`,
`[architect]`. Which agent a role means is resolved once per run, from the platform's manifest.
The dispatch rules are in `conventions/stage-dispatch.md`.

## The platform contract

spine-toolkit names nine roles and one stack axis (`ecosystem`). Everything else — which agent owns a
role, which axes exist, how to read them off a repository, which skills cover which topic — is
declared by the platform plugin, in a single skill the orchestrator **invokes**:

```
<plugin>/skills/manifest/SKILL.md      →  invoked as  <plugin>:manifest
```

That skill is data, not instructions: five H2 tables (`## Roles`, `## Axes`, `## Heuristics`,
`## Topics`, `## Entrypoints`), two optional blocks (`## Driver`, the driver plugin this platform
recommends; `## Build traces`, folders its build writes that are not leftovers), and no procedure. Invoking a skill is the only channel between the two plugins — core
never reads the host's plugin cache from disk.

Three things to read, in this order:

- **`docs/building-a-platform.md`** — the how-to: from an empty directory to a platform a project can
  be configured against, with the failure modes that fail silently and a release checklist.
- **`conventions/platform-contract.md`** — the contract: every table, every cell, what core does with
  it, and what a platform is free to choose.
- **`tests/fixtures/fixture-platform/`** — a complete, minimal platform plugin. Core's own test suite
  binds against it, so it cannot go stale without the build going red. Copy it and fill it in.

A driver plugin is a separate category — see **`docs/building-a-driver.md`**, how to write a driver
plugin: what drives a running app during Validation.

Check your manifest with:

```
scripts/lint-manifest.sh <path-to-your-plugin>
scripts/lint-core-refs.sh <path-to-your-plugin> --core <path-to-this-checkout>
scripts/lint-driver-manifest.sh <path-to-your-driver-plugin>
```

— each pointed at the plugin's own checkout, not its installed copy.

A platform plugin declares its dependency on core in `plugin.json` as
`{ "name": "spine-toolkit", "version": ">=2.0.0 <3" }` and imports nothing from here: the two
plugins share no code. The lints it needs travel as **adapted forks** — each recording the core
file it came from and that file's sha256, so drift is visible rather than silent. They are not
copies to be restored to match core.

## Project configuration

`SPINE.md` is toolkit-owned; `setup` writes it and `/lang` updates one field of
it. A project set up before 2.29 carries the same file as `CLAUDE-spine-toolkit.md`; it is read
exactly as before, and `/setup` offers to rename it to `SPINE.md` — answer yes, and the import line
in `CLAUDE.md` is rewritten with it. Your own project instructions stay in `CLAUDE.md`, which the toolkit only ever touches to insert
the import line. The blocks and fields the toolkit reads:

`## Project settings` and `## Task defaults` — every setting a run resolves, one
`[FIELD] = [value]` line each, `[LANG]` and `[MODELS]` among them. **`docs/configuration.md`** is the
reference: one section per field, what it governs, its values, its default, and whether a task can
override it. Then `## Platform`, `## Agents` (per-role overrides of the manifest), `## Stack`,
`## Modules` (per-module stack overrides), `## EstimationDeltas`, `## DeliveryMode`, `## AILeverage`,
`## AgentRunCoefficients`, `## Paths`.

Two task-default axes shape the estimate in `Plan.md`. `[ESTIMATION]` (`auto`, `on`, `off`; `auto` is `on` at
`full` and `off` at `lite`) decides whether a task carries one. `[ESTIMATION_UNIT]` (`agent-run`, the default;
`days`; `both`) decides what it is counted in: the agents' run from Execute to Review (`run-forecast`, the
coefficients of `## AgentRunCoefficients`) or engineering days (`feature-estimation`). `## DeliveryMode`,
`## AILeverage` and `## EstimationDeltas` refine only the days estimate and are read at `days` and `both`.

The template writes three more — `## Persona`, `## Rules` and `## Orchestration`. Those are for the
agents reading the file as context, not blocks the toolkit parses.

The template is `templates/spine-md/en.md`.

## Internationalization

English is the source of truth. User-facing strings live in `skills/<name>/locales/en.md` with a
key-for-key `ru.md` beside it, and are referenced from skill bodies by key, never inlined. The active language is `[LANG]` in the
project config; `/lang en|ru` switches it. Skill triggers are bilingual regardless of the
setting — only the response language changes. Convention: `conventions/i18n.md`.

## Development

```
scripts/test-foundation.sh changed
scripts/lint-i18n.sh
scripts/lint-locales.sh
scripts/lint-workflows.sh
scripts/lint-manifest.sh tests/fixtures/fixture-platform
```

`changed` runs the tests that name what the branch touched; `scripts/test-foundation.sh all` runs
the whole suite. Both run one test file at a time unless `jobs` asks for more (see Development
settings below). The runner starts the longest files first, by the times of past runs kept in
`.git/spine-test-times`; files with no time go first, and deleting that file resets the order.

### Development settings

Settings of this machine for developing the plugin live in two files at the plugin root, read as
`key=value` lines and never run. `dev.conf` is committed and holds the defaults, with a comment on
each key. `dev.local.conf` is yours: git ignores it, and a key there wins over `dev.conf`. An
environment variable wins over both for one command. An empty value counts as unset. The plugin never
reads either file when it runs for a user.

| key | variable for one command | what it sets | unset |
|---|---|---|---|
| `jobs` | `SPINE_TEST_JOBS` | how many test files run at once; more than 1 needs GNU `parallel` (`brew install parallel`) | 1 |

```
# dev.local.conf
jobs=8
```

`spine-ops/scripts/status.sh` shows each key, its value and where it came from.

Whatever `jobs` is, every run records the time of each test file in `.git/spine-test-times`, the sum
of the times of its tests, without `setup_file` and `teardown_file`, and starts the longest files first
next time, so a parallel run does not end on a long file that started late. Files with no recorded
time go first, and so does a file whose name holds characters XML escapes (`&`, `<`, `>`, quotes),
which never gets a time; deleting the file resets the order.
