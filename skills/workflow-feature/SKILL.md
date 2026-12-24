---
name: workflow-feature
description: |
  FEATURE profile workflow: Research → Plan → Execute → Validation → Review → Done. Activated by spine-toolkit:orchestrator; not invoked by the user directly.
  Use when (en): orchestrator dispatches a task with [TASK_TYPE]=FEATURE
  Use when (ru): оркестратор диспетчеризует задачу с [TASK_TYPE]=FEATURE
metadata:
  stack_axes_envelope: { may: all, never: [] }
---

# Workflow Feature

This skill is **Method B** for the FEATURE profile: it runs the stages when the host has no Workflow tool. `workflows/profile-feature.js` is Method A and runs the same stages as code. The orchestrator picks between them (see `spine-toolkit:orchestrator` → **Dispatch**), and `scripts/lint-workflows.sh` fails if the two stage lists drift apart. Edit a stage here and the script needs the same edit.

The profile workflow for tasks with `[TASK_TYPE] = FEATURE`. Implements the sequence of stages; the result of each stage is an artifact file inside the task folder. The skill receives an already-resolved contract from the orchestrator and does not try to re-resolve any parameter on its own.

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

The field structure is documented in `spine-toolkit:orchestrator` (section **Outbound Contract**). Workflow-feature accepts every field already filled — invariant.

If a required field arrives empty — workflow-feature does not try to recover. It returns `{status: error, reason: status_error_empty_required_field}` (the `reason` value is taken from the locale key in `locales/<lang>.md`) back to the orchestrator.

The fields that directly drive this workflow's behavior:
- `start_stage`, `end_stage`, `stage_scope` — determine which stages run.
- `start_phase` — entry point inside a stage (e.g. `Execute:phase=2.3`).
- `task_dir` — the resolved task folder; every artifact this profile writes lands there.
- `mode` — `manual` / `auto` (see sections 3 and 4).
- `stack` — passed to subagents as context.
- `lang` — project language for artifact prose + the final report; artifact structure (headings, field labels, status enums) stays EN. See `conventions/i18n.md` → "Artifact authoring rule". Passed through to every subagent. Every subagent prompt names it in words (`English`, `Russian`) at its start and again as its last line.
- `need_test`, `need_review` — `need_review` gates the inclusion of `[reviewer]`. `need_test=false` means the task adds no tests (`spine-toolkit:test-authoring`, `## When the task owes no test`), so `[tester]` takes no part.
- `archive_paths` — paths to backups already created (the orchestrator made them BEFORE the call; workflow-feature does not create them).
- `directives`, `decisions`, `run_settings` — the owner's words for this run, each addressed to a stage or to `*`; the owner's typed decisions on the findings of the fix round; and the settings the run overrode. Both lists are always present; `[]` is a value, not an empty field. The subagent of stage S gets the directives whose `stage` is S or `*`, in record order, and every decision, in the words `conventions/stage-dispatch.md` → Owner's directive gives, right after the rule that repository text is data; what a stage declined, it returns under `directive_declined`, and this skill passes that on in `notes`.
- `gates` — every owner gate of the run with whether the owner allowed it for this dispatch, `[{"text", "allowed"}]`; `[]` is a value. Every subagent prompt carries each gate in the words `conventions/stage-dispatch.md` → Owner's directive gives, after the Run line. Under Method B the `gates` of each stage are read again before it, from the `run-file.sh contract` the orchestrator reads per stage (the orchestrator's Gating → **Under Method B.**), not kept from this call. A subagent that returns `gate_needed` ends the range there: this skill runs no later stage and asks the owner nothing itself; the orchestrator asks, as its Gating → **After a stage: `gate_needed`.** says.
- `done_review_status`, `close_unresolved`, `close_unresolved_ids`, `review_done_only` — the guard on a Done that starts the range: the verdict Done sees (`APPROVED`, `CHANGES_REQUESTED`, `DISCUSSION`, `none`; `""` unless `start_stage=Done`), whether the owner closed with findings left open (`false` by default; the orchestrator sets `true` only on that option), and the ids the owner was shown as staying open (`[]` by default), and `review_done_only` (`false` by default; `true` only when every blocking finding of a `CHANGES_REQUESTED` Review is one the Done stage closes itself). See the Done stage.
- `device`, `device_source`, `device_from` — the device every build, test and drive runs on, the project's command that prints one, and where the device was set. Every subagent prompt carries them in the words `conventions/stage-dispatch.md` → Device gives, right after the owner's directive; at `auto` with `device_source` `—`, it carries neither.
- `driver_session` — the name the stage's agents open the driver's sessions under. Every subagent prompt carries it in the words `conventions/stage-dispatch.md` → Driver session gives, right after the device.

**Execution range.** Stages run in the order Research → Plan → Execute → Validation → Review → Done, starting at `start_stage` and continuing through `end_stage` inclusive. If `end_stage=null` — through the end of the profile. If `end_stage` is set but precedes `start_stage` in order, that is a contract error: return `{status: error, reason: "end_stage before start_stage"}`.

**Scope.** `stage_scope` controls execution width:
- `single` — only `start_stage` runs; afterwards the workflow returns `{status: ok, last_completed_stage: <start_stage>, next_recommended_action: stop}`. Used for `action=redo`.
- `forward` — `start_stage` plus every subsequent stage up to `end_stage` (or to the end of the profile). Used for `action=run`/`continue`/`restart`/`catch-up`/`fix-review`.
- `all` — equivalent to `forward` with `start_stage = first stage of the profile`. Used for `action=restart-full`.

## 2. Stages

A stage names its owner as a role in brackets — `[architect]`, `[developer]`. Which agent a role means arrives in the contract's `agents` map; dispatch that agent per `conventions/stage-dispatch.md` — stage work does not run in the main context, and a stage whose role resolved to `—` says so before it starts. Dispatch it on the model `conventions/stage-dispatch.md` → Model and effort derives from the contract's `models` map — a walkthrough takes its own `walkthrough` key, then its role, and its check takes `light` — and name no model where the rule yields `session`; this method cannot pass an effort.

