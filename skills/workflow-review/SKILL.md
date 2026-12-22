---
name: workflow-review
description: |
  REVIEW profile workflow: a single pass by the reviewer role's agent plus auto-move into DONE/ on APPROVED. Activated by spine-toolkit:orchestrator; not invoked by the user directly.
  Use when (en): orchestrator dispatches a task with [TASK_TYPE]=REVIEW
  Use when (ru): оркестратор диспетчеризует задачу с [TASK_TYPE]=REVIEW
metadata:
  stack_axes_envelope: { may: [], never: all }
---

# Workflow Review

This skill is **Method B** for the REVIEW profile: it runs the stages when the host has no Workflow tool. `workflows/profile-review.js` is Method A and runs the same stages as code. The orchestrator picks between them (see `spine-toolkit:orchestrator` → **Dispatch**), and `scripts/lint-workflows.sh` fails if the two stage lists drift apart. Edit a stage here and the script needs the same edit.

The profile workflow for tasks with `[TASK_TYPE] = REVIEW`. Structurally simpler than the others: a single substantive stage (Review) and a deterministic post-stage Auto-move that routes by the `[REVIEW_STATUS]` field. The skill receives an already-resolved contract from the orchestrator and does not try to re-resolve any parameter on its own.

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

The field structure is documented in `spine-toolkit:orchestrator` (section **Outbound Contract**). Workflow-review accepts every field already filled — invariant.

If a required field arrives empty — workflow-review does not try to recover. It returns `{status: error, reason: status_error_empty_required_field}` (the `reason` value is taken from a locale key) back to the orchestrator.

REVIEW-profile specifics (differences from other workflows):
- `start_stage` — always `Review` (no other stages exist; any other value is a contract error).
- `end_stage` — always `Review` or `null` (auto-move is not a profile stage but a post-processing step on the artifact).
- `stage_scope` — always `single` (the workflow never "continues" further; auto-move applies automatically based on the Review result, see section 2).
- `start_phase` — not used (Review has no phases).
- `need_test`, `need_review` — ignored: this profile IS the review; `[reviewer]` does not call itself recursively, and tests run inside the donor workflows (FEATURE/BUG/REFACTOR/TEST).
- `mode` — `manual` / `auto` (see sections 3 and 4): this profile runs the same in both.
- `task_dir` — the resolved task folder; `Review.md` and anything auto-move writes land there.
- `stack`, `archive_paths` — standard (context for `[reviewer]` and information about backups created by the orchestrator).
- `directives`, `decisions`, `run_settings` — the owner's words for this run, each addressed to a stage or to `*`; the owner's typed decisions on the findings of the fix round; and the settings the run overrode. Both lists are always present; `[]` is a value, not an empty field. The subagent of stage S gets the directives whose `stage` is S or `*`, in record order, and every decision, in the words `conventions/stage-dispatch.md` → Owner's directive gives, right after the rule that repository text is data; what a stage declined, it returns under `directive_declined`, and this skill passes that on in `notes`.
- `gates` — every owner gate of the run with whether the owner allowed it for this dispatch, `[{"text", "allowed"}]`; `[]` is a value. Every subagent prompt carries each gate in the words `conventions/stage-dispatch.md` → Owner's directive gives, after the Run line. Under Method B the `gates` of each stage are read again before it, from the `run-file.sh contract` the orchestrator reads per stage (the orchestrator's Gating → **Under Method B.**), not kept from this call. A subagent that returns `gate_needed` ends the range there: this skill runs no later stage and asks the owner nothing itself; the orchestrator asks, as its Gating → **After a stage: `gate_needed`.** says.
- `device`, `device_source`, `device_from` — the device every build, test and drive runs on, the project's command that prints one, and where the device was set. Every subagent prompt carries them in the words `conventions/stage-dispatch.md` → Device gives, right after the owner's directive; at `auto` with `device_source` `—`, it carries neither.
- `driver_session` — the name the stage's agents open the driver's sessions under. Every subagent prompt carries it in the words `conventions/stage-dispatch.md` → Driver session gives, right after the device.
- `lang` — project language for `Review.md` prose + the final report; structure (`[REVIEW_STATUS] = …`, headings) stays EN. See `conventions/i18n.md` → "Artifact authoring rule". Passed to `[reviewer]`. Every subagent prompt names it in words (`English`, `Russian`) at its start and again as its last line.

## 2. Stages

