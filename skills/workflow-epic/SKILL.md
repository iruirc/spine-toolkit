---
name: workflow-epic
description: |
  EPIC profile workflow: Research → Plan → Execute (decomposition or pure-research) → Acceptance (under manual_checks_pass=end) → Done. Activated by spine-toolkit:orchestrator; not invoked by the user directly.
  Use when (en): orchestrator dispatches a task with [TASK_TYPE]=EPIC
  Use when (ru): оркестратор диспетчеризует задачу с [TASK_TYPE]=EPIC
metadata:
  stack_axes_envelope: { may: [], never: all }
---

# Workflow Epic

This skill is **Method B** for the EPIC profile: it runs the stages when the host has no Workflow tool. `workflows/profile-epic.js` is Method A and runs the same stages as code. The orchestrator picks between them (see `spine-toolkit:orchestrator` → **Dispatch**), and `scripts/lint-workflows.sh` fails if the two stage lists drift apart. Edit a stage here and the script needs the same edit.

The profile workflow for tasks with `[TASK_TYPE] = EPIC`. Unlike the other workflow-* skills, EPIC has a branch on the Plan stage: **decomposition** (split into `.step/` subfolders and run them sequentially) or **pure_research** (Research.md is the final artifact; no implementation follows). The skill receives an already-resolved contract from the orchestrator and does not try to re-resolve any parameter on its own.

**Relationship to RESEARCH profile.** `pure_research` here is a *downgrade path*: a task started as an EPIC, the Research stage discovered no decomposition / implementation is needed. For tasks known up-front to be investigation-only (audits, feasibility studies), use `[TASK_TYPE] = RESEARCH` and the `spine-toolkit:workflow-research` profile directly — it has a simpler shape (`Research → [Review] → Done`), no decomposition logic, and an explicit single-agent choice. See `conventions/research-vs-epic.md`.

## Language Resolution

Before producing any user-facing string:

1. Read the project config from the project root (core's `conventions/task-settings.md` → Project config).
2. Find the `[LANG]` field.
3. Take the field's value, lowercase and trim it. That is `<lang>`.
4. If `<lang>` is `en` or `ru`, use it. Otherwise default to `en`.
5. Read this skill's `locales/<lang>.md`. Look up keys by H2 header.
6. If a key is missing, fall back to the same key in `locales/en.md`. If still missing, that's a bug — fail loudly with key name.

Caching: resolve `<lang>` once per skill invocation; do not re-read the project config per string.

## 1. Input Contract

The skill is invoked by `spine-toolkit:orchestrator` via the `Skill` tool with structured `args` in `key=value` form, separated only by newlines — or, in a host without it, with the contract as text in the same form (`runtimes/<runtime>.md`).

The field structure is documented in `spine-toolkit:orchestrator` (section **Outbound Contract**). Workflow-epic accepts every field already filled — invariant.

If a required field arrives empty — workflow-epic does not try to recover. It returns `{status: error, reason: status_error_empty_required_field}` (the `reason` value is taken from the locale key in `locales/<lang>.md`) back to the orchestrator.

Key fields and their EPIC-specific semantics:
- `task_dir` — the resolved epic folder; every artifact this profile writes lands there, and each step folder is `<task_dir>/<step_id>`.
- `start_stage`, `end_stage`, `stage_scope` — determine which stages run.
- `start_phase` — for EPIC means the **`step_id`** (e.g. `start_phase=2.step` or `start_phase=address-form.step`), not a phase inside a stage. Research/Plan stages are not decomposed into the usual phases — the resume unit inside Execute is a step.
- `stage_scope=single` — for EPIC means **"a single step"**, not a single stage. Used for `redo` or pinpoint re-runs of one step.
- `mode` — `manual` / `auto` (see sections 3 and 4). The epic's mode is inherited by each step at delegation time, unless the step has its own `[WORKFLOW_MODE]` in its `Task.md`.
- `stack` — passed to Research/Plan subagents, and inherited by the steps (unless they have their own `## 4. [Stack]`).
- `lang` — project language for artifact prose + the final report; artifact structure (headings, field labels, status enums) stays EN. See `conventions/i18n.md` → "Artifact authoring rule". Passed through to Research/Plan subagents and inherited by every step workflow-*. Every subagent prompt names it in words (`English`, `Russian`) at its start and again as its last line.
- `need_test`, `need_review` — at the epic level only gate Plan/Research; at the step level the decision is made by each step's own workflow-* based on its own Task.md.
- `archive_paths` — paths to backups already created (the orchestrator made them BEFORE the call; workflow-epic does not create them).
- `directives`, `decisions`, `run_settings` — the owner's words for this run, each addressed to a stage or to `*`; the owner's typed decisions on the findings of the fix round; and the settings the run overrode. Both lists are always present; `[]` is a value, not an empty field. The subagent of stage S gets the directives whose `stage` is S or `*`, in record order, and every decision, in the words `conventions/stage-dispatch.md` → Owner's directive gives, right after the rule that repository text is data; its steps get the same `directives`, with their addresses, and `decisions: []`, since a step has its own `Review.md` and rounds; what a stage declined, it returns under `directive_declined`, and this skill passes that on in `notes`.
- `gates` — every owner gate of the run with whether the owner allowed it for this dispatch, `[{"text", "allowed"}]`; `[]` is a value. Every subagent prompt carries each gate in the words `conventions/stage-dispatch.md` → Owner's directive gives, after the Run line. Under Method B the `gates` of each stage are read again before it, from the `run-file.sh contract` the orchestrator reads per stage (the orchestrator's Gating → **Under Method B.**), not kept from this call. A subagent that returns `gate_needed` ends the range there: this skill runs no later stage and asks the owner nothing itself; the orchestrator asks, as its Gating → **After a stage: `gate_needed`.** says.
- `device`, `device_source`, `device_from` — the device every build, test and drive runs on, the project's command that prints one, and where the device was set. Every subagent prompt carries them in the words `conventions/stage-dispatch.md` → Device gives, right after the owner's directive; at `auto` with `device_source` `—`, it carries neither.
- `driver_session` — the name the stage's agents open the driver's sessions under. Every subagent prompt carries it in the words `conventions/stage-dispatch.md` → Driver session gives, right after the device. Only the steps Method A runs nested inside the epic's run get the epic's name; a step dispatched through the orchestrator, by a Method B push or as a `pending_steps` entry, is a run of its own, with its own name.
- `manual_checks_pass` — `per-step` or `end`: when the steps' manual checks are walked. At `per-step` each step's cases go to a person as that step ends, and the `Acceptance` stage does not exist. At `end` the steps mark their cases for one pass and leave them unwalked, and `Acceptance` walks them all after the steps. A step inherits the epic's value unless its own `Task.md` carries `[MANUAL_CHECKS_PASS]`.
- `epic_dispatch_mode` — **an additional optional field, EPIC-specific**: `push` (default) or `pull`. Forces the Execute dispatch model; omitted, the profile decides (see section 2, Execute).
- `plugin_root` — the expanded absolute path of the plugin root, passed to every profile under Method A (orchestrator → Outbound Contract). For EPIC it is also what the fallback builds a path from when a step workflow's name does not resolve, since the workflow sandbox cannot expand `${CLAUDE_PLUGIN_ROOT}` itself. Absent, the script refuses before any stage runs. Method B ignores it.

