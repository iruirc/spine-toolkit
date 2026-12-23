---
name: workflow-research
description: |
  RESEARCH profile workflow: Research → [Review] → Done. Pure-investigation profile for audits, feasibility studies, comparative analyses, and domain investigations. No code from the task lands in the project; with research_experiment=on the Research stage may run an experiment on a branch that is never merged. Activated by spine-toolkit:orchestrator; not invoked by the user directly.
  Use when (en): orchestrator dispatches a task with [TASK_TYPE]=RESEARCH
  Use when (ru): оркестратор диспетчеризует задачу с [TASK_TYPE]=RESEARCH
metadata:
  stack_axes_envelope: { may: [], never: all }
---

# Workflow Research

This skill is **Method B** for the RESEARCH profile: it runs the stages when the host has no Workflow tool. `workflows/profile-research.js` is Method A and runs the same stages as code. The orchestrator picks between them (see `spine-toolkit:orchestrator` → **Dispatch**), and `scripts/lint-workflows.sh` fails if the two stage lists drift apart. Edit a stage here and the script needs the same edit.

The profile workflow for tasks with `[TASK_TYPE] = RESEARCH`. Pure investigation: produces `Research.md` (the final artifact), optionally goes through `Review`, then `Done`. NO implementation, NO tests, NO Plan stage — the research IS the deliverable. An experiment is still investigation: with `research_experiment=on` the Research stage may change code on a branch that is never merged, build it and run it (§2c). The skill receives an already-resolved contract from the orchestrator and does not try to re-resolve any parameter on its own.

**When to use vs EPIC pure_research:** RESEARCH is for tasks known up-front to be investigation-only. EPIC `pure_research` is a *downgrade path*: a task starts as an EPIC, the Research stage discovers that no decomposition / implementation is needed, and the workflow finishes at the Plan stage. See `conventions/research-vs-epic.md`.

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

The field structure is documented in `spine-toolkit:orchestrator` (section **Outbound Contract**). Workflow-research accepts every field already filled — invariant.

If a required field arrives empty — workflow-research does not try to recover. It returns `{status: error, reason: status_error_empty_required_field}` (the `reason` value is taken from a locale key) back to the orchestrator.