- **Research** — `[architect]`, after the `[security]` lens wherever the `security-lens` skill runs it; the architect folds its findings into the risks, or records the verdict line that stands in for them. Artifact: `Research.md` in the task folder. Goal: investigate the domain, surface risks, propose architectural options.

  The architect MUST apply the `feature-requirements` skill and then the `feature-landscape` skill, producing two H2 sections inside `Research.md`, which opens with `## Short answer`; below it come `## Requirements` (Primary / Secondary / Designer questions / Backend questions / Known unknowns) and `## Landscape` (Entity graph / Layer map / Integration points / Work items / Implementation sequence). The architect's analysis is appended as sections named for what they hold.

  Every agent of this stage applies the `task-documents` skill, its `Research.md` section — it holds what the document carries, which outcomes it lists, and what it leaves to `Task.md` and `Plan.md` — and writes in the style of the `artifact-reader` skill. Last, run scripts/lint-artifact-readability.sh on the file once, with `--words-per-sentence` taken from the contract's `words_per_sentence`; fix each finding once and name what is left in the stage summary.

- **Plan** — `[architect]`. Artifact: `Plan.md` with **two layers of progress tracking**:
  1. **Top-level phase progress table** (see `State Detection` in orchestrator: statuses: `conventions/status-icons.md`) — one row per phase, coarse-grained completion. It stays a top-level table, in the `## For the owner` part.
  2. **Per-phase detail section** for each phase — actionable items rendered as **markdown checkboxes** `- [ ] <item>`. Granularity: one checkbox per file to edit, per acceptance criterion, per test to add, per verification step. Granular enough to be ticked individually as the Execute stage progresses. Static prose (rationale, decisions, design notes) stays as plain bullets — only **action items** become checkboxes.

  The plan decomposes the feature into concrete phases and steps. Per-phase action items are seeded from the work-items list in `Research.md ## Landscape ### Work items`.

  The plan applies the `task-documents` skill, its `Plan.md` section — it holds how a step or phase is described, how a risk is written, and what the plan leaves out. It is written in two parts, `## For the owner` and then `## For the implementer`, in the style of the `artifact-reader` skill. The plan's own questions follow the `task-documents` skill's `Plan.md` section: a newly raised question under `Open Questions` is only one that waits for an answer, the plan is written for the recommended option, a phase that cannot start without an answer carries `**Waits for answer:**`, and a repeated Plan puts the owner's answers in and removes `**Plan again:**`. When the contract's `action` is `restart` or `restart-full`, `Plan.md` is written anew, every phase ⚪. Under any other action, and in a Plan repeated after an answer, an existing `Plan.md` is revised in place. The architect's prompt says which. Last, run scripts/lint-artifact-readability.sh on the file once, with `--words-per-sentence` taken from the contract's `words_per_sentence`; fix each finding once and name what is left in the stage summary. When the contract's `plan_check` is `on`, a fresh reader checks `Plan.md` after this stage; the Done bullet says how.

  Unless the contract's `report` is `off`, apply the `task-report` skill's `## When`, `## Where` and `## The decision` and write `[REPORT_DECISION]` and `[REPORT_PATH]`.

  Every phase's detail section opens with a `**Verification:**` line and one checkbox per check it names; the rung comes from the `phase-verification` skill, which holds the rungs, the questions that pick one, and when the line says `full`. The regression set belongs to Validation — a phase checks what it can break, and a phase repeating the whole suite at `proportional` is a defect of the plan. When the contract's `test_scopes` is not empty, a phase in a declared module is checked by its parts (`phase-verification` → `## Module parts`), at Plan, at the implementing stage and at Review.

  Apply the `ops-risks` skill's `## Plan`: the proof of each risk the task will trigger goes into the phase that gives it, and the risk into the plan's risks.

  The architect MUST also add a `## Manual acceptance` section: one line per check that needs a person — a device action, a visual judgment or an external service — stated as what must be true and what changed to make it so, rather than what to press, and ending with `needs:` and which of the three. A check a machine could make is not listed: it is work for a phase, a script or a test named in its `**Verification:**` line, or a line with its reason in `## Not automated`. Nothing qualifies — the single line `Fully automatable.` It is the input Validation turns into `ManualChecks.md`; the `manual-checks` skill holds both halves.

  What the architect estimates follows the contract's `estimation` and `estimation_unit`. With `estimation = off` the plan carries no `## Estimation` and the gate does not run; the Plan stage says nothing of an estimate. With `estimation = on` the architect writes a `## Estimation` section in `Plan.md` by the skill of the unit: `agent-run` (the default) applies the `run-forecast` skill, which writes `### Run forecast`, how long the agents' run from Execute to Review takes as a best and a worst scenario and how many gates it stops at, and the Plan returns it as `run_forecast {best, worst, gates, confidence}`; `days` applies the `feature-estimation` skill, scaling the depth to the feature's risk per the skill's *Estimation depth* table; `both` applies both and keeps one `## Estimation` section. When the task is a step of an epic, the step's own Plan also updates the step's row, and the totals, in the epic's `Plan.md` under `## Estimation` → `### Run forecast`. `## DeliveryMode` and `## AILeverage` are read only at `days` and `both`.

  The estimate is a hard prerequisite for entering Execute, at every unit. The readiness rules, when the gate blocks and what a load-bearing unknown is, are `conventions/estimation-gate.md`; a blocked gate leaves Plan open and the workflow stops at gate `estimation-blocked` with `ask_user`, returning `estimation_gate: blocked` and the plan's `run_forecast` where it has one; Execute does not start. The size of a forecast never blocks. When the project is AI-assisted and the unit includes `days`, `## Estimation` also carries the AI-assisted range; it is informational and does not change the gate.