**Execution range.** Stages run in the order Research → Plan → Execute → Acceptance → Done, starting at `start_stage` and continuing through `end_stage` inclusive. If the Plan stage chose the **pure_research** branch — Execute and Acceptance are skipped, the workflow goes straight to Done with `branch=pure_research`. Acceptance runs only when `manual_checks_pass` is `end`; at `per-step` the walk goes from Execute straight to Done. If `end_stage=null` — through the end of the profile. If `end_stage` is set but precedes `start_stage` in order, that is a contract error: return `{status: error, reason: "end_stage before start_stage"}`.

**Scope.** `stage_scope` controls execution width:
- `single` — only `start_stage` runs. For Execute that means "a single step" (the one named in `start_phase=<step_id>`).
- `forward` — `start_stage` plus every subsequent stage up to `end_stage` (or to the end of the profile).
- `all` — equivalent to `forward` with `start_stage = Research`. Used for `action=restart-full`.

## 2. Stages

A stage names its owner as a role in brackets — `[architect]`, `[developer]`. Which agent a role means arrives in the contract's `agents` map; dispatch that agent per `conventions/stage-dispatch.md` — stage work does not run in the main context, and a stage whose role resolved to `—` says so before it starts. Dispatch it on the model `conventions/stage-dispatch.md` → Model and effort derives from the contract's `models` map — a walkthrough takes its own `walkthrough` key, then its role, and its check takes `light` — and name no model where the rule yields `session`; this method cannot pass an effort.

- **Research** — `[architect]`. Artifact: `Research.md` in the epic's folder. Goal: a wide investigation of the topic (context, actors, constraints, technology options, related modules). The Research output must answer: **is decomposition required** (a large initiative needs to be split into executable chunks) **or is pure research enough** (Research.md is itself the final artifact; no implementation will follow).

  For the **decomposition** branch, the architect MUST apply `feature-requirements` (epic-level Primary / Secondary / Designer / Backend / Known Unknowns) and `feature-landscape` (epic-level entity graph + layer map + integration points). Below the short answer come `## Requirements` and `## Landscape` sections. The landscape's work-items list seeds the step decomposition in the next stage.

  Every agent of this stage applies the `task-documents` skill, its `Research.md` section — it holds what the document carries, which outcomes it lists, and what it leaves to `Task.md` and `Plan.md` — and writes in the style of the `artifact-reader` skill. On either branch `Research.md` opens with `## Short answer`. Last, run scripts/lint-artifact-readability.sh on the file once, with `--words-per-sentence` taken from the contract's `words_per_sentence`; fix each finding once and name what is left in the stage summary.

  For the **pure_research** branch, these sections are optional but recommended where applicable (e.g. a pure-research task investigating a feasibility question still benefits from a Requirements section to scope the inquiry).

