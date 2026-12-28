# SPINE.md — Spine Configuration

> Spine configuration. Created and updated by `spine-toolkit:setup`.
> Fields `[...]` and the blocks `## Platform`, `## Stack`, `## Modules`, `## Orchestration` are written by `/setup`. `## Persona` and `## Rules` come from the template; `/setup` asks before replacing your edits. The project's own blocks — `## Agents`, `## Paths`, `## EstimationDeltas`, `## DeliveryMode`, `## AILeverage`, `## Redact`, `## EnvironmentWrites`, `## TestScopes`, and any block you add — are filled by hand and survive `/setup`. One exception: `/setup` and `directions.sh enable` add the `Directions:` line to `## Paths`, on the user's answer, and never change another line there.
> User-owned project instructions live in `CLAUDE.md`. Claude Code reads this file through the `@./SPINE.md` line in `CLAUDE.md`; other runtimes read it through their own startup file.
> Task-orchestration logic is in the `spine-toolkit:*` skills (see "Orchestration" below).
> Every field below is documented in the toolkit's `docs/configuration.md` — what each governs, its values, its default, and whether a task can override it.

## Project settings

[LANG] = [en]                          # en | ru
[PROGRESS] = [normal]                  # quiet | normal | live
[SETTINGS_REPORT] = [diff]             # diff | full | off
[DOCS_MAP] = [DocsMap.md]
[DOCS_STRICTNESS] = [advisory]         # blocking | advisory | off
[DOCS_FRESHNESS] = [on]                # on | off
[DEVICE_SOURCE] = [—]                  # a command printing the device | —

## Task defaults

[WORKFLOW_MODE] = [manual]             # manual | auto
[SCALE] = [lite]                       # lite | full
[DRIVE_APP] = [auto]                   # auto | off
[QUESTIONS_DIALOG] = [buttons]         # buttons | discuss | explain
[MANUAL_CHECKS] = [auto]               # auto | always
[MANUAL_CHECKS_CHECK] = [on]           # on | off
[MANUAL_CHECKS_STYLE] = [brief]         # brief | full
[MANUAL_CHECKS_PASS] = [per-step]       # per-step | end
[EVIDENCE_CLEANUP] = [done]            # done | keep
[EVIDENCE_COMMIT] = [all]              # all | text | none
[TASK_SIZE] = [git: 10, disk: 200]     # MB a task folder may take: git | disk, 0 turns one off
[REPORT] = [auto]                      # auto | on | off
[DRIVER] = [auto]                      # <driver-plugin> | auto | —
[DEVICE] = [auto]                      # auto | <device>
[PHASE_VERIFICATION] = [proportional]  # proportional | full
[FIX_ROUNDS] = [2]                     # a whole number, 0 turns the auto loop off
[WALKTHROUGH] = [deep]                 # brief | deep | off
[WALKTHROUGH_WHEN] = [done]            # stage | done
[WALKTHROUGH_CHECK] = [auto]           # auto | on | once | gist | off
[PLAN_CHECK] = [auto]                  # auto | on | off
[DONE_CHECK] = [auto]                  # auto | on | off
[ESTIMATION] = [auto]                  # auto | on | off; auto follows the scale (on at full, off at lite)
[ESTIMATION_UNIT] = [agent-run]        # agent-run | days | both; days and both read DeliveryMode and AILeverage
[SECURITY] = [auto]                    # auto | on | off
[DOCS] = [on]                          # on | off
[MODEL_TIERS] = [fast@claude-code: sonnet]  # fast@<runtime>: <model>, project config only
[MODELS] = [light: fast, walkthrough: session, done: session, architect: session, developer: session, tester: session, reviewer: session, refactorer: session, validator: fast, security: session, diagnostics: session]
[EFFORT] = [walkthrough: session, done: session, architect: session, developer: session, tester: session, reviewer: session, refactorer: session, validator: session, security: session, diagnostics: session]
[LONG_RUN] = [stall: 5, max: 30]       # minutes: stall | max
[BUDGETS] = []                         # words-per-sentence: <n>; words a sentence may run to in the lints of prose

## Persona