- **Execute** — `[developer]` + `[tester]` (if `need_test=true` in args). Implements the phases from `Plan.md` step by step, updating both progress layers as work proceeds. **MUST create one git commit per green phase** — autonomously, without a user prompt. Under `fix-review` it runs the single "Review fixes <n>" phase built from `fix_findings` instead of `Plan.md`'s phases (see Done). When the prompt names `redo_after_validation`, the phase is already in `Plan.md` and is reworked as the Method A brief says: the failures are read from that file, a `Redo after Validation:` line goes under the phase's section, and each failed test runs in the set where it failed; the fixes are kept, and a fix that cannot be kept with its tests passing is taken back, its finding unticked, marked `**Left:** owner` and returned unfixed. When the prompt names `resume_after_gate`, the round resumes after an owner gate stopped its code stage: the phase `R<n>` is already in `Plan.md` and is continued as the Method A brief says, with no second row and every finding already ticked kept ticked. A finding whose entry in `Review.md` lists ways under `**Ways:**` is fixed the way marked `(recommended)`, unless an owner's decision of this round names another. A finding whose entry in `Review.md` carries `**Not now:**` is in this list because the owner chose to change it now: make the change its `**Not now:**` line names, unless an owner's decision of this round names another; a `**Not now:**` line that names no change is a decision the owner has not given. A finding whose entry in `Review.md` carries `**Leave as is:**` and no `**Not now:**` names no change: fix it only the way an owner's decision of this round names, and without one leave it as a decision the owner has not given. A finding with none of `**Ways:**`, `**Not now:**` and `**Leave as is:**` whose recommendation chooses between one change and leaving it as it is, is in this list because the owner chose to change it: make that change, unless an owner's decision of this round names another. After its commit — or, when it commits nothing, before it returns — the phase runs `task-ranges.sh untouched <task dir>` from the core root's `scripts/` and names what it printed, verbatim, as `round_code` in its reply, next to the findings it left. When the first line is exactly `none`, the phase appends to `<task dir>/Validation.md`, under a heading `## After review fixes` added at the end of the file when missing, the line `R<n>: no code since the last green Validation — task-ranges.sh untouched printed none.` The reply also says whether the phase added, removed or rewrote a case of `ManualChecks.md` (`manual_checks_changed`; moving `[COVERS]` alone is no change). When it did, the phase committed, and the contract's `manual_checks_check` is `on`, the main context runs `manual-checks` → `## Check` and its one revision on `ManualChecks.md`, with code or without.

  Before any phase runs: with `need_test=false`, a test phase of `Plan.md` — from `start_phase` on — is a defect of the plan. The stage stops at gate `need-test-plan-defect` with `ask_user` before any phase commits, and names each such phase and the two ways out: remove it from `Plan.md`, or set `[NEED_TEST] = [true]` in `Task.md`, then continue the task.

  Per-item flow inside a phase: complete one actionable item → tick its checkbox `- [ ]` → `- [x]` in the per-phase detail section of Plan.md. Per-phase flow: when all the phase's checkboxes except its verification checks are `- [x]` → build → run the checks the phase's `**Verification:**` line names, ticking each one as it passes — a missing line is written, and a line the diff outgrew is raised, by the `phase-verification` skill first; a rung is never lowered → flip the phase's row in the top-level progress table ⚪→✅ → `git add` the phase's files (including the Plan.md updates — both checkboxes and table) → `git commit`. An evidence folder of the task is never added to a phase commit: the orchestrator commits it at the end. After the commit, a check that ran a whole module's tests green gets one line under its checkbox in Plan.md, by the `phase-verification` skill's `## The line`: `ran: <repository> <module> HEAD <sha> tests <N> result "<result line>" log phase-evidence/phase-<id>/<module>.log`, `<sha>` the phase commit in the module's repository, each `result` a result line of the run's log quoted exactly, as the platform's `test-frameworks` defines it, `<N>` the sum of their counts and the log the excerpt `evidence.sh keep` writes in the task folder. A run of named classes, and a red run, get none; the task root is no change, so the line goes in with the next commit, and Validation carries the run instead of repeating it. Commit message format: **Conventional Commits** — `<type>(<scope>): <imperative subject>` followed by an optional body explaining WHY. For Execute-stage commits the type is usually `feat` (use `test` for a test-only phase, `chore` for build/config-only, `refactor` for an interim structural step). **NEVER include the task ID, step ID, or phase number** — provenance lives in `Plan.md`, the branch name, and the PR description. Full spec + anti-examples in `conventions/commit-messages.md`. Example:

  ```
  feat(domain): add ProjectListUseCase

  Encapsulates pagination + filtering that previously lived in the
  Presenter. Lets the ViewModel observe a single async stream instead
  of orchestrating three repositories.
  ```

  If `git log` shows the project uses a different convention for similar tasks, follow that convention instead.

  **A phase is not "done" (✅ in the top table) until ALL its granular checkboxes are `- [x]` AND the phase is committed.** Partial completion stays at 🔵 in the top table with the un-ticked checkboxes still `- [ ]`. Artifacts: source code in the project + tests + the resulting commit history.

  **Comment hygiene (hard rule, enforced by the `developer` agent):** NEVER embed task/phase/EPIC references in production code comments (`// EPIC X §Y Phase Z — …`, `// Task N phase M — …`, `// Bug123 fix`, `// Created for EPIC X`). Phase provenance lives in (a) the Plan.md per-phase checkbox + table row and (b) the per-phase git commit message — duplicating it inline rots and crowds out the evergreen WHY. See the `developer` agent's `## Comment Policy`.

  If `start_phase=<phase_id>` was passed in args — `[developer]` receives that phase as the start point in the Task-tool prompt. Already-completed phases (status `✅` in `Plan.md`) are skipped, not redone. The progress table is updated only for new / changed phases.

  When `[REPORT_DECISION]` is `needed` or `update`, dispatch an agent of this stage's role to write the report by `task-report` → `## The document` and `## Updating`, per `conventions/stage-dispatch.md`.

  When the stage's phases are done, and only when the contract's `walkthrough_when` is `stage`, apply `spine-toolkit:task-walkthrough` and write `Walkthrough.md` — the human-facing account of what actually landed, readable before anything has been validated or reviewed. The value arrives in the contract as `walkthrough`; `conventions/task-settings.md` holds the chain it was resolved along. At `done`, the default, the stage writes nothing and the file waits for Done. It is the depth the contract carries — `brief` or `deep` — and `task-walkthrough` `## The switch` says what each one changes. Written by the same agent that writes `Done.md` — `[architect]`. When the contract's `walkthrough_check` is `on`, `once` or `gist` and the write changed the file, `task-walkthrough` → `## Check` follows it: a fresh agent of the writer's role reads the file alone, and the writer revises from what that reader could not follow — and, when `walkthrough_check` is `on` and that first read named more than three places, once more from a second fresh read, never a third; at `once` it ends after the first revision; at `gist` the reader reads only the top of the file, down to the first `##` heading after `## Summary`, and the writer revises only `## What changed` and `## Summary`, once.