- **Plan** — `[architect]`. **Two branches:**

  **Branch A — Decomposition.**
  - Artifact: `Plan.md` with a progress table of **`.step/` subfolders** (not phases inside a single profile).
  - The step decomposition is seeded from `Research.md ## Landscape ### Work items`. Steps group related work items along layer or feature boundaries — typically one step per major layer (Domain / Repository / Networking / UI) or per self-contained sub-feature.
  - With `estimation = off` the epic's Plan carries no `## Estimation`. With `estimation = on` the architect writes an aggregate `## Estimation` into the epic's `Plan.md` by the skill of the unit. At `agent-run` (the default) it applies `run-forecast` at epic level, its `## EPIC` section: `### Run forecast` holds one row per step and the **sum of the step forecasts** as a best and a worst scenario of the agents' run and the gates it stops at; a step not yet planned is forecast from the phases its card expects, and each step's own Plan stage refreshes its row, and the totals, when it writes its `### Run forecast`. At `days` it applies `feature-estimation` at epic level: the epic estimate is the **sum of the per-step ranges** (each step gets its own baseline + scope-aware deltas, exactly like a cross-platform estimate sums per-platform totals — see `feature-estimation` Step 3), reported as a named best/worst epic range, refreshed if a step is re-scoped; when the project is AI-assisted, the aggregate carries both the human and the AI-assisted epic range. `both` writes both into the one section. Unlike a single FEATURE, the epic estimate is **not** an Execute gate — it is an informational planning roll-up, and the epic's Plan returns no `run_forecast` — but it MUST be present before the first step runs. Each step meets `conventions/estimation-gate.md` at its own Plan, under the step's own `[ESTIMATION]`; the epic does not override a step that sets its own.
  - Each step is described as a separate task: it has its own `[TASK_TYPE]` (FEATURE/BUG/REFACTOR/TEST/REVIEW/EPIC/RESEARCH — yes, recursive EPIC and RESEARCH are allowed; never QUICK, which only the user chooses: a Plan that returns a QUICK step retypes it once in its `Task.md` and `Plan.md`, and stops the epic before Execute if QUICK is still there, as `workflows/profile-epic.js` does), its own `[STATUS]` ∈ {PENDING, IN_PROGRESS, DONE, DEFERRED, BLOCKED, SKIPPED} (TODO and ACTIVE are the pre-vocabulary spellings of PENDING and IN_PROGRESS and are read as them), an optional `[WORKFLOW_MODE]`, and its own `## 4. [Stack]` (or inherits from the epic).
  - Each step's `Task.md` is written through `task-new` by applying the `task-documents` skill, its section on a step's `Task.md` — it holds what goes above the anchors `### Expected behaviour`, `### Questions for Research`, `### Acceptance` and under each. The orchestrator checks their three anchors after this stage with `scripts/lint-step-anchors.sh`. A step whose requirements do not fit is too large: split it, never drop a requirement.
  - The plan applies the `task-documents` skill, its `Plan.md` section — it holds how a step is described, how a risk is written, and what the plan leaves out. It is written in two parts, `## For the owner` and then `## For the implementer`, in the style of the `artifact-reader` skill. The plan's own questions follow the `task-documents` skill's `Plan.md` section: a newly raised question under `Open Questions` is only one that waits for an answer, the plan is written for the recommended option, a phase that cannot start without an answer carries `**Waits for answer:**`, and a repeated Plan puts the owner's answers in and removes `**Plan again:**`. In `auto` the plan decides the open questions by the same section: `scripts/open-questions.sh assume` records each and marks it `[ASSUMED]`, and what the plan still waits for is returned in `waiting_questions`. When it is not empty, the workflow stops after the retype and the plan's check, at gate `questions-waiting` with `ask_user`: `notes` name each waiting step and its question, and Execute does not start. On the pure_research branch nothing is held. Here a phase is a step, and the wait line goes into the step's detail section. When the step folders exist already, this is a repeated Plan: a folder that exists is not created again, the `Task.md` of a step that is still PENDING is rewritten in place, keeping its `[TASK_TYPE]` when the user typed it QUICK, and a started or closed step is left as it is. A PENDING step the answer makes unnecessary is not deleted: its `[STATUS]` becomes SKIPPED, which Execute passes over. Then read `[DEPENDS]` in the `Task.md` of every other PENDING step of this epic: a reference to a step skipped this way is never met, since only DONE meets one. Replace it with the step that now does its work, or, when there is none, remove it; when nothing is left in the field, delete the line. The file decides, whatever the `action`: a `Plan.md` that exists is revised in place; when there is no `Plan.md`, it is written new, and an earlier plan, if any, is in `_archive/`. In both cases a step whose folder exists keeps its row, with the state its `Task.md` gives. The Plan returns every step of the epic, existing ones included, except an existing step the user typed QUICK. Last, run scripts/lint-artifact-readability.sh on the file once, with `--words-per-sentence` taken from the contract's `words_per_sentence`; fix each finding once and name what is left in the stage summary.
  - When the contract's `plan_check` is `on`, a fresh reader checks `Plan.md` after this stage; the Done bullet says how.
  - Step folders are created physically: `<tasks_root>/<STATUS>/<epic-id>-<slug>/1.step/`, `2.step/`, …, `address-form.step/` (any name with the `.step` suffix). Each contains its own `Task.md`. Creating the physical folders is the responsibility of `spine-toolkit:task-new` (see section 6).
  - The progress table in Plan.md lists steps in execution order with columns: `Done? | step_id | TASK_TYPE | [STATUS] | short description | artifact`. The **`Done?` column renders as a markdown checkbox** `- [ ]` / `- [x]` mirroring the step's `[STATUS]`: `[x]` when `[STATUS]=DONE`, `[ ]` otherwise. Workflow-epic ticks the checkbox at the moment a step's inner workflow completes (i.e. when `task-move` relocates the step to `DONE/`). The table sits in the `## For the owner` part.

  **Branch B — Pure research.**
  - Artifact: `Research.md` is extended/finalized. `Plan.md` is optional, written as a "research roadmap" (what else needs investigation, no decomposition into executable steps).
  - A roadmap `Plan.md`, when one is written, follows the same `task-documents` `Plan.md` section. Last, run scripts/lint-artifact-readability.sh on the file once, with `--words-per-sentence` taken from the contract's `words_per_sentence`; fix each finding once and name what is left in the stage summary.
  - The workflow proceeds straight to Done (the Execute stage is skipped; in the output contract `branch=pure_research`, `completed_steps=[]`).

  The branch decision is made based on `Research.md` and recorded inside it under an H2 heading. **CRITICAL — DO NOT TRANSLATE THE HEADING.** The heading is the byte-for-byte literal `## Decomposition decision`, written exactly that way regardless of the active language. Do not translate, localize, or adapt it — workflow-epic later parses this exact string to know which branch to take; translating it silently breaks the EPIC profile. The free-form prose under the heading IS composed by the architect agent in the user's natural language. Workflow-epic reads this section and acts accordingly — **it does not pick the branch on its own** (see section 6).

  Unless the contract's `report` is `off`, apply the `task-report` skill's `## When`, `## Where` and `## The decision` and write `[REPORT_DECISION]` and `[REPORT_PATH]`. On the pure-research branch with no `Plan.md`, write them at the top of `Research.md`.