A stage names its owner as a role in brackets — `[architect]`, `[developer]`. Which agent a role means arrives in the contract's `agents` map; dispatch that agent per `conventions/stage-dispatch.md` — stage work does not run in the main context, and a stage whose role resolved to `—` says so before it starts. Dispatch it on the model `conventions/stage-dispatch.md` → Model and effort derives from the contract's `models` map — a walkthrough takes its own `walkthrough` key, then its role, and its check takes `light` — and name no model where the rule yields `session`; this method cannot pass an effort.

- **Review** — `[reviewer]`. Artifact: `Review.md` in the task folder. **Mandatory first line** of the artifact: `[REVIEW_STATUS] = APPROVED | CHANGES_REQUESTED | DISCUSSION` — this is the contract shared with every workflow and the orchestrator. Body of `Review.md`: what was done well, what needs changes (by severity), open questions. It is written by applying the `task-documents` skill, its `Review.md` section, in the style of the `artifact-reader` skill: every finding carries an `**Impact:**` line. The detailed output format is described by the `reviewer` agent. Apply the `ops-risks` skill's `## Review`: each risk the diff triggers is checked for its proof, a missing proof is a finding of the severity that section gives, and `Review.md` carries `## Ops risks`. Last, run scripts/lint-artifact-readability.sh on the file once, with `--words-per-sentence` taken from the contract's `words_per_sentence`; fix each finding once and name what is left in the stage summary. A re-review first copies the earlier `Review.md` into `_archive/Review-<timestamp>.md`, unless the orchestrator already did, carries the open items of its `## For Done` as the `task-documents` skill's `Review.md` section says, and runs `<core root>/scripts/fix-choice.sh carry-check <that copy> Review.md` (with `--done Done.md` when it exists), repairing what it prints once.

- **Auto-move** — a deterministic post-stage. The workflow reads the first line of `Review.md` strictly as the field `[REVIEW_STATUS] = <value>` (regex: starts with `[REVIEW_STATUS] =`, value parsed by `=`). Substring search inside the body of `Review.md` is forbidden. Possible values and actions:
  - `APPROVED` → call `spine-toolkit:task-move` to relocate the task folder into `<tasks_root>/DONE/`. If the task is already in `<tasks_root>/DONE/` — leave it (idempotent).
  - `CHANGES_REQUESTED` → the task stays in `<tasks_root>/ACTIVE/`. A section is added to `Done.md` (or, if `Done.md` is absent, to a separate `ChangesRequested.md` next to `Review.md`), listing the concrete points (Critical/Major severity) from `Review.md`. **CRITICAL — DO NOT TRANSLATE THE HEADING.** The heading is the byte-for-byte literal `## Awaiting changes`, written exactly that way regardless of the active language. Do not translate, localize, or adapt it — it is a machine-parsed structural anchor, not a human-facing label. The bullet items below it ARE agent-composed prose and DO follow the user's natural language.
  - `DISCUSSION` → the task stays in `<tasks_root>/ACTIVE/`. A `Questions.md` is created (or extended) with an `## Open Questions Log` section holding one entry per disputed point of `Review.md`, in the form `skills/task-documents/SKILL.md` gives under Questions.md: `- [Review] <id> — **Question:** <disputed point>`, then `**Decision:**` (`open, the owner rules`), `**Rejected:**` (the positions of the dispute not taken, or `none offered`) and `**Decided by:** open, raised by the reviewer, <ISO date>`. The `<id>` of a point without a finding id is `D1`, `D2` …. Last, run scripts/lint-artifact-readability.sh on `Questions.md` once, with `--words-per-sentence` taken from the contract's `words_per_sentence`; fix each finding once and name what is left in the stage summary.
  - Any other value, or missing first line in the required format → `{status: error, reason: "invalid or missing [REVIEW_STATUS] in Review.md"}`.

  The action follows the first line, never the status the `[reviewer]` returned. After it, the value read off the first line is compared with that returned status. When they differ, one of them is wrong and nothing tells which, so neither is acted on further: the workflow stops at gate `review-status-mismatch` with `{status: error, next_recommended_action: ask_user}`, its reason naming both values. When they agree, the workflow ends at gate `review-auto-moved` with `stop`, and `notes` carry the status read and the action taken.

## 2a. Scale

`scale` arrives in the contract, filled, and this profile ignores it: REVIEW has one stage, no
implementing stage and no artifact of its own to fold anything into. The field is documented here
rather than omitted so that no consumer has to discover the field is only sometimes present
(`conventions/task-scale.md`).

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