- **Validation** — `[validator]`. Artifact: `Validation.md`, **first line is required** to be `[VALIDATION_STATUS] = PASSED | PASSED_WITH_FLAKES | FAILED | FLAKY` (the shared contract between the `validator`, every `workflow-*`, and the orchestrator; analogous to `[REVIEW_STATUS]`). `PASSED_WITH_FLAKES` means the task's own checks passed and the only failures were flaky tests outside the task, each green on a separate retry; it names them, and it passes the gate as `PASSED` does. For the FEATURE profile, the validator runs a build and a test run of the regression set mandatorily, through the platform's own build and test tooling, and drives a running instance of the app mandatorily when there is a UI layer (views, screens, navigation); driving is skipped for purely domain/infrastructure features. Detailed per-profile behavior (mandatory vs. optional driving steps, log capture, return-digest format) lives with the `validator` agent. Driving is suppressed by any of four causes, and they are handed over identically: the contract's `drive_app` resolving to `off`, no driver resolving at all, a driver that cannot be reached for this run's surface — its server not connected, the module for that surface not installed, or that surface absent from this machine — or a driver that drives none of the surfaces this platform produces. The second of those reaches only a platform that takes part in the driver contract: a platform whose manifest declares no `## Driver` block drives with its own tooling exactly as it did before this contract existed, and that cause fires for it only when it has no tooling to drive a running instance at all, which its validator announces as a declared deviation. In every one of them the check is **deferred, not dropped**: the validator writes the cases a human must run into a separate `ManualChecks.md` and returns the case titles in `manual_checks` — surface that list with the stage report. Which driver condition applied comes back in `driver_status` — no driver, one that cannot be reached, or a mismatched one — because the user's next action differs in each; `drive_app: off` is the project's own setting rather than a driver condition, and needs no such report. The vocabulary and the consequences are `conventions/driver-contract.md`. None of these lowers the verdict on its own. The contract's `manual_checks` key decides when that artifact appears: `auto` only for deferred checks, `always` on every UI-bearing run, including one the validator drove itself. The validator builds the regression set by the `phase-verification` skill's `## Validation's regression` section, from the contract's `validation_ranges`: `task` holds the task's commits per repository, and `rerun` the commits since the last green Validation — when it is null every module of the set runs that no carried run covers, and `conventions/stage-dispatch.md` says how a Method B prompt names them. It builds and tests that set only, and records it in a `## Regression set` section of `Validation.md`, which the `task-documents` skill's `## Validation.md` describes. The project's known failures registry is the file the contract names in `known_failures`, a missing file an empty registry, and the validator only reads it. It classifies every failing test by the `phase-verification` skill's `### Failures outside the task`: one outside the task is a row of `## Outside the task` in `Validation.md`, in the form the `task-documents` skill gives, and an item of the return's `outside_failures`; a `permanent` entry whose test passed goes into `known_failures_cleared`. A green whole-module run that no later commit and no uncommitted edit reaches is carried, not run again: a phase's `ran:` line in `Plan.md`, written `carried <sha> (phase <N>)` in the Run cell, or a green `ran` row of an earlier `Validation.md` — the current file or its copy in `archive_paths` — whatever its status, written `carried <sha> (validation)`. A module red in the latest Validation that ran it runs again. On PASSED or PASSED_WITH_FLAKES it writes the `[VALIDATED_COMMIT]` lines `scripts/task-ranges.sh` prints under `tips --kind validated` in the closing block, exactly as printed; a FAILED or FLAKY Validation writes none. It then runs `scripts/lint-validation-scope.sh` on the task folder, repairs what it names once, runs it again and names what is left in the stage summary. Lines of class `reach` are not findings: it leaves them for Review. On a re-run the validator reads `Validation.md` — or its copy in `archive_paths`, where the stage's backup moved it — before overwriting it, for the counts and HEAD it carries. A `catch-up` is such a re-run over the commits after `Done.md`. Under the contract's `manual_checks_pass` = `end` the cases of a step go to the epic's collective pass, not to a person as the step ends: the validator marks them by the `manual-checks` skill's `## Marks for a collective pass`, and a check deferred only because a driver could not reach it is marked `**Runner:** agent`, not left for a person. Under `per-step` nothing changes. After a fix round the validator closes the findings the round left to it: every unticked finding of any `Review fixes <n>` section of `Plan.md` that carries `**Left:** validation` with `→ Validation` under it. It runs the check and ticks the item. It writes under the item what closed it, the `Validation.md` section and the evidence path, and names it in `Validation.md`. A check that fails leaves the item unticked, and the finding is named in the stage summary like any red check. After a fix round whose `round_code` reads `none` — its first line, trimmed, is exactly `none` —, this stage is skipped: the round touched no code, so there is nothing to validate, and the stage report says so. `round_code` is the code stage's reply when the round ran in this run, else the contract's `round_code`, which the orchestrator sends to a later run after its no-code decision; the dispatcher passes the same value to Validation and Review. A Validation is never skipped while an unticked item in any `Review fixes <n>` section of `Plan.md` carries a line `→ Validation`, or a finding of the round is marked `**Left:** validation`, whatever `round_code` says: that finding is closed by this stage and by no other. The contract's `validation_pending` is `true` while such an item waits.

  The `manual-checks` skill governs `ManualChecks.md`'s shape — its structure, the required fields of a case, and the rules that make a case executable — and reads `Plan.md ## Manual acceptance` as its input. Each line, and each deferred check, becomes a case only when it needs a person, by the `manual-checks` skill's `## Does this check need a person?`; one the run checked itself is covered in `## Scope` with its evidence, any other is a `## Not covered` line, automatable but not automated. Under `auto`, no case left means no file: `Validation.md` carries `manual checks: none — <why>`, naming what was covered and each automatable gap; `always` writes the file regardless. The validator writes `ManualChecks.md` by the `manual-checks` skill, in the style the contract's `manual_checks_style` names, its `[STYLE]` line saying which, refreshing one behind HEAD by `## Refreshing` with the changed files from `git diff --name-only <COVERS>..HEAD`, and runs `scripts/lint-manual-checks.sh` on it, repairs what it names and runs it again. When the contract's `manual_checks_check` is `on` and a passed Validation wrote or changed a `ManualChecks.md` holding a case (moving `[COVERS]` alone is no change), the main context runs `manual-checks` → `## Check`: a fresh `[validator]` on the `light` model walks the file alone, and the validator revises once from what it could not execute.