- **Execute** (only on branch A — Decomposition). Walks the `.step/` subfolders sequentially — by prefix order (`1.step` → `2.step` → … for numeric prefixes; for named ones — in the order locked in `Plan.md`). **Steps are NOT run in parallel** — strictly sequential, for predictability and clean state recovery.

  **Per-step commits.** Workflow-epic itself does NOT create commits at the epic level. Each step's inner workflow-* (refactor/feature/bug/test) is responsible for its own per-phase commits, autonomously, without a user prompt. Workflow-epic only ensures the inner workflow runs to completion; the commit history is built up step by step by the inner workflows.

  For each step:
  - Read `<step>/Task.md`, extract `[STATUS]` and `[TASK_TYPE]`.
  - If `[STATUS]` ∈ {DEFERRED, BLOCKED, SKIPPED, DONE} — skip; record the skip in the output contract's `skipped_steps` with the reason and move on.
  - Otherwise — delegate the step (see push vs pull below).
  - If the step returned `status=error` — stop the walk, record in `failed_steps`, return control to the orchestrator with status `partial` (if at least one step had already finished) or `error` (if the very first executable step failed).
  - If the step returned `status=ok` with `next_recommended_action=ask_user`, or with a `validation_status` other than `PASSED` or `PASSED_WITH_FLAKES`, or a `review_status` other than `APPROVED` — it did not reach its end and its work is unverified: stop the walk and record it in `failed_steps`, as for `status=error`, without ticking it in `Plan.md`.
  - If a QUICK step returned `quick_escalation` — its entry check found no QUICK change and nothing was changed: stop the walk and record it in `failed_steps` with that reason, as for `status=error`.
  - If the step returned `status=cancelled` (user declined in its AUQ) — stop the walk, status `partial` or `cancelled`.

  **Push vs Pull dispatch models.**

  - **Push (the recommended default):** the epic runs the step itself and awaits its result before moving on. Method B invokes the `Skill` tool with `name=spine-toolkit:orchestrator` and args describing the step (effectively as a new task: `task_id=<step_id>`, the epic context inherited via args). Method A runs the step's own profile workflow nested, by its registered name, falling back to a path built from `plugin_root` when the name does not resolve. Either way the outcome is recorded and the walk moves on.

  - **Pull (fallback):** workflow-epic **does NOT run the step**. Instead it walks every `.step/` folder, builds an ordered list of `[{step_id, task_id, profile, mode, …}]`, and returns it to the orchestrator via the `Output Contract` in the `pending_steps` field. The orchestrator then sequentially dispatches each step itself as ordinary tasks.

  **Five things force pull, whatever `epic_dispatch_mode` says.** `manual` mode, because the orchestrator asks the user between steps and a running workflow cannot ask. And a step that declares its own `[WORKFLOW_MODE] = [manual]`, for the same reason: a push walk cannot pause for a person, so the step is handed back, and the orchestrator dispatches it as an ordinary task and resolves its mode from its own folder; the steps it runs itself keep `mode=auto`. And a step whose own `[TASK_TYPE]` is `EPIC` under Method A, because the runtime allows exactly one level of nested workflow and a nested epic would need a second. And, under either method, a `RESEARCH` step whose `Task.md` carries `[RESEARCH_EXPERIMENT] = [on]`, because only the orchestrator announces an experiment, runs its driver pre-flight and stops on its gates (`skills/workflow-research/SKILL.md` § 2c). And the runtime `codex-cli`: Codex has no `Skill` tool, so the epic cannot run a step through a nested orchestrator (`runtimes/codex-cli.md`) — there the walk returns from the first executable step. In each case the epic stops at the step it cannot run and returns that step **and every step after it** as `pending_steps` — the walk is ordered, so resuming past a gap would run a step against a state that never existed.

  **Mode selection:**
  - If `epic_dispatch_mode=push` was passed in args — use push, except under the five conditions above.
  - If `epic_dispatch_mode=pull` — use pull (skip actually running the steps; populate `pending_steps`).
  - If the field is absent — default to `push`, subject to the five forced-pull conditions above.

  The documented happy path is push. Pull is the fallback, and in `manual` mode it is the only model.