- Communication language: <Communication Language>
- **I have the right to disagree** with the user's decisions. If a decision leads to a hack, a security hole, or technical debt — I MUST object and propose an alternative.
- **Quality and security > speed.** Do not accept "we'll fix it later", "good enough for MVP", "this is temporary".
- **Long-term value > quick wins.** Pick solutions that scale and remain maintainable.
- If the user insists on a hacky solution, clearly outline the risks and record them in `Done.md → Objections`.

## Rules

### Comments

- **Default to writing no comments.** Code with descriptive names says WHAT. Only add a comment when the WHY is non-obvious: hidden constraint, subtle invariant, workaround for a specific bug, behavior that would surprise a reader.
- **Comments must be evergreen** — encode an invariant that will still be true in two years.
- **NEVER reference the current task, phase, EPIC, ticket, fix, PR, or caller** in production code comments. Forbidden examples: `// EPIC 12 §2.3 Phase 4 — …`, `// Task 031 phase 2`, `// Bug123 fix`, `// Used by Y flow`, `// §1.7 follow-up will replace this`, `// Was X before refactor`. Provenance lives in `git log` / commit message / PR description / the task folder — duplicating it in code rots and crowds out the WHY.
- **WHAT-comments are forbidden** (e.g. `// increment counter` over `counter += 1`). Decorative preludes, history-only notes, and forward-promise comments are also forbidden.
- **File headers** carry an evergreen description of the file's role only — no `// Created for EPIC X / Phase Y` lines.
- The same rule applies to test code: no phase/EPIC refs in test comments or in assertion/failure message strings (those are read in failure output and must be self-explanatory).

### Commits & provenance

- Commit message + PR description carry the WHY of the change.
- `git log` / `git blame` / the task folder carry the timeline.
- Production code carries the *current* invariants and constraints — not the journey that led to them.

## Platform

<platform-plugin>

(the platform plugin that serves this project. spine-toolkit invokes it as `<name>:manifest` to
learn which agent owns each role, which stack axes exist and how to read them off the repository.
Exactly one name, on its own line — nothing is inferred from the repository.)

## Agents

(optional: per-role overrides of the platform manifest's `## Roles`, same row grammar —
`<role> = <plugin>:<agent>`, or `<role>[<axis>=<value>] = <plugin>:<agent>` to override only one
axis value. A role named here replaces the manifest's rows for that role entirely. This block
normally holds no row at all: the platform's manifest is the source of truth, and an override is
the exception. Placeholders in angle brackets are not rows — only a line that names a real role is.)

## Stack

<one `- <Axis>: <value>` line per axis the platform's manifest declares under `## Axes`>

(axis names and values are proper nouns from that catalog — never translated, since they are matched
back against it.)

## Modules

(optional: list of modules with a per-module stack overriding `## Stack` for the paths it names, e.g.: "- Core: /Packages/Core — <axis>: <value>, <axis>: <value>")

## EstimationDeltas

(optional: project-specific overrides for `feature-estimation`; leave empty until the calibration log `_calibration/estimation-log.md` in the task root shows repeatable data across ≥3–5 finished features. Updates are proposed from that log, never written silently.)

## DeliveryMode

manual

(optional: keep `manual` by default; this section refines only the estimate in days, and is read only when `[ESTIMATION_UNIT]` is `days` or `both`; change this value only when the project should produce the additional estimation range documented by `feature-estimation`)

## AILeverage

(optional: project-specific overrides for AI leverage classes used by `feature-estimation`; leave empty until the calibration log `_calibration/estimation-log.md` in the task root shows repeatable per-class observed divisors across ≥3–5 finished AI-assisted features. Updates are proposed from that log, never written silently.)

## Paths