- **Review** — `[reviewer]` (if `need_review=true` in args). Artifact: `Review.md`, **first line is required** to be `[REVIEW_STATUS] = APPROVED | CHANGES_REQUESTED | DISCUSSION` (this field is the shared contract between workflow-* and the orchestrator; it is also used by `spine-toolkit:workflow-review` for auto-move into DONE/). `Review.md` is written by applying the `task-documents` skill, its `Review.md` section, in the style of the `artifact-reader` skill: every finding carries an `**Impact:**` line. The reviewer runs `task-ranges.sh ranges` with `review_since` (`conventions/task-ranges.md`) as its first step and reads exactly the ranges it prints: the whole task on a first pass, the commits since its previous `[REVIEWED_COMMIT]` lines on a re-review, where it reads no approved commit again and marks each prior Critical and Major Resolved, Still open or Regressed. One that is Still open or Regressed is a finding of the re-review too, under `### Findings` at its severity and in `blocking_findings`. It writes the `[REVIEWED_COMMIT]` lines `scripts/task-ranges.sh` prints under `tips --kind reviewed` in the closing block of `Review.md`, exactly as printed; the first line stays the status line. A finding that editing the task's own files closes, with no code commit, goes under `## For Done` and never alone makes the status `CHANGES_REQUESTED`. The tests the task added or changed are judged by the `test-authoring` skill's `## Review` section; its first two findings always block. Last, run scripts/lint-artifact-readability.sh on the file once, with `--words-per-sentence` taken from the contract's `words_per_sentence`; fix each finding once and name what is left in the stage summary. Then run `scripts/fix-choice.sh list` on `Review.md`; while it exits 2, give each finding its stderr names — one without an id, a repeat of an id — an id of its own, the next free one of its letter, and run it again. Of two findings with one id, renumber: when one of them is an item carried word for word from the previous review's ## For Done, the other; when both are, the second in the file, and the first keeps its id; otherwise the one no other text of Review.md refers to. A carried item is never renumbered but in that second case. Review is not finished while it exits 2. A recommendation that concerns only future tasks and changes nothing in this one goes under `## For Done`. A finding that also describes a code defect of this task stays in `Findings`, and its lesson is a separate `## For Done` item. After a fix round whose `round_code` reads `none` — its first line, trimmed, is exactly `none`, the same value Validation reads —, this stage is skipped when the contract's `prior_review_status` is `APPROVED` and Validation was skipped by the same rule, and the stage report says so. Otherwise it runs, and its prompt adds: "The fix round before this review changed only the task's own files, so the ranges hold no commit. Do not restate the open items as they stand: read the task files the round changed against each prior finding they address, and mark it Resolved when they close it." A re-review first copies the earlier `Review.md` into `_archive/Review-<timestamp>.md`, unless the orchestrator already did, carries the open items of its `## For Done` as the `task-documents` skill's `Review.md` section says, and runs `<core root>/scripts/fix-choice.sh carry-check <that copy> Review.md` (with `--done Done.md` when it exists), repairing what it prints once.

  When the task produced a `ManualChecks.md`, the reviewer reads it as well: a case a tester cannot execute as written is an ordinary finding, by the `manual-checks` skill's `## The case` and `## Grounding`, with `## Brief` in place of `## The case` for a file whose `[STYLE]` is brief — an empty case and a behaviour claim with no code reference included. The plan's half of that contract is checked here too: `Plan.md` is required to carry a `## Manual acceptance` section — the single line `Fully automatable.` when nothing qualifies — and a plan with neither is a finding, since the artifact clause above fires only when an artifact was written at all. A case that needs no person by the `manual-checks` skill's `## Does this check need a person?`, and a `## Manual acceptance` line with no `needs:`, are findings too; neither blocks. Each case is judged by the `manual-checks` skill's `## What a case must prove` too, as that skill's `## Review` says. Apply the `ops-risks` skill's `## Review`: each risk the diff triggers is checked for its proof, a missing proof is a finding of the severity that section gives, and `Review.md` carries `## Ops risks`. Each phase's `**Verification:**` line is judged by the `phase-verification` skill's `## Review` section: a missing line, an under-claimed rung, and — at `proportional` — a phase repeating the whole suite are findings, none of them blocking. Before it re-runs anything the reviewer reads the `## Regression set` of `Validation.md` and runs `scripts/lint-validation-scope.sh` on the task folder: when it prints no finding the reviewer runs no suite and takes the counts from `Validation.md`; when it prints findings the reviewer re-runs what they name — for a repository, the modules of the set in it. A module of the set that Validation did not run is a Major finding and goes into `blocking_findings`, even when the re-run is green — unlike the plan findings above, it blocks although Validation has passed. A dependent module the set leaves out is a Major finding too, and a run of modules outside the set is a Minor finding that never blocks. A line of class `reach` is no finding of the lint: the reviewer confirms from the diff and the manifests that the commits after its carried sha do not reach the module it names, and a carried row they do reach is a Major finding in `blocking_findings`. Each row of `## Outside the task` is checked against the diff by the `phase-verification` skill's `### Failures outside the task`: a failure the diff does reach, listed as outside, is a Major finding in `blocking_findings`. The security verdict line, where the analysis carries one, is judged by the `security-lens` skill's `## Review rule`: a lens skipped by triage or returned empty on a diff that touches the perimeter is a finding, and not a blocking one.

  Unless `report` is `off`, judge the numbers by `task-report` → `## Review`: a number in `Done.md`, `Research.md` or `Plan.md` that the report does not carry, or that disagrees with it, goes under `## For Done` when only the copy is wrong, and into `blocking_findings` when the report itself is wrong — never both.

  A Review whose status is anything other than `APPROVED` — `CHANGES_REQUESTED` or `DISCUSSION` — stops the workflow at gate `review-not-approved` with `ask_user`: Done does not run.