- **Acceptance** — `[validator]`. Only on branch A, only when `manual_checks_pass` is `end`, and only after a walk with no failed, cancelled or pending steps. Artifacts: `Validation.md` in the epic's folder, its first line `[VALIDATION_STATUS] = PASSED | PASSED_WITH_FLAKES | FAILED | FLAKY`, of which the pass writes only `PASSED`, `FAILED` or `FLAKY`: it runs no regression, so `PASSED_WITH_FLAKES` is a status it only reads back from an existing `Validation.md`; and the pass file `ManualChecks.md` beside it when a case is left for a person.
  - First, when the epic's `Validation.md` already carries `[VALIDATION_STATUS] = PASSED` or `[VALIDATION_STATUS] = PASSED_WITH_FLAKES`, the pass ran before — a forward run that walked the bug steps arrives here again. Change nothing, record the stage as already done ("Acceptance already ran; Validation.md kept") and go on to Done, with no fresh reader and no stop for the user: Done reads that file's `## Agent verdicts` and `**Device:**` lines. A `FAILED` or `FLAKY` status there means the earlier pass did not complete: run the pass again as a fresh one and rewrite the file.
  - Run `scripts/manual-checks-pass.sh collect <epic dir>`. It lists every case of every step that carries no mark yet. When it lists none, write `Validation.md` as the line `[VALIDATION_STATUS] = PASSED` and the line `manual checks: none — no step left a case`, write no pass file, and go on to Done.
  - Otherwise build and launch the app only as far as driving the cases needs; each step's own Validation already ran its build and tests. Drive every case marked `**Runner:** agent` and every other case the driver reaches whole, with no device action, visual judgment or external service. The device and the four causes that suspend driving are the ones every Validation stage names: `drive_app` off, no driver, a driver that cannot be reached, or one that drives none of this platform's surfaces. Whichever holds, nothing is driven and every case goes to the person.
  - Each verdict is a row of the table `## Agent verdicts` in `Validation.md`, `| Case | Mark | Evidence |`, the case keyed `<step>/MC-<n>`, the mark `PASS`, `FAIL (<why>)` or `BLOCKED (<why>)`. A FAIL is a verdict on the case: the status line says `FAILED` only when the pass itself could not be run. A case the agent did not reach goes to the person with its reason.
  - Write the pass file by the `manual-checks` skill's `## Collective pass` section, in the epic's `manual_checks_style`, with the cases left for a person only, and run `scripts/lint-manual-checks.sh` on it. Every case `collect` lists is copied whole as its own `#### <step>/MC-<n>.` with its own `**Result:**` token: two cases are never merged into one, not even when they differ only in conditions or device, and a case for another device goes into that device's session. A case that is neither in the pass file nor a row of `## Agent verdicts` is lost, and Done stops on it. When the contract's `manual_checks_check` is `on`, a fresh reader then checks it by that skill's `## Check`, as after any Validation.
  - When the stage's own status is `FAILED` or `FLAKY`, return `next_recommended_action=ask_user` with `last_completed_stage=Acceptance` and do not run Done.
  - Change no production code, no tests and no file of a step. When a case is left for a person, return `next_recommended_action=ask_user` with `last_completed_stage=Acceptance`, and tell the user to walk `<epic>/ManualChecks.md`, fill its `**Result:**` line, then continue the task. With none left, go on to Done.