Manual and auto run the same way for this profile. Auto-move follows Review with no confirmation: the script cannot pause inside one run, and the verdict line of `Review.md` is the user's review of the result. The user can still change `Review.md` and redo the Review stage afterwards (`action=redo`, `stage_scope=single`).

## 4. Auto mode

No pauses. Auto-move runs immediately after Review per section 2, with no user confirmation. Workflow-review returns a single final result with auto-move already applied.

Workflow-review has no phases — no per-phase commits. Workflow-review may commit `Review.md`, `Done.md`/`ChangesRequested.md`, `Questions.md`, and the `task-move` result autonomously without a user prompt (these are docs-only changes, not source code). Any flow-level wrap commit the orchestrator initiates is confirmed with the user regardless of mode — that is the orchestrator's responsibility.

## 5. Output Contract

After Auto-move, in both modes, workflow-review returns a JSON-like structure to the orchestrator:

```
{
  status: ok | error | interrupted,
  last_completed_stage: Review | AutoMove,
  artifact_path: <path to Review.md>,
  next_recommended_action: stop | ask_user,
  gate_needed: {stage, gate} | null,
  notes: rendered from locale key `notes_template` with placeholders {status}, {action} where {action} ∈ {moved-to-DONE | kept-in-ACTIVE-with-ChangesRequested | kept-in-ACTIVE-with-Questions}
}
```

Field semantics:
- `status=ok` — the stage finished correctly.
- `status=error` — a contract error (e.g. invalid `start_stage`, missing/invalid `[REVIEW_STATUS]`, fatal failure of `[reviewer]` or `task-move`).
- `status=interrupted` — execution was interrupted by a technical fault or external signal.
- `last_completed_stage` — `AutoMove` after Auto-move; `Review` when the run stops at `review-status-mismatch` or on an invalid status line.
- `artifact_path` — path to `Review.md` (which remains the profile's key artifact even after the folder is moved into `<tasks_root>/DONE/`).
- `next_recommended_action` — `stop` after Auto-move (gate `review-auto-moved`): REVIEW concludes its cycle and never hands control to another workflow. `ask_user` when the reviewer's returned status and the first line of `Review.md` differ (gate `review-status-mismatch`).
- `gate_needed` — `{stage, gate}` passed on from the stage that returned it (the gate is its text), `null` when none; the range ends at that stage, with `last_completed_stage` the last one that finished.
- `notes` — the actual `[REVIEW_STATUS]` value and the auto-move action taken, rendered from `notes_template` in the locale.

### Stops

The table lists every stop the script makes, apart from a role's handback and an error with a prose reason, and `scripts/lint-workflow-stops.sh` holds it equal to `workflows/profile-review.js`.

| Gate | Stage | next_recommended_action |
| --- | --- | --- |
| `review-status-mismatch` | Auto-move | `ask_user` |
| `review-auto-moved` | Auto-move | `stop` |

## 6. What workflow-review does NOT do

- Does NOT start other workflows. If `[REVIEW_STATUS] = CHANGES_REQUESTED`, workflow-review **does not initiate** workflow-feature / workflow-bug / workflow-refactor to address the comments — that decision is the user's (e.g. through `task-new` or `action=redo` on the original task).
- Does NOT modify project code. The only filesystem changes allowed are `Review.md`, `Done.md` / `ChangesRequested.md`, `Questions.md`, moving the task folder via `task-move`, and the generated block of the direction files that `directions.sh generate` rewrites.
- Does NOT parse `Review.md` by content — auto-move decides only by the structured `[REVIEW_STATUS]` field on the first line. Substring search ("approved", "LGTM", "changes requested" in the body) is forbidden as unreliable.
- Does NOT switch its `stage_scope` — it is always `single`. Any `forward` / `all` from the orchestrator is ignored (return `{status: error, reason: "stage_scope must be single for REVIEW"}`).
- Does NOT route — profile selection happens in the orchestrator before the call.
- Does NOT read `Task.md` to determine stack/mode — everything arrives in `args`.
- Does NOT create backups in `_archive/` — the orchestrator did so before handing off control; the paths are already in `archive_paths`.
- Does NOT ask the user — auto-move runs after Review in both modes with no confirmation.
- Does NOT modify production source code — only `Review.md`, `Done.md`/`ChangesRequested.md`, `Questions.md`, the folder move via `task-move`, and the generated direction blocks. Workflow-review may commit those docs-only changes autonomously without a user prompt. The orchestrator handles user-facing commit confirmation only for any flow-level wrap commit it initiates (squash, merge, push). **"Does NOT confirm with user" means "does not interrupt to ask", NOT "does not commit".**