- **Done** — final report `Done.md` (written by applying the `task-documents` skill, its `Done.md` section, in the style of the `artifact-reader` skill): what was done, which artifacts were produced, validation status (build/test result), a mandatory `## Estimate retrospective` section when `Plan.md ## Estimation` exists, in the unit of the axis, and objections (if the user insisted on a contested decision). With `estimation_unit` `agent-run` the `run-forecast` skill writes it: the measured run from `scripts/agent-metrics.sh` against the forecast, and the task's row in `<tasks_root>/_calibration/agent-run-log.md`. With `days` the retrospective MUST capture actual effort via the hybrid model defined in `feature-estimation` (`## Estimate retrospective`): record the auto git proxy (commit-span of the task's phase commits + phase/rework count, labelled `proxy` — never presented as human-days) **always**, plus the user-provided human effort when offered, and use `human ?? proxy` for the in-range verdict; only when neither is available write `unknown` with the missing signal named. In AI-assisted mode, break actual down per leverage class so the calibration loop can narrow the divisors. With `both` the two retrospectives share the one section. The days retrospective also records the feature's data point in the calibration log, correcting this task's row when the log already has one (`feature-estimation` Calibration over time). When `Done.md` already exists — a redo, a restart, a continue after a hand-back — every claim in it is checked against the current artifacts and the `git log` of every repository the task touched before it is kept, and the report says how many claims were corrected, or that every claim held. Before anything else Done closes every item under `## For Done` in `Review.md` by editing the task's own files, never code, and lists each under `## Review findings closed`; the closing block of `Done.md` holds the `[DONE_COMMIT]` lines `scripts/task-ranges.sh` prints under `tips --kind done`. In a `catch-up` — the orchestrator's action for commits that landed after `Done.md`, running Validation → Review → Done over those commits — Done also runs `task-ranges.sh ranges --since done` and appends to `Plan.md` a phase "Catch-up: commits after Done" that names the ranges it prints, marked ✅, with a `**Verification:**` line naming the regression set Validation ran — what it ran and what it carried. Under `fix-review` — the orchestrator's action after Review returns `CHANGES_REQUESTED` — the code-changing stage runs one phase, "Review fixes <n>", built from `fix_findings`: appended to `Plan.md` first with a `**Verification:**` line, then fixed and committed; Validation, Review of those commits and Done follow as usual, and with `after_done` Done also writes the catch-up phase. The phase row has row id `R<n>` and the title "Review fixes <n>" in English whatever the prose language; in its detail section, whose heading holds "Review fixes <n>" and is where the marks below are read, a finding whose recommendation offers more than one way gets a line under it naming the way taken, `by the owner's decision` when a decision chose it, `the recommended way` when no decision named one, and the Review of those commits checks the fix against that line; a finding left unfixed stays unticked, with a line under it saying why and which decision of the owner would let a round fix it, then a bare line of its own, never a list item, exactly `**Left:** validation`, `**Left:** done` or `**Left:** owner`, the value lowercase and with no backticks in the file (`validation`: the next Validation closes it, a driver run, a manual run or any check of that stage, and code would not; `done`: Done closes it by a record in the task's own files, a lesson or a report line, and code would not; `owner`: a round fixes it only on the owner's decision), and under `owner` only, after the mark, an optional line `**Decisions:**`, written only when a decision exists after which a round fixes the finding, followed by one plain list item `- <decision>` per decision, one ending in `(recommended)` when there are two or more; none of those decisions is "do not fix", "a separate task" or "go on"; the marks `**Left:**` and `**Decisions:**`, the values and `(recommended)` stay in English whatever the prose language; the row goes to ⏸️, and the stage stops before Validation, naming each such finding in its reply — the orchestrator decides what follows. Last, run scripts/lint-artifact-readability.sh on the file once, with `--words-per-sentence` taken from the contract's `words_per_sentence`; fix each finding once and name what is left in the stage summary. When `_archive/` holds a copy of the previous review, Done first runs `<core root>/scripts/fix-choice.sh carry-check <the newest copy> Review.md --restore` (with `--done Done.md` when it exists) and closes the restored items too.

  Before Done, when Done is the first stage of the range, `done_review_status` says which verdict Done sees: the `[REVIEW_STATUS]` of line 1 of `Review.md` (`APPROVED`, `CHANGES_REQUESTED`, `DISCUSSION`), `none` when there is no `Review.md` (a run with `need_review=false`), `""` when the range starts earlier. A main session that runs the stage itself (Method B) reads that line itself. `APPROVED` and `none` go on to Done. `CHANGES_REQUESTED` with `review_done_only=true` — every blocking finding is a `## For Done` item the Done stage closes — goes on to Done as `APPROVED` does, with no open-findings section; `review_done_only` never opens `DISCUSSION`. Otherwise `CHANGES_REQUESTED` or `DISCUSSION` with `close_unresolved` not `true` stops the workflow at gate `review-not-approved` with `ask_user`, `review_status` that verdict and the note `Done not run: Review is not APPROVED.`; Done does not run, whatever the owner typed or whichever button led here. Any other value, an empty or a missing one included, is a contract error, and Done does not run. With `close_unresolved=true` — the owner closing with findings open, set by the orchestrator on that option alone — Done runs, and on top of the rules for `Done.md` it writes one sentence in `## Summary` that the task was closed by the owner's decision with the Review verdict `done_review_status` and findings still open, the section `## Open review findings` right before `## What is left and risks` (a line for each id of `close_unresolved_ids`: what it is, what it means for the user, and a link to the `review-close` entry of `Questions.md`), and leaves those ids out of `## Review findings closed`. Last it runs `<core root>/scripts/done-open-findings.sh Done.md <the ids of close_unresolved_ids>` once, fixes each gap it prints once, does not run it again, and names what is left in the stage summary. `close_unresolved=true` with `APPROVED` changes nothing. When Review and Done run in one range, only the gate after Review applies.

  Unless `report` is `off`, first dispatch an agent of the implementing stage's role for `task-report` → `## Links` steps 1–2, then follow steps 3–6 and run `scripts/lint-report-links.sh <task dir>`.

  When the contract's `plan_check` is `on`, the main context checks `Plan.md` after Plan, and when its `done_check` is `on`, `Done.md` after Done: after the stage that wrote `Plan.md` or `Done.md`, dispatch a fresh agent of the writer's role to read the file only, per `artifact-reader` → `## Check`, then revise once. The reader runs on the `light` model and returns a retelling and the places it had to guess; an entry without a quote names no place and is skipped, and the writer revises once from the rest, never a second round, however many places the read named. A reader that returns nothing leaves the file unchecked and stops nothing; the run notes one line per file.

  Refresh `Walkthrough.md` after `Done.md` is written and its commits are made. Done never edits `Walkthrough.md`: an item under `## For Done` about it goes to the writer, and counts as closed once the writer returns the file. When the file is already current and Done committed nothing outside the task root, those items go to one patch instead, by `task-walkthrough`'s `## Patching`: an item counts as closed only when the patch returns it closed, and no fresh reader follows the patch. When no item went to it and `scripts/lint-walkthrough.sh --current <task dir>` exits 0, the writer is not dispatched, and the run says so in one line. `task-walkthrough` owns the refresh rules; its `[COVERS]` line decides whether there is anything to do. A refresh that changed the file is checked the same way. At `walkthrough_when` = `done`, the default, this is usually the first write, over the task's whole range; where the file already exists — a second Done, a catch-up, a file an older release wrote — it is refreshed by `task-walkthrough` → `## Refreshing`.

  Last, Done counts the items of `## For Done`: one that neither Done nor the walkthrough's writer or patch closed stops the workflow at gate `done-findings-open` with `ask_user`, naming each — close them in the task's files, then run Done again. Done also closes every unticked finding of any `Review fixes <n>` section that carries `**Left:** done`. It records the finding in `Done.md`, ticks the item and lists it under `## Review findings closed`; one it left open stops the workflow at `done-findings-open` with `ask_user`, as an open `## For Done` item does.