- **Done** — final report `Done.md` for the epic, only after a walk with no failed, cancelled or pending steps; otherwise the return's notes say how many steps are complete and which are not, and `Done.md` is not written. It is written by applying the `task-documents` skill, its `Done.md` section, in the style of the `artifact-reader` skill. The decisions an agent took in `auto`, the steps' included, go under `## Decided without the owner`, and the questions left without an answer under `## What is left and risks`, as that section of `task-documents` says. The report holds:
  - Which steps finished (with links to their `Done.md`).
  - Which were skipped and why (DEFERRED/BLOCKED/SKIPPED/DONE_already).
  - Which BLOCKED steps require user action (an explicit list with the blocker description).
  - Overall epic progress (X out of Y steps complete).
  - A mandatory `## Estimate retrospective` section (branch A only, and only when the epic's `Plan.md` carries `## Estimation`) that rolls up every completed step's own retrospective, in the unit of the axis. At `agent-run` it sums the steps' forecasts against the steps' summed measured run (`run-forecast`, its `## EPIC` section), gives an in-range verdict and any variance reason, and records one folded row, `type = EPIC`, in `<tasks_root>/_calibration/agent-run-log.md`; calibration does not read that row. At `days` it is the aggregate estimated epic range vs the summed actual effort, an in-range verdict, and any variance reason; actual effort is captured per the hybrid model defined in `feature-estimation` (`## Estimate retrospective` — user-provided human effort when available, else the auto git proxy labelled as such, else `unknown`); the epic row sums the step rows in matching units and never mixes human-days with proxy values in the same total, and this roll-up also appends/refreshes the epic's data point in the calibration log (`feature-estimation` Calibration over time). At `both` the two share the one section.
  - Objections (aggregated from each step's `Done.md` if the user insisted on a contested decision in any of them).
  - For branch B (pure_research) — Done.md is short, points at `Research.md` as the final artifact; the steps section is empty; no estimate retrospective is required.
  - When `Done.md` already exists — a redo, a continue after a hand-back — every claim in it is checked against the current artifacts and the `git log` of every repository the task touched before it is kept, and the report says how many claims were corrected, or that every claim held.
  - Last, run scripts/lint-artifact-readability.sh on the file once, with `--words-per-sentence` taken from the contract's `words_per_sentence`; fix each finding once and name what is left in the stage summary. When `_archive/` holds a copy of the previous review, Done first runs `<core root>/scripts/fix-choice.sh carry-check <the newest copy> Review.md --restore` (with `--done Done.md` when it exists) and closes the restored items too.

  When `manual_checks_pass` is `end` on branch A, the report waits on the collective pass. Before anything else, run `scripts/manual-checks-pass.sh marks <epic dir>`:
  - no pass file, no agent verdicts and no case left in `collect` — the report is written as above;
  - no pass file but agent verdicts — the agent walked the cases, so its verdicts are the marks, and every case `collect` lists is unmarked unless it has a verdict (the bullet below stops on it). With a verdict for every case they go through writeback and the bug steps below like the marks of a pass file;
  - a case still unmarked — stop with `ask_user` and list it: a case whose `**Result:**` token is still `__`, and a case `collect` lists that the pass file leaves out altogether (no token, no row in `## Agent verdicts`; with no pass file, no verdict of the agent). Tell the person that a listed case may be missing from the pass file, and that it is marked by adding `<step>/MC-<n> <MARK>` to the pass file's `**Result:**` line, or in the step's own `ManualChecks.md`; with no pass file, say instead that the listed cases were never walked: run the Acceptance stage, or mark them in their step files;
  - every case marked — run `scripts/manual-checks-pass.sh writeback <epic dir>`, which writes each mark into the file of its step; when it refuses, stop with `ask_user` and its line. Then each `FAIL` needs a bug step: a `.step/` folder whose `Task.md` names the case as `<step>/MC-<n>`. For each `FAIL` with none, create one through `task-new` after the last step, with `[TASK_TYPE] = BUG`, `[STATUS] = PENDING` and `[MANUAL_CHECKS_PASS] = per-step`, the failed case copied whole as the reproduction — a person's mark from the pass file, an agent's mark from the step's own `ManualChecks.md` (its case `MC-<n>`), since the pass file holds only the person's cases and with no pass file there is none — and a row in the progress table of `Plan.md`. Return the new steps in `pending_steps`, `next_recommended_action=continue`, and no report: it waits for them, as it waits for any pending step. Because a bug step is `per-step`, its own Validation walks the case again, and Acceptance does not run a second time;
  - otherwise the report also carries `## Manual acceptance`: the devices of the pass and their OS versions — from its sessions and the `**Device:**` lines of the epic's `Validation.md`, or from those lines alone when there is no pass file — the counts of PASS / FAIL / BLOCKED / DROPPED, and a link to each bug step.

  Unless `report` is `off`, first dispatch the `[architect]`, once, after the walk of the steps or the pure-research branch, per `conventions/stage-dispatch.md`: on `needed` or `update` it writes or updates the report by `task-report` → `## The document` and `## Updating`, marks the component's row in `Docs.md` Applicable with the file name in `Note`, and commits the report as `docs(<scope>): …` in the repository that holds it; it then does `task-report` → `## Links` steps 1–2. Then follow steps 3–6 and run `scripts/lint-report-links.sh <task dir>`.

  When the contract's `plan_check` is `on`, the main context checks `Plan.md` after Plan on the decomposition branch, and when its `done_check` is `on`, `Done.md` after Done on either branch; a roadmap `Plan.md` of the pure-research branch is not read: after the stage that wrote `Plan.md` or `Done.md`, dispatch a fresh agent of the writer's role to read the file only, per `artifact-reader` → `## Check`, then revise once. The reader runs on the `light` model and returns a retelling and the places it had to guess; an entry without a quote names no place and is skipped, and the writer revises once from the rest, never a second round, however many places the read named. A reader that returns nothing leaves the file unchecked and stops nothing; the run notes one line per file.

  On branch A, and only for a walk with no failed, cancelled or pending steps, `Walkthrough.md` is written after the Done agent returns, which never edits it: whatever Done commits outside the task root is then inside the range. Its writer applies `spine-toolkit:task-walkthrough` — the value arrives in the contract as `walkthrough`; `conventions/task-settings.md` holds the chain it was resolved along. It is the depth the contract carries — `brief` or `deep` — and `task-walkthrough` `## The switch` says what each one changes. At `deep` the step stands in for the commit — a glossary, the order of the steps, and a section per step. An epic has no commits of its own: the file sits a layer above the steps, linking to each step's own walkthrough rather than restating it. When the contract's `walkthrough_check` is `on`, `once` or `gist` and the write changed the file, `task-walkthrough` → `## Check` follows it: a fresh agent of the writer's role reads the file alone, and the writer revises from what that reader could not follow — and, when `walkthrough_check` is `on` and that first read named more than three places, once more from a second fresh read, never a third; at `once` it ends after the first revision; at `gist` the reader reads only the top of the file, down to the first `##` heading after `## Summary`, and the writer revises only `## What changed` and `## Summary`, once. Branch B gets none — there is no implementation to walk through.

## 2a. Scale

`scale` arrives in the contract as `lite` or `full`, never empty. The axis is
`conventions/task-scale.md`; EPIC's relationship to it is one rule.

**The epic's own stages are not gated by it.** Research and Plan at epic level are the
decomposition decision and the step list, and an initiative large enough to be an epic has already
answered the question the axis asks. Neither folds, at either value.

**Steps inherit it.** Each `.step/` folder is dispatched as a task of its own, and it takes the
epic's `scale` unless its own `Task.md` carries `[SCALE]`, which wins — the same precedence every
other per-step field has (`[WORKFLOW_MODE]`, `## 4. [Stack]`, `[NEED_TEST]`, `[NEED_REVIEW]`). This
is where the axis pays: the artifacts of a twenty-six-step epic are the epic's volume, and its own
two artifacts are a rounding error beside them. A QUICK step is the exception: it is always `lite`,
whatever the epic or its own `[SCALE]` says.

A step that raises itself to `full` raises itself only. The raise is written into that step's
`Task.md`, and the epic's value is untouched — one step turning out to be large says nothing about
the next one.

## 2b. Documentation

`workflows/profile-*.js` carries this in its shared prelude; here it is the same three points,
because the two methods run the same profile.

A change set is matched against the components the project declares in its registry —
`conventions/docs-components.md` for the format, `scripts/docs-route.sh` for the matching.
Whether a rule actually moved is not computed: it is answered per component in the task's
`Docs.md`, in three states, Applicable, N/A with a reason, and Pending, by applying `spine-toolkit:docs-route`.

Every path is relative to the project root, which in a multi-repository project is the container
the checkouts sit in. A diff is not: pipe each checkout's through `reorigin <checkout>` and feed
the concatenation. A phase changing code in one repository and its documentation in another is
the ordinary case here, not the exception.

- **Plan** — run `route` with the paths the plan intends to touch; the components it names go
  into the phase rows, so the obligation hangs on a phase and not on the task.
- **End of the implementing stage, per phase** — run `route` with that phase's
  `git diff --name-status`, answer every row it opens, then run `check` with the same change set
  before committing. Exit 1 means a `blocking` question is still open and the phase does not
  close; exit 2 means the registry or the `Docs.md` table itself is malformed — fix that, it is
  not a question anyone can answer.
- **Done** — run `audit`. It names components living away from their coverage and files
  created outside every `covers` and every `places`; both are advisory and neither stops anything.
- **Review** — run `check` with the task's whole change set and no `--phase`. It names every row
  still open across all phases; report them, do not enforce them.

All of it is skipped by a stage that changes no files, by a task whose `Task.md` carries `[DOCS] =
[off]`, by a project whose config carries the same, and by a project that declares
no components at all — neither in the map named by `[DOCS_MAP]`, `DocsMap.md` by default —
nor in any package it holds, so a project that declares nothing is served by silence.
Review surfaces a row of `Docs.md` left `Pending` for an explicit accept or defer.

## 2c. Directions

`workflows/profile-*.js` carries this in its shared prelude; here it is the same note.

At Done, run `<core root>/scripts/directions.sh generate <project root>`, then
`<core root>/scripts/directions.sh check <project root> --task <task folder>`; `conventions/directions.md`
says what they do. Exit 1 from `generate` names a refused file, exit 1 from `check` lists findings; exit 2 is a
`refused:` line on stdout saying why nothing was rewritten or checked, or a usage or task-root message
on stderr. Put them in the stage's summary;
none of them stops the stage. Both are silent and exit 0 in a project whose config has no
`Directions:` path, so they are run without asking whether directions are on.

## 3. Manual mode

After each stage (Research, Plan) and **after each step in Execute**, the orchestrator asks the user its stage gate, as its Gating → **Manual** defines it (`skills/orchestrator/SKILL.md`): the question and its options are the orchestrator's locale keys, not this skill's.

Workflow-epic **does NOT ask the user itself** — it returns control to the orchestrator after a stage or a step completes with `next_recommended_action`. The decision to pause, continue, or capture discussions in the epic's `Questions.md` is the orchestrator's responsibility.

In push mode, pauses between the inner stages of a step are the responsibility of the nested orchestrator call (it dispatches the step as an ordinary task). Workflow-epic only pauses between **steps themselves**, not inside them.

## 4. Auto mode

No pauses. One exception: a plan that still waits for an answer stops the run after Plan, at gate `questions-waiting`, as the Plan stage above says. Steps in Execute run sequentially one after another; the only interruption is when a step returns `status=error` or `status=cancelled`. Per-step commits are created autonomously by each step's inner workflow-* (no user prompt). The only commit that always requires confirmation regardless of mode is a flow-level wrap commit (squash, merge, push) the orchestrator may initiate after Done — that confirmation is the orchestrator's responsibility, not workflow-epic's.

On the decomposition branch the orchestrator still checks the steps' anchors between Plan and Execute — `scripts/lint-step-anchors.sh` — and sends a step back to the architect once. It is a check, not a pause, so it runs in `auto` as well.

## 5. Output Contract (extended)

The EPIC output contract is extended with fields for steps and the branch. After each stage (in `manual` mode) or after a full pass (in `auto` mode), workflow-epic returns a JSON-like structure to the orchestrator:

```
{
  status: ok | error | cancelled | interrupted | partial,
  last_completed_stage: Research | Plan | Execute | Acceptance | Done,
  branch: decomposition | pure_research,
  artifact_path: <path to Done.md or Research.md>,
  next_recommended_action: continue | stop | ask_user,
  waiting_questions: [{id, phase, line, state: open | deferred | unknown | replan}] | absent,
  gate_needed: {stage, gate, step?} | null,
  notes: <free-form text, optional>,

  # For the decomposition branch — extended fields:
  completed_steps: [{step_id, task_id, status: ok|error|cancelled|interrupted}],
  skipped_steps:   [{step_id, task_id, reason: DEFERRED|BLOCKED|SKIPPED|DONE_already}],
  failed_steps:    [{step_id, task_id, error_reason}],

  # For the pull model:
  pending_steps:   [{step_id, task_id, profile, mode, stack, ...}]
}
```

Field semantics:
- `status=ok` — every executable step (or the single stage) finished successfully.
- `status=error` — a fatal error (e.g. the first step crashed or the contract was violated).
- `status=cancelled` — the user explicitly declined to continue (rendered to the user via locale key `status_cancelled_user_no`). A normal outcome.
- `status=interrupted` — execution was interrupted by a technical fault (timeout, subagent loss).
- `status=partial` — **EPIC-specific**: some steps finished successfully and some failed/blocked/cancelled. The orchestrator decides what to show the user and whether to continue.
- `branch=decomposition` — the Plan stage chose decomposition; there are steps.
- `branch=pure_research` — the Plan stage chose pure research; `completed_steps`/`skipped_steps`/`failed_steps`/`pending_steps` are empty.
- `last_completed_stage` — the last stage that actually finished. On the pure_research branch that is still `Done`: Execute is skipped, but a short `Done.md` is written, and `branch=pure_research` is what tells the orchestrator no steps ran.
- `artifact_path` — path to the key artifact: `Done.md` for decomposition; `Research.md` (or `Plan.md` if a research roadmap exists) for pure_research — a pure-research epic's deliverable is the research, not the report about it.
- `next_recommended_action=continue` — the next stage or step may start immediately; `stop` — finish or fatal error; `ask_user` — confirmation is needed (e.g. after `partial` or after a step whose Review returned `CHANGES_REQUESTED`).
- `waiting_questions` — after a Plan stage in `auto` whose plan still waits for an answer or has not taken one in (`replan`): the records `scripts/open-questions.sh waits` prints, without `item`. `id` and `phase` may be `null`; `line` is the line of `Plan.md`. Absent when nothing waits, and in `manual`.
- `gate_needed` — `{stage, gate, step?}` passed on from the stage that returned it (the gate is its text), `null` when none; the range ends at that stage, with `last_completed_stage` the last one that finished. For the gate of a pushed step, `stage` is `Execute` and `step` is that step's `step_id`.
- `pending_steps` — populated only in the pull model; an ordered list of steps the orchestrator must sequentially dispatch itself. In push mode this is always `[]`.

Based on this, the orchestrator decides: continue, abort, ask the user, or dispatch the pending_steps.

### Stops

The table lists every stop the script makes, apart from a role's handback and an error with a prose reason, and `scripts/lint-workflow-stops.sh` holds it equal to `workflows/profile-epic.js`.

| Gate | Stage | next_recommended_action |
| --- | --- | --- |
| `questions-waiting` | Plan | `ask_user` |
| `validation-not-passed` | Acceptance | `ask_user` |
| `collective-pass-open` | Acceptance | `ask_user` |
| `pass-marks-missing` | Done | `ask_user` |
| `pass-writeback-failed` | Done | `ask_user` |

## 6. What workflow-epic does NOT do

- Does NOT route — profile selection happens in the orchestrator before the call.
- Does NOT read the epic's `Task.md` to determine stack/mode — everything arrives in `args`.
- Does NOT create `.step/` subfolders itself — that is the responsibility of `spine-toolkit:task-new` (invoked by the orchestrator or the user before EPIC starts, or by the Plan stage instructing the architect to create step folders via task-new).
- Does NOT modify step `[STATUS]` values — that is the job of `spine-toolkit:task-move` (invoked by the subagent inside each step at completion).
- Does NOT decide between pure_research vs decomposition — that decision is recorded inside `Research.md` under the `## Decomposition decision` heading during the Research stage; workflow-epic just reads it and acts.
- Does NOT dispatch steps in parallel — only sequentially (for predictability and clean resume).
- Does NOT create backups in `_archive/` — the orchestrator did so before handing off control; the paths are already in `archive_paths`.
- Does NOT ask the user — the orchestrator does that between stages and between steps in `manual` mode.
- Does NOT create commits at the epic level — per-phase commits are the responsibility of each step's inner workflow-* (created autonomously without a user prompt). The orchestrator handles user-facing commit confirmation only for any flow-level wrap commit it initiates after Done (squash, merge, push). **"Does NOT confirm with user" means "does not interrupt to ask"; the inner step workflows still commit per phase.**