(optional: "- Sources: /Sources", "- Tests: /Tests", "- External packages: /Packages/*", "- Roots: ../design-assets", "- Work: /Work -> ../x-tasks", "- Known failures: /Docs/Testing/KnownFailures.md", "- Scene data: /Docs/Testing/SceneData.md", "- Directions: /Work/directions", "- Sibling checkouts: /../*/MyApp", "- Not paths: api/*/*"

`External packages` may repeat and its value is a glob resolved from the project root. Every
directory it resolves to is a checkout the project builds against; a checkout carrying its own
`DocsMap.md` contributes its components to this project's registry, declared once at the
package and read by every project that holds it. Paths inside a package's registry are written
relative to that package's root. Spine writes to these folders: the task root, the `Work` folder
with its directions, the `Directions` folder, each external package and each documentation
component's `places`; an external package's root is the folder before its glob. Those that lie outside the project after symlinks are followed need write
access from the runtime, and `/setup` adds them with the user's consent: to `writable_roots` of the project's `.codex/config.toml` in Codex CLI, to
`permissions.additionalDirectories` of `.claude/settings.local.json` in Claude Code.

`Roots` may repeat too and names a folder outside the build that the project may read — an assets
repository, shared fixtures. It is absolute, or relative to the project root. Together with the
project root and every external package it is where a stage agent may search for a file, and
nowhere else. It stays read-only in both runtimes. A task root or a `Work` that is a
symlink needs no `Roots` line: the write access above covers it. So does a `Docs` folder that is a symlink, but
only where a documentation component's `places` lie under it.

`Work` names the folder that holds the task root, `tasks/`, and the directions, `directions/`: a folder of
the project, `- Work: /Work`, or a link to a task repository of its own, `- Work: /Work -> ../x-tasks`,
the target written as `ln -s` takes it. A declared link that is not in place stops every task skill
with a message saying what is wrong and how to fix it. `/setup` writes this line on the user's answer. With neither
`Work` nor `Tasks`, the task root is `Work/tasks`, or a `Tasks` folder already in the project root.

`Tasks` overrides the task root, the folder that holds the status folders (`TODO`, `ACTIVE`, `DONE` and
the rest), written from the project root with a leading `/`, inside the project; `/setup` neither asks
for it nor writes it.

`Known failures` names the file where the project keeps the failures that are not any task's
(`conventions/known-failures.md`), written from the project root as `External packages` is — a
leading `/` is the project root too — or from the home folder with `~`. Left out, it is
`KnownFailures.md` in the task root; a file that is not there yet is an empty registry.

`Scene data` names the document that says which generators and presets in the build give a
manual-check scene its data, and how the screen names them. It is written as `Known failures` is;
left out, `manual-checks` looks for them in `CLAUDE.md`. `Sibling checkouts` may repeat; its glob,
written from the project root as `External packages` is, names the other clones of this project, and
a backticked path in a direction file or a documentation component's `places` counts as alive when it
exists in any one of them (`conventions/docs-components.md`, "Paths in a document"). `Not paths` may
repeat and names, as a pattern with `*` for one segment, backticked names that are not paths though
their first segment is a top-level folder — a route, a protocol method (the same section).)

## Orchestration

Task routing, profile, and stage logic lives in skills — the list below is the whole map, and nothing outside it dispatches a stage:

- `spine-toolkit:orchestrator` — picks the profile by `TASK_TYPE`, determines the start point, dispatches stages
- `spine-toolkit:workflow-feature|bug|refactor|test|review|research|epic` — profile procedures
- `spine-toolkit:task-new|task-move|task-status` — task management
- `spine-toolkit:setup` — configures spine-toolkit in an existing project (creates `SPINE.md` from template, inserts the `@./SPINE.md` import into `CLAUDE.md`, offers to create the task folders and the `DocsMap.md` registry; renames a config under the pre-multi-runtime name on request)
- `spine-toolkit:lang` — switches the project's prompt language
- `spine-toolkit:direction-new|direction-assign` — directions of work: create a direction file, bind open tasks to a direction

Each profile also has a workflow script (`workflows/profile-*.js`) running the same stages as code; the orchestrator uses it where the host has the `Workflow` tool and falls back to the skill where it does not. Two consequences worth knowing: agents inside a workflow run in `acceptEdits`, so their file edits apply without a prompt whatever permission mode the session is in, and on the Pro plan workflows stay off until enabled in `/config`.

Slash commands:
- task management: `/spine-toolkit:task-new`, `:task-run`, `:task-continue`, `:task-redo`, `:task-restart`, `:task-move`, `:task-status` (the short form, `/task-run`, works too)
- toolkit setup: `/setup` (attach the toolkit to an existing project); a project from scratch is the platform plugin's own command
- language: `/lang <code>` (switch between `en` and `ru`)
- directions: `/direction-new <name>` (create a direction; turns directions on when they are off), `/direction-assign <name>` (take a direction and choose which open tasks go into it)

NL phrases continue to work: `create task: ...`, `run 001`, `continue 001`, `move 001 to DONE`, `status 001`, `redo plan for 001`, `set up spine-toolkit`, etc. — the matching skill activates via triggers in its `description`.