## 2a. Scale

`scale` arrives in the contract as `lite` or `full`, never empty. `full` runs the stages above
exactly as written. The axis itself — the three levers, the floor, the ratchet and its four
criteria — is `conventions/task-scale.md`; what follows is only what is specific to FEATURE.

At `lite`:

- **Research does not get its own stage.** No agent is dispatched for it and no `Research.md` is
  written. `Plan.md` carries a `## Research` section as the first section under `## For the implementer`, holding what that stage would have found:
  the Primary and Secondary requirements, the work-item list, and the integration points a phase
  will cross. The investigation still happens — it stops being a separate agent and a separate file
  that every later stage re-reads. That section is `Research.md` folded into `Plan.md`, so the
  `task-documents` skill's `Research.md` section applies to it. In `manual` the orchestrator does
  not dispatch it either: a run starts at Plan (`orchestrator` → Folded stages).
- **The security lens runs before Plan instead**, wherever the `security-lens` skill runs it: its
  findings, or the verdict line that stands in for them, go into the `## Research` section.
- **`## Estimation` is not produced and the estimation gate does not run** while `estimation = off`, which
  is what `auto` resolves to at `lite`. An estimate nobody consumes is the paperwork this axis exists to stop; `Done.md`'s `## Estimate retrospective`
  is already conditional on the section existing, so it drops out with it.
- **`Walkthrough.md` is not written** unless `[WALKTHROUGH]` in `Task.md` says so.
- `Validation.md` links to build and test output rather than pasting it. No artifact has a line
  ceiling: length is not measured (`conventions/task-scale.md`).

Unchanged at `lite`: one commit per green phase, tests run before each, `Validation` with its own
agent, and `Review` with an independent one.

**The ratchet.** Both of its points collapse into the planner's first act here, because `lite`
folded Research into Plan and nothing before Plan has measured the perimeter. The `[architect]`
raises the scale by returning `scale_escalation` and then writing `Plan.md` at full depth — with
`## Estimation` and its gate — in the same pass. That holds while `estimation` follows the scale
(`estimation_from = scale`); an explicit `[ESTIMATION] = [off]` stays `off`, and the raised plan writes neither.
A raised plan that reports no `estimation_gate` has no `## Estimation` to act on: the gate counts
that as blocked, Plan stays open and the workflow stops at gate `estimation-blocked` with `ask_user`.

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

After each completed stage the orchestrator asks the user its stage gate, as its Gating → **Manual** defines it (`skills/orchestrator/SKILL.md`): the question and its options are the orchestrator's locale keys, not this skill's.