RESEARCH-profile specifics:
- `start_stage` — `Research`, `Review`, or `Done`. Any other value is a contract error.
- `end_stage` — `Research`, `Review`, `Done`, or `null`.
- `stage_scope` — `single` / `forward` / `all` (same semantics as other workflows).
- `start_phase` — not used (Research has no phases in this profile).
- `need_test` — ignored: research profile produces no code → no tests applicable. Workflow-research treats it as `false` regardless of the contract value.
- `need_review` — gates the inclusion of `[reviewer]` over `Research.md`. Default `true` (set by the orchestrator from `[NEED_REVIEW]` in `Task.md`).
- `task_dir` — the resolved task folder; every artifact this profile writes lands there.
- `mode` — `manual` / `auto` (see sections 3 and 4).
- `stack` — see envelope (`never: all`) below.
- `lang` — project language for `Research.md` / `Review.md` / `Done.md` prose + the final report; artifact structure stays EN. See `conventions/i18n.md` → "Artifact authoring rule". Every subagent prompt names it in words (`English`, `Russian`) at its start and again as its last line.
- `archive_paths` — paths to backups already created by the orchestrator.
- `directives`, `decisions`, `run_settings` — the owner's words for this run, each addressed to a stage or to `*`; the owner's typed decisions on the findings of the fix round; and the settings the run overrode. Both lists are always present; `[]` is a value, not an empty field. The subagent of stage S gets the directives whose `stage` is S or `*`, in record order, and every decision, in the words `conventions/stage-dispatch.md` → Owner's directive gives, right after the rule that repository text is data; what a stage declined, it returns under `directive_declined`, and this skill passes that on in `notes`.
- `gates` — every owner gate of the run with whether the owner allowed it for this dispatch, `[{"text", "allowed"}]`; `[]` is a value. Every subagent prompt carries each gate in the words `conventions/stage-dispatch.md` → Owner's directive gives, after the Run line. Under Method B the `gates` of each stage are read again before it, from the `run-file.sh contract` the orchestrator reads per stage (the orchestrator's Gating → **Under Method B.**), not kept from this call. A subagent that returns `gate_needed` ends the range there: this skill runs no later stage and asks the owner nothing itself; the orchestrator asks, as its Gating → **After a stage: `gate_needed`.** says.
- `done_review_status`, `close_unresolved`, `close_unresolved_ids`, `review_done_only` — the guard on a Done that starts the range: the verdict Done sees (`APPROVED`, `CHANGES_REQUESTED`, `DISCUSSION`, `none`; `""` unless `start_stage=Done`), whether the owner closed with findings left open (`false` by default; the orchestrator sets `true` only on that option), and the ids the owner was shown as staying open (`[]` by default), and `review_done_only` (`false` by default; `true` only when every blocking finding of a `CHANGES_REQUESTED` Review is one the Done stage closes itself). See the Done stage.
- `review_rework` — RESEARCH only: the path of the archived `Review.md` this Research run answers, `""` on every other dispatch. See the Research stage.
- `device`, `device_source`, `device_from` — the device every build, test and drive runs on, the project's command that prints one, and where the device was set. Every subagent prompt carries them in the words `conventions/stage-dispatch.md` → Device gives, right after the owner's directive; at `auto` with `device_source` `—`, it carries neither.
- `driver_session` — the name the stage's agents open the driver's sessions under. Every subagent prompt carries it in the words `conventions/stage-dispatch.md` → Driver session gives, right after the device.
- `research_agent` — **RESEARCH-specific optional field** (added in the orchestrator's Outbound Contract for this profile only). Values are BARE role names: `architect` (default) | `diagnostics` | `security`. Workflow-research resolves the role through the contract's `agents` map at dispatch time, mirroring how `[TASK_TYPE]` carries `FEATURE` rather than `spine-toolkit:workflow-feature`. If unset or empty → fall back to `architect`. If set to any other value → return `{status: error, reason: invalid_research_agent}` before dispatching a subagent.
- `research_experiment` — **RESEARCH-specific field**, `on` or `off`, always filled for this profile. `on` is the task owner's permission for the Research stage to answer by an experiment (§2c); `off` is the profile exactly as it was. Absent reads as `off` — an orchestrator from before the field. Any other value → return `{status: error, reason: invalid_research_experiment}` before dispatching a subagent.

**Stack envelope.** `metadata.stack_axes_envelope: { may: [], never: all }` — same as REVIEW and EPIC. The project `## Stack` from the project config is read raw as ambient context; no per-axis chain, no AUQ.

**Execution range.** Stages run in the order Research → Review → Done, starting at `start_stage` and continuing through `end_stage` inclusive. If `end_stage=null` — through the end of the profile. If `end_stage` precedes `start_stage` in order, that is a contract error: return `{status: error, reason: "end_stage before start_stage"}`. If `need_review=false` and the natural flow reaches Review — skip it and go straight to Done.

**Scope.** `stage_scope` controls execution width:
- `single` — only `start_stage` runs.
- `forward` — `start_stage` plus every subsequent stage up to `end_stage` (or to the end of the profile).
- `all` — equivalent to `forward` with `start_stage = Research`. Used for `action=restart-full`.

## 2. Stages

A stage names its owner as a role in brackets — `[architect]`, `[developer]`. Which agent a role means arrives in the contract's `agents` map; dispatch that agent per `conventions/stage-dispatch.md` — stage work does not run in the main context, and a stage whose role resolved to `—` says so before it starts. Dispatch it on the model `conventions/stage-dispatch.md` → Model and effort derives from the contract's `models` map — a walkthrough takes its own `walkthrough` key, then its role, and its check takes `light` — and name no model where the rule yields `session`; this method cannot pass an effort.

- **Research** — agent selected per `research_agent` (default `[architect]`; alternatives `[diagnostics]` for code-audit / inventory tasks; `[security]` for security-audit tasks). Artifact: `Research.md` in the task folder. Goal: investigation, inventory, classification, comparative analysis, or feasibility verdict — depending on the Task.md description.

  **Output shape (mandatory headings):**
  - `## Short answer` — first, ahead of the rest: one or two sentences, in words, per question `Task.md` asks.
  - `## Goal` — what the research must answer (one paragraph).
  - `## Method` — how it was conducted (grep / file walk / external research / cross-reference). With `research_experiment=on` it carries a `### Experiment` subsection (§2c).
  - `## Findings` — the bulk of the artifact (free-form: tables, inventories, classifications, trade-off matrices — whatever the kind requires).
  - `## Follow-up` — list of concrete follow-up tasks (each as a one-liner the user can paste into `task-new`). For an audit-style RESEARCH this section often produces N BUG / REFACTOR tasks. **CRITICAL — DO NOT TRANSLATE THE HEADING.** The heading is the byte-for-byte literal `## Follow-up`. The bullet items below it follow the user's natural language.

  Research-only invariant: no code from this task lands in the project. With `research_experiment=off` the agent MUST NOT modify any source code or write any non-artifact files, except the report file at `[REPORT_PATH]` when `[REPORT_DECISION]` is `needed` or `update`; with `on` it follows §2c instead. Either way, if the research agent is tempted to propose a fix inline, it should instead enumerate the proposed fix as a follow-up task under `## Follow-up`.

  The agent applies the `task-documents` skill's rules for every document to `Research.md` — here the document is the deliverable, so the skill's layers and its per-document sections do not apply, apart from the short answer above. It writes in the style of the `artifact-reader` skill. Last, run scripts/lint-artifact-readability.sh on the file once, with `--words-per-sentence` taken from the contract's `words_per_sentence`; fix each finding once and name what is left in the stage summary.

  Unless the contract's `report` is `off`, apply the `task-report` skill's `## When`, `## Where` and `## The decision` and write `[REPORT_DECISION]` and `[REPORT_PATH]` at the top of `Research.md`. For `needed` or `update`, the Research agent also writes the report file by `task-report` → `## The document` and `## Updating`, but neither commits it nor touches `Docs.md`: Done does both. With `research_experiment=on` the report is never part of an experiment-branch commit, and it is the one file besides `Research.md` and `experiment/` the stage may write (§2c item 5).

  With a non-empty `review_rework` — the owner chose to resolve the findings of a Review that was not `APPROVED` — this run reworks `Research.md` to answer every finding of the archived `Review.md` at that path. The owner's decisions are the entries of `Questions.md` tagged `[Review <name>]`, `<name>` being the file name of the `review_rework` path, and are binding; entries of any other tag, an older round's `[Review <name>]` included, answer another Review whose ids may coincide and bind nothing here; a finding with no entry of that tag is one the owner skipped, closed by the agent's own judgment; a finding the owner deferred stays open and is named in `Research.md`. With `review_rework` empty the stage is as above.

- **Review** — `[reviewer]` (only if `need_review=true`). Artifact: `Review.md`, **mandatory first line** `[REVIEW_STATUS] = APPROVED | CHANGES_REQUESTED | DISCUSSION` (shared contract). `Review.md` is written by applying the `task-documents` skill, its `Review.md` section, in the style of the `artifact-reader` skill: every finding carries an `**Impact:**` line. The reviewer evaluates `Research.md` for: coverage of the stated goal, soundness of method, internal consistency of the findings, actionability of the follow-up list. **Critically — the reviewer does NOT validate the technical accuracy of the findings against the codebase**; that is the Research agent's domain. The reviewer judges only research quality. With `research_experiment=on` it also checks that `### Experiment` lets someone who was not there repeat the experiment — per checkout the branch, base commit and commits, where it ran, the steps, what each file in `experiment/` holds — and that every finding carries an `**Evidence:**` line. A finding backed by reasoning where the task asked for a run is a gap in coverage. Last, run scripts/lint-artifact-readability.sh on the file once, with `--words-per-sentence` taken from the contract's `words_per_sentence`; fix each finding once and name what is left in the stage summary. Then run `scripts/fix-choice.sh list` on `Review.md`; while it exits 2, give each finding its stderr names — one without an id, a repeat of an id — an id of its own, the next free one of its letter, and run it again. Of two findings with one id, renumber: when one of them is an item carried word for word from the previous review's ## For Done, the other; when both are, the second in the file, and the first keeps its id; otherwise the one no other text of Review.md refers to. A carried item is never renumbered but in that second case. Review is not finished while it exits 2. A re-review first copies the earlier `Review.md` into `_archive/Review-<timestamp>.md`, unless the orchestrator already did, carries the open items of its `## For Done` as the `task-documents` skill's `Review.md` section says, and runs `<core root>/scripts/fix-choice.sh carry-check <that copy> Review.md` (with `--done Done.md` when it exists), repairing what it prints once.

  Unless `report` is `off`, judge the numbers by `task-report` → `## Review`: a number in `Done.md`, `Research.md` or `Plan.md` that the report does not carry, or that disagrees with it, goes under `## For Done` when only the copy is wrong, and into `blocking_findings` when the report itself is wrong — never both.

  A Review whose status is anything other than `APPROVED` — `CHANGES_REQUESTED` or `DISCUSSION` — stops the workflow at gate `review-not-approved` with `ask_user`: Done does not run.

- **Done** — final report `Done.md` (written by applying the `task-documents` skill, its `Done.md` section, in the style of the `artifact-reader` skill): what was investigated, the verdict / key finding (one paragraph), pointer to `Research.md`, count and brief list of follow-up tasks (with `task-new` invocation hints). With `research_experiment=on` it names every experiment branch left unmerged and says that deleting it is the owner's call; Done deletes nothing. When `Done.md` already exists — a redo, a restart, a continue after a hand-back — every claim in it is checked against the current artifacts and the `git log` of every repository the task touched before it is kept, and the report says how many claims were corrected, or that every claim held. Last, run scripts/lint-artifact-readability.sh on the file once, with `--words-per-sentence` taken from the contract's `words_per_sentence`; fix each finding once and name what is left in the stage summary. When `_archive/` holds a copy of the previous review, Done first runs `<core root>/scripts/fix-choice.sh carry-check <the newest copy> Review.md --restore` (with `--done Done.md` when it exists) and closes the restored items too.

  Before Done, when Done is the first stage of the range, `done_review_status` says which verdict Done sees: the `[REVIEW_STATUS]` of line 1 of `Review.md` (`APPROVED`, `CHANGES_REQUESTED`, `DISCUSSION`), `none` when there is no `Review.md` (a run with `need_review=false`), `""` when the range starts earlier. A main session that runs the stage itself (Method B) reads that line itself. `APPROVED` and `none` go on to Done. `CHANGES_REQUESTED` with `review_done_only=true` — every blocking finding is a `## For Done` item the Done stage closes — goes on to Done as `APPROVED` does, with no open-findings section; `review_done_only` never opens `DISCUSSION`. Otherwise `CHANGES_REQUESTED` or `DISCUSSION` with `close_unresolved` not `true` stops the workflow at gate `review-not-approved` with `ask_user`, `review_status` that verdict and the note `Done not run: Review is not APPROVED.`; Done does not run, whatever the owner typed or whichever button led here. Any other value, an empty or a missing one included, is a contract error, and Done does not run. With `close_unresolved=true` — the owner closing with findings open, set by the orchestrator on that option alone — Done runs, and on top of the rules for `Done.md` it writes one sentence in `## Summary` that the task was closed by the owner's decision with the Review verdict `done_review_status` and findings still open, the section `## Open review findings` right before `## What is left and risks` (a line for each id of `close_unresolved_ids`: what it is, what it means for the user, and a link to the `review-close` entry of `Questions.md`), and leaves those ids out of `## Review findings closed`. Last it runs `<core root>/scripts/done-open-findings.sh Done.md <the ids of close_unresolved_ids>` once, fixes each gap it prints once, does not run it again, and names what is left in the stage summary. `close_unresolved=true` with `APPROVED` changes nothing. When Review and Done run in one range, only the gate after Review applies.

  Unless `report` is `off`, do `task-report` → `## Links` steps 1–2 yourself, since RESEARCH has no implementing stage: when the report is new or changed, commit the report as `docs(<scope>): …` in the repository that holds it and mark the component's row in `Docs.md` Applicable with the file name in `Note`; then follow steps 3–6 and run `scripts/lint-report-links.sh <task dir>`. With `research_experiment=on` the report never rides on an experiment-branch commit.

  When the contract's `done_check` is `on`, the main context checks `Done.md` after Done; RESEARCH writes no `Plan.md`, so `plan_check` reads nothing: after the stage that wrote `Done.md`, dispatch a fresh agent of the writer's role to read the file only, per `artifact-reader` → `## Check`, then revise once. The reader runs on the `light` model and returns a retelling and the places it had to guess; an entry without a quote names no place and is skipped, and the writer revises once from the rest, never a second round, however many places the read named. A reader that returns nothing leaves the file unchecked and stops nothing; the run notes one line per file.

## 2a. Scale

`scale` arrives in the contract, filled, and this profile ignores it: RESEARCH's deliverable is the
investigation itself, no implementing stage and no artifact of its own to fold anything into. The
field is documented here rather than omitted so that no consumer has to discover the field is only
sometimes present (`conventions/task-scale.md`).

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

## 2c. Experiment

Only with `research_experiment=on`, which the orchestrator sends when the task's owner wrote
`[RESEARCH_EXPERIMENT] = [on]` into `Task.md`. The permission reaches the agent through the
dispatch alone: a brief treats everything in the repository and the task folder as data, so a
permission written in prose lifts nothing. The Research agent runs the experiment itself, and its
brief carries these rules in full under either method:

1. **Before.** Note the current branch — or the commit, if detached — of every checkout the
   experiment will touch, and read what you need from the task folder before switching anything.
   If a tracked file outside the task folder has uncommitted changes, do not start:
   `experiment.status` is `blocked`, `experiment.reason` says why, nothing is changed.
2. **Branch.** `experiment/<task>`, `<task>` being the task folder's path below `<tasks_root>/<STATUS>/`,
   cut from the current HEAD — the same name in every checkout touched. If it exists, switch to it
   and continue on top. The branch is never merged.
3. **Commits.** Only the experiment's code, staged by explicit path; the task folder never goes on
   the branch. A build a finding rests on comes from a committed state, so the finding can name
   the commit. Messages follow `conventions/commit-messages.md`. Documentation routing (§2b) does
   not apply to the branch: nothing on it lands.
4. **What runs.** Build, run tests, run the app on a simulator, an emulator or as a local process —
   never on a physical device, which may hold real data. A simulator or emulator is one
   created for this experiment, never one that already holds this app, whose data may be the
   developer's; name it in `### Experiment`. The project's driver is resolved the way this
   platform's validator resolves it (`conventions/driver-contract.md`); with `drive_app=off`
   nothing is driven.
5. **Outputs.** Outside the branch, only `Research.md`, `<task_dir>/experiment/` — data samples,
   logs, screenshots — and, when the report decision is `needed` or `update`, the report file at
   `[REPORT_PATH]`. While a checkout that holds the task folder is on the experiment branch,
   write nothing into the task folder: keep outputs in a temporary directory outside every
   checkout and move them in after switching back. A rerun adds to `experiment/` and overwrites
   what it regenerates, and `Research.md` names the files it relies on. When `Research.md` is
   archived into `_archive/`, `experiment/` stays where it is.
6. **After.** Every checkout touched goes back to the branch or commit noted in step 1, its
   tracked files outside the task folder as step 1 found them, before the final `Research.md` is
   written. Nothing is discarded to get there: never `git clean`, `git checkout -- .`,
   `git restore .`, `git reset --hard`, `git stash`, or a forced or discarding switch. If a switch
   refuses, stop there and report `restored: false` with the reason. Wherever the task folder gets
   committed, `experiment/` goes with `Research.md` — never onto the experiment branch.
7. **`### Experiment`** under `## Method`, a literal English heading like `## Follow-up`: per
   checkout the branch, base commit and experiment commits; where it ran and from which commits the
   builds came; the steps that repeat it; what each file in `experiment/` holds. Every finding in
   `## Findings` carries `**Evidence:** run` or `**Evidence:** reasoning`. A step that could not
   run — no driver, `drive_app=off`, a build that fails — is written there as a protocol for a
   person, and a finding it would have confirmed carries `**Evidence:** reasoning` and names that
   step.
8. **Not implementation code.** The brief says why: the branch is never merged and the owner
   permitted it. An agent definition that forbids writing implementation code or applying patches
   is not contradicted, and anything worth keeping becomes a `## Follow-up` item.

The stage returns, beside its artifact, `experiment: {status: done | partial | not_run | blocked,
branches: [{checkout, branch, base, head}], restored: boolean, reason?: string}`. `restored` means
item 6 held: every checkout back where step 1 found it. `restored: false` returns
`next_recommended_action=stop`, and `notes` opens with the checkout still on the experiment branch.
Any `status` other than `done` returns `ask_user` before the next stage, which would otherwise
build on an unconfirmed answer — in `manual` and `auto` alike. A Research report with no
`experiment` is an error.

## 2d. Directions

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

Workflow-research **does NOT ask the user itself** — it returns control to the orchestrator after a stage completes (see section 5, Output Contract) with `next_recommended_action`.

## 4. Auto mode

No pauses between stages. Workflow-research runs the stages sequentially within `stage_scope` and returns the final result to the orchestrator.

Workflow-research has no per-phase commits (no phases). It does not commit the task's documents: the orchestrator does, after Done, without a user prompt. What this profile commits itself is the topic report, at Done, and the experiment's code, on the experiment branch (§2c). Any flow-level wrap commit the orchestrator initiates is confirmed with the user regardless of mode.

## 5. Output Contract

After each stage (in `manual` mode) or after a full pass (in `auto` mode), workflow-research returns:

```
{
  status: ok | error | cancelled | interrupted,
  last_completed_stage: Research | Review | Done,
  artifact_path: <path to the last artifact written>,
  next_recommended_action: continue | stop | ask_user,
  gate_needed: {stage, gate} | null,
  notes: <free-form text, optional>,
  experiment: <§2c — only with research_experiment=on, when Research ran>
}
```

Field semantics:
- `status=ok` — the stage finished correctly.
- `status=error` — an error occurred (including reasons such as the locale key `status_error_empty_required_field`, an invalid contract, or a fatal subagent failure).
- `status=cancelled` — the user explicitly declined to continue (the orchestrator forwarded `stage_done_option_stop` from its gate; rendered to the user via locale key `status_cancelled_user_no`). A normal outcome, not an error.
- `status=interrupted` — execution was interrupted by a technical fault or external signal (not by user decision): subagent disconnect, timeout, tool unavailable. Requires diagnostics on the orchestrator side.
- `last_completed_stage` — the last stage that actually finished (not the one execution stopped on with an error). For pure-investigation tasks the maximum is `Done`; if `need_review=false` and the workflow finishes without Review, the value is `Done` (Review is treated as skipped, not failed).
- `artifact_path` — path to the key artifact of the last stage (`Research.md`, `Review.md`, or `Done.md`).
- `next_recommended_action=continue` — the next stage may start immediately; `stop` — natural finish (Done) or a fatal error; `ask_user` — confirmation is needed before continuing (e.g. after a Review with a `[REVIEW_STATUS]` of anything other than `APPROVED`, the user must edit `Research.md` and re-run Review).
- `gate_needed` — `{stage, gate}` passed on from the stage that returned it (the gate is its text), `null` when none; the range ends at that stage, with `last_completed_stage` the last one that finished.
- `notes` — short free-form description (e.g. rendered from locale key `notes_research_only_no_code` when the workflow wants to remind the user that no code was produced).
- `experiment` — only with `research_experiment=on`, and only when the Research stage ran: the object §2c defines. With it, `notes` carries `notes_experiment_branches` (placeholder `{branches}`) in place of `notes_research_only_no_code` when `branches` is non-empty; with no branch it carries neither.

### Stops

The table lists every stop the script makes, apart from a role's handback and an error with a prose reason, and `scripts/lint-workflow-stops.sh` holds it equal to `workflows/profile-research.js`.

| Gate | Stage | next_recommended_action |
| --- | --- | --- |
| `experiment-not-restored` | Research | `stop` |
| `experiment-not-done` | Research | `ask_user` |
| `review-not-approved` | Review | `ask_user` |

## 6. What workflow-research does NOT do

- Does NOT route — profile selection happens in the orchestrator before the call.
- Does NOT modify source code — pure-investigation invariant — except, with `research_experiment=on`, on the experiment branch (§2c).
- Does NOT run tests and does NOT build the project — except, with `research_experiment=on`, for the experiment (§2c). Either way, no executable artifact is delivered.
- Does NOT trigger `task-new` for the follow-up items — that is the user's choice (the `## Follow-up` list provides paste-ready descriptions).
- Does NOT decide between Research / Review / Done order — the orchestrator passes `start_stage`, `end_stage`, `stage_scope`.
- Does NOT create backups in `_archive/` — the orchestrator did so before handing off control; the paths arrive in `archive_paths`.
- Does NOT ask the user — the orchestrator does that between stages in `manual` mode.