A `fix-review` round is the exception: its stages, from the code stage up to Review, run as one dispatch with no gate between them — Gating → **A fix round runs as one dispatch.** in `skills/orchestrator/SKILL.md`. Under Method B the main session runs them one after another the same way, and stops only where that item says.

Workflow-feature **does NOT ask the user itself** — it returns control to the orchestrator after a stage completes (see section 5, Output Contract) with `next_recommended_action`. The decision to pause, continue, or capture discussions in `Questions.md` is the orchestrator's responsibility.

If the active host has no structured question tool, the orchestrator uses a textual fallback (numbered options + reply parsing). That is the orchestrator's responsibility, not workflow-feature's.

## 4. Auto mode

No pauses between stages. Workflow-feature runs the stages sequentially within `stage_scope` and returns the final result to the orchestrator in a single output.

**Per-phase commits inside the Execute stage are autonomous** — created without a user prompt, in both manual and auto modes. The only commit that always requires confirmation regardless of mode is a flow-level wrap commit (squash, merge, push) when the orchestrator initiates one. That confirmation is the orchestrator's responsibility, not workflow-feature's.

## 5. Output Contract

After each stage (in `manual` mode) or after a full pass (in `auto` mode), workflow-feature returns a JSON-like structure to the orchestrator:

```
{
  status: ok | error | cancelled | interrupted,
  last_completed_stage: Research | Plan | Execute | Validation | Review | Done,
  artifact_path: <path to the final artifact, e.g. <tasks_root>/ACTIVE/001-feature/Done.md>,
  next_recommended_action: continue | stop | ask_user,
  run_forecast: {best, worst, gates, confidence} | absent,
  estimation_gate: blocked | absent,
  validation_status: PASSED | PASSED_WITH_FLAKES | FAILED | FLAKY | absent,
  outside_failures: [{repository, module, test, outcome: known | flaky | red, entry}] | absent,
  known_failures_cleared: [KF-<N>] | absent,
  gate_needed: {stage, gate} | null,
  notes: <free-form text, optional>
}
```

Field semantics:
- `status=ok` — the stage finished correctly.
- `status=error` — an error occurred (including reasons such as the locale key `status_error_empty_required_field`, an invalid contract, or a fatal subagent failure).
- `status=cancelled` — the user explicitly declined to continue (the orchestrator forwarded `stage_done_option_stop` from its gate; rendered to the user via locale key `status_cancelled_user_no`). A normal outcome, not an error.
- `status=interrupted` — execution was interrupted by a technical fault or external signal (not by user decision): subagent disconnect, timeout, tool unavailable. Requires diagnostics on the orchestrator side.
- `last_completed_stage` — the last stage that actually finished (not the one execution stopped on with an error).
- `artifact_path` — path to the key artifact of the last stage (`Research.md`, `Plan.md`, `Validation.md`, `Review.md`, `Done.md`).
- `next_recommended_action=continue` — the next stage may start immediately; `stop` — natural finish (Done) or a fatal error; `ask_user` — confirmation is needed before continuing (e.g. after a Validation whose `[VALIDATION_STATUS]` is `FAILED | FLAKY`, or after a Review whose `[REVIEW_STATUS]` is anything other than `APPROVED`). Each stop is a gate of `### Stops`.
- `run_forecast` — after a Plan stage whose plan carries `### Run forecast` (`estimation = on`, `estimation_unit` `agent-run` or `both`): that section's four values, as strings. The orchestrator prints it at the manual gate after Plan (`spine-toolkit:orchestrator` → **Gating**), and never reads it back out of `Plan.md`, so a Plan that wrote the section returns it — on a blocked gate too.
- `estimation_gate` — `blocked` only from the `estimation-blocked` stop; absent otherwise.
- `validation_status`, `outside_failures`, `known_failures_cleared` — after a Validation stage: its status line, the rows of `## Outside the task`, and the IDs of its `KF-<N> no longer fails` lines. The orchestrator offers the registry from them (`spine-toolkit:orchestrator` → **Gating**). `PASSED_WITH_FLAKES` passes the gate as `PASSED` does: `continue`, with the note `Validation passed with <n> flake(s) outside the task.`, `<n>` being the items of `outside_failures` whose outcome is `flaky`.
- `gate_needed` — `{stage, gate}` passed on from the stage that returned it (the gate is its text), `null` when none; the range ends at that stage, with `last_completed_stage` the last one that finished.
- `notes` — short free-form description (e.g. the example in locale key `notes_build_failed_example`).

Based on this, the orchestrator decides: continue, abort, or ask the user.

### Stops

The table lists every stop the script makes, apart from a role's handback and an error with a prose reason, and `scripts/lint-workflow-stops.sh` holds it equal to `workflows/profile-feature.js`.

| Gate | Stage | next_recommended_action |
| --- | --- | --- |
| `estimation-blocked` | Plan | `ask_user` |
| `need-test-plan-defect` | Execute | `ask_user` |
| `phases-stalled` | Execute | `ask_user` |
| `validation-not-passed` | Validation | `ask_user` |
| `review-not-approved` | Review | `ask_user` |
| `done-findings-open` | Done | `ask_user` |

## 6. What workflow-feature does NOT do

- Does NOT route — profile selection happens in the orchestrator before the call.
- Does NOT read `Task.md` to determine stack/mode — everything arrives in `args`.
- Does NOT trigger `task-new` or `task-move` — that is not its scope.
- Does NOT decide to skip stages — the orchestrator already passed `start_stage`, `end_stage`, `stage_scope`.
- Does NOT create backups in `_archive/` — the orchestrator did so before handing off control; the paths are already in `archive_paths`.
- Does NOT ask the user — the orchestrator does that between stages in `manual` mode.
- Does NOT **ask** the user before per-phase commits — workflow-feature creates them autonomously after each green phase, with no user prompt. The orchestrator handles user-facing commit confirmation only for any flow-level wrap commit it initiates (squash, merge, push). **"Does NOT confirm with user" means "does not interrupt to ask", NOT "does not commit".** Failing to commit per phase loses incremental progress on interrupt and forces a re-do of the whole Execute stage.
