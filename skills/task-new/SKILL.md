---
name: task-new
description: |
  Creates and fills a Task.md scaffold in the task root, in STATUS/NNN-slug/ (or nested as .step inside an epic). Formalizes the user's description and fills sections; does not implement anything or research the codebase.
  Use when (en): "create task", "new task", "ft", "create sub-task for N", "step for N", "named step for N"
  Use when (ru): "создай задачу", "новая задача", "ft", "создай под-задачу для N", "step для N", "шаг для N", "создай шаг NAME для N"
---

# Task New

Creates a numbered task folder + Task.md scaffold and fills it with the user's formalized description. Single action (no separate scaffold vs fill stages).

## Language Resolution

Before producing any user-facing string:

1. Read the project config from the project root (core's `conventions/task-settings.md` → Project config).
2. Find the `[LANG]` field.
3. Take the field's value, lowercase and trim it. That is `<lang>`.
4. If `<lang>` is `en` or `ru`, use it. Otherwise default to `en`.
5. Read this skill's `locales/<lang>.md`. Look up keys by H2 header.
6. If a key is missing, fall back to the same key in `locales/en.md`. If still missing, that's a bug — fail loudly with key name.

Caching: resolve `<lang>` once per skill invocation; do not re-read the project config per string.

## Triggers

Bilingual triggers are listed in the frontmatter `description:`. Both EN and RU phrases activate the skill regardless of the project's active language; the body of the formalized Task.md follows the user's natural language.

Root task triggers cover variants like: "create task", "new task", "ft" + description, or with an explicit status ("create task in TODO", "in BACKLOG", "in RESEARCH").

Step-task triggers cover sub-tasks of an epic: "create sub-task for 052", "step for 052", "shag for epic 052" — including named steps ("create step address-form for 052").

## Task.md Template

The Task.md template is **NOT inlined in this skill body**. It lives in two physical files inside the toolkit's `templates/task-md/` folder:

- `templates/task-md/task-root.md` — for root tasks (no `[STATUS]` field).
- `templates/task-md/task-step.md` — for step tasks (includes `[STATUS]`).

Use `conventions/agent-tooling.md` for host-neutral file-access and question
terms. The skill **MUST load the template via the file-read mechanism and write
it via the file-write mechanism, byte-for-byte**, with only `{{...}}`
placeholder substitution. Do NOT retype the template inline, do NOT paraphrase
it, do NOT translate any of its literal characters.

Section headings (`## 1. [Files]` … `## 6. [StackTrace]`), the `**Date:**` label, and bracketed metadata (`[TASK_TYPE]`, `[NEED_TEST]`, `[NEED_REVIEW]`, `[WORKFLOW_MODE]`, `[STATUS]`) are stable machine identifiers parsed by `orchestrator`, `task-status`, `task-move`, and `workflow-*`. Translating any of them silently breaks parsing across the toolkit. The mechanical copy step guarantees they reach disk unmodified.

Localize ONLY the **prose the user composes inside the sections** (their natural language). The section headings themselves stay exactly as the template provides them.

This is the canonical "Artifact authoring rule" — single source in `conventions/i18n.md` (structure EN, prose per project `[LANG]`). Every artifact-producing skill and agent references that rule; `task-new` is its first application (Task.md creation).

For reference, the templates contain these placeholders:

| Placeholder | Substituted value |
|---|---|
| `{{DATE}}` | Today's ISO date (`YYYY-MM-DD`). |
| `{{NNN_SLUG}}` | The folder name, e.g. `001-profile-screen`. |
| `{{TASK_TYPE}}` | `FEATURE` \| `BUG` \| `REFACTOR` \| `QUICK` \| `REVIEW` \| `TEST` \| `EPIC` \| `RESEARCH` (decided in step 4 below). |
| `{{NEED_TEST}}` | `true` \| `false` (decided in step 7 below). |
| `{{NEED_REVIEW}}` | `true` \| `false` (decided in step 7 below). |
| `{{STATUS}}` | (`task-step.md` only) `PENDING` \| `IN_PROGRESS` \| `DONE` \| `DEFERRED` \| `BLOCKED` \| `SKIPPED`. |

## Process — root task

0. **The task root.** Run `<core root>/scripts/resolve-settings.sh tasks-root` from the project root. Exit 2 means there is no project config or the task root is refused: a `Tasks:` or `Work:` line, or a declared `Work` link that is not in place. Print its message and stop. Otherwise the printed folder is `<tasks_root>`, the task root (`conventions/task-settings.md`); every `<tasks_root>` below is that folder.
1. **Choose the start status** by keywords (default `ACTIVE/`); the same intent in any language maps to the same status:
   - "plan it" / "in TODO" / "later" → `TODO/`
   - "to backlog" / "future idea" → `BACKLOG/`
   - "research epic" / "long research" → `RESEARCH/`
   - "in UNABLE_FIX" (rare; usually set later) → `UNABLE_FIX/`
   - Default → `ACTIVE/`
   - Explicit "create in <STATUS>" → that STATUS folder
2. **Get the next NNN** (numbers are unique across ALL statuses, including `DONE/`):
   - List each status directory explicitly (`ls <tasks_root>/<STATUS>/` for every status folder that exists). Do NOT rely on a recursive glob or `find` without `-L`: in some projects `<tasks_root>` is a symlink or lies under one, and non-following traversal silently returns nothing — a partial scan is exactly what produces duplicate numbers.
   - Collect all entries starting with a number (`^\d{3}`, with or without a `-slug` suffix — a malformed bare-number folder still occupies its number), take the max, add 1.
   - **Collision check**: verify no `<tasks_root>/*/<NNN>-*` (or bare `<tasks_root>/*/<NNN>`) exists for the chosen NNN; if it does — increment and re-check. Re-run this check right before creating the folder: a parallel session may have taken the number in the meantime.
3. **Make the folder**: `<tasks_root>/STATUS/NNN-slug/`.
4. **Decide `{{TASK_TYPE}}`** by intent (matched across languages):
   - The user named the type QUICK — the words in locale key `task_type_quick_keywords` → `QUICK`. Checked first, and only ever on the user's own word: QUICK removes Reproduce, the investigation and Plan, so no description of the work selects it (`conventions/task-scale.md` → QUICK).
   - "bug" / "crash" / "doesn't work" / "regression" → `BUG`
   - "epic" / "roadmap" / "investigate a large area" → `EPIC`
   - "refactor" / "extract" / "split into modules" → `REFACTOR`
   - "review" / "look at the diff" → `REVIEW`
   - "write tests" / "cover with tests" / "unit tests" → `TEST`
   - Research-only intent keywords from locale key `task_type_research_keywords` (audit, investigate without changes, inventory, feasibility, spike, comparative analysis, research without "epic", plus localized equivalents) → `RESEARCH`
   - Default → `FEATURE`
5. **Decide `{{NEED_TEST}}` / `{{NEED_REVIEW}}`** — default `true` / `true`. Flip to `false` when:
   - Visual/cosmetic ("change color", "move button", "update icon", "update localization string") → `NEED_TEST = false`.
   - `TASK_TYPE` is `REVIEW` or `EPIC` → both flags become `false` (not applicable).
   - `TASK_TYPE` is `QUICK` → `NEED_TEST = false`, `NEED_REVIEW = true`; the user's explicit word turns either the other way.
   - `TASK_TYPE` is `TEST` → `NEED_TEST = false` (the tests ARE the artifact); `NEED_REVIEW = true` by default — `workflow-test` Review judges the quality of the written tests.
   - `TASK_TYPE` is `RESEARCH` → `NEED_TEST = false` (no code → no tests); `NEED_REVIEW = true` by default (research output benefits from review).
   - The user explicitly asked for the work without tests or without review.
6. **Locate the template**:
   `<core root>/templates/task-md/task-root.md`, the core root found as `conventions/agent-tooling.md` → Plugin Roots And Templates says — never a version folder of the plugin cache found by listing.
7. **Read the template, substitute placeholders, write the result** as a single mechanical pass:
   - Read the template via the file-read mechanism. Do NOT retype it. Do NOT paraphrase it. Do NOT translate any character of it.
   - Substitute `{{DATE}}`, `{{NNN_SLUG}}`, `{{TASK_TYPE}}`, `{{NEED_TEST}}`, `{{NEED_REVIEW}}` with the values determined above. Touch ONLY the `{{...}}` tokens; every other character is preserved exactly.
   - Write the result via the file-write mechanism to `<tasks_root>/<STATUS>/<NNN-slug>/Task.md`.
8. **Fill section bodies** with the user's prose using the file-edit mechanism (one targeted edit per section). Append text under each H2 heading without changing the heading itself:
   - File paths, screenshot paths → `## 1. [Files]`
   - Context / current behavior / problem → `## 2. [Description]`
   - What to do / questions / reproduction steps → `## 3. [Task]`
   - Logs → `## 5. [Logs]` (only if present in the request)
   - Stack traces / crashlogs → `## 6. [StackTrace]` (only if present)
   The prose follows the user's natural language. The headings themselves are not touched.
   Apply the `task-documents` skill, its section on a root task's `Task.md`: keep the owner's words in the what-and-why layer, give an example only where the owner gave one, and write what the owner left open as an open question.
   **Attachments.** A file the owner gave to the task as material is an attachment: a screenshot, a log, a design export. A file the owner only names, as something to change or to look at in the project, is not: a source file of the project is not an attachment. Copy each attachment with a shell copy that never overwrites (`cp -n`), not by reading and writing it, into `<task folder>/Attachments/<name>`, where `<name>` is the file's base name. It is copied, never moved: the original stays where it was.
   - A name already taken in that folder gets `-2`, then `-3`, before the extension. Look for the taken name before the copy: `cp -n` skips an existing file without a word, and the new file would never be copied.
   - After the copy, check that the file `Attachments/<name>` exists. When it does not, the copy failed: tell the owner with key `report_attachment_copy_failed` (`{what}`: the file's path, `{reason}`: what the shell printed or that the file is missing), and leave the original path in `## 1. [Files]`, since no copy stands for it.
   - `## 1. [Files]` names the copy as `Attachments/<name>`, not the original path.
   - A file that is not an attachment stays a path in `## 1. [Files]`, and nothing is copied.
   - A picture the owner pasted into the chat has no path to copy. Describe it in words under `## 2. [Description]`, and report it using key `report_attachment_not_saved` with placeholder `{what}`.
8a. **Direction and dependencies.** Run `<core root>/scripts/directions.sh dir <project root>`. It prints the directions folder, or nothing when directions are off (no `Directions:` line in the project config, or the folder does not exist). Only the question and the `[DIRECTION]` line depend on that output; `[DEPENDS]` does not, and is written whenever the user named dependencies, directions on or off. The lines of this step go right after `[NEED_REVIEW]`, `[DIRECTION]` first and `[DEPENDS]` after it, and the override lines of step 9 follow them.
   - `[DIRECTION]`: on nothing printed, skip the question and write no `[DIRECTION]` line. When the folder holds no direction besides `README.md`, skip the question and write `[DIRECTION] = [none]`. Otherwise the question is **not asked when the user named the direction** — their words name a file of the folder, or say the task belongs to none: use that and do not ask. Else ask the user via the structured question mechanism using key `auq_direction_question` with placeholder `{directions}` (the folder's file names without `.md`, `README.md` excluded: it is the folder's index, never a direction). The options are those names, then `auq_direction_none`. When the folder holds more directions than the mechanism offers options, the user picks one through the free-text "Other" answer. Write `[DIRECTION] = [<name>|none]` via Edit; `none` when the user chose `auq_direction_none`. The template's commented `[DIRECTION]` hint stays as documentation.
   - `[DEPENDS] = [<slug>, <slug>/<step>[/<step>…]]`: written only from the user's words — the tasks or epic steps they named as having to be `DONE` first, as slugs, never as short numbers. Never ask for it and never infer it from the description. With no such words the line is not written.
9. **Optional override lines** — append via Edit immediately after the `[NEED_REVIEW]` line, and after the `[DIRECTION]` and `[DEPENDS]` lines of step 8a when it wrote any, one per line, only where the user explicitly asked for something other than the project default. Each one overrides the field of the same name in the project config. Otherwise leave the template as is (the commented-out lines stay as documentation).
   - `[WORKFLOW_MODE] = [<manual|auto>]`.
   - `[DRIVE_APP] = [<auto|off>]` — write `off` when the user says the UI check of this particular task has to be done by hand.
   - `[DRIVER] = [<plugin>|auto|—]` — write it only when this
     one task must be driven by a different driver than the project's, by the platform's default, or
     by none. Do not ask about it: the project default is right for nearly every task, and a field
     the user has to decline is a field that costs more than it saves.
   - `[DEVICE] = [<device>]` — write it only when the user names the device this task must build, test and drive on; the words as said.
   - `[MANUAL_CHECKS] = [<auto|always>]` — write `always` when the user wants a hand-run test script out of this task whether or not the agent drove the app itself.
   - `[MANUAL_CHECKS_CHECK] = [<on|off>]` — write `off` when the user does not want this task's `ManualChecks.md` walked by a fresh agent before it is handed over. Never written for `REVIEW` or `RESEARCH`, which write no hand-run script.
   - `[MANUAL_CHECKS_STYLE] = [<brief|full>]` — write `full` when a separate tester, not the developer, will walk this task's `ManualChecks.md`; `brief` when the developer or another developer will. Never written for `REVIEW` or `RESEARCH`, which write no hand-run script.
   - `[MANUAL_CHECKS_PASS] = [<per-step|end>]` — write `end` when the person walking this epic's manual checks wants one pass over every step's cases at the end of the epic, not one per step. Only for `EPIC` and the steps of an epic; never written for `REVIEW` or `RESEARCH`.
   - `[EVIDENCE_CLEANUP] = [<done|keep>]` — write `keep` only when the owner asks to keep the logs and screenshots the stages leave in the task folder after Done; otherwise leave it out, the project's value or `done` applies.
   - `[EVIDENCE_COMMIT] = [<all|text|none>]` — write it only when the owner asks, for this task, to keep screenshots (`text`) or all evidence (`none`) out of git; otherwise leave it out, the project's value or `all` applies.
   - `[TASK_SIZE] = [git: <MB>, disk: <MB>]` — overrides the project's key by key; write it only when the owner names another limit for this task; otherwise leave it out.
   - `[REPORT] = [<auto|on|off>]` — write it only when the user asks for a result report (`on`) or says the task needs none (`off`); otherwise leave it out and let the Plan stage decide. Never written for `REVIEW`.
   - `[PHASE_VERIFICATION] = [<proportional|full>]` — write `full` when the user wants every phase of this task to run the full regression — a change risky enough that a wrong rung would cost more than the builds. Never written for `REVIEW` or `RESEARCH`, which have no phases to check.
   - `[WALKTHROUGH] = [<brief|deep|off>]` — write `off` to suppress `Walkthrough.md` for this task, `brief` when its readers already know the area and a section per commit would be ceremony, or `deep` to force the file onto a `lite` run, which is the one thing the default cannot do for itself (`conventions/task-scale.md`). Never written for `REVIEW` or `RESEARCH`, where the profile has nothing to write it from.
   - `[WALKTHROUGH_WHEN] = [<stage|done>]` — write `stage` when the user wants `Walkthrough.md` at the end of the implementing stage, readable before Validation and Review; `done`, the default, writes it once at Done. Never written for `REVIEW` or `RESEARCH`, where the profile writes no walkthrough.
   - `[WALKTHROUGH_CHECK] = [<auto|on|once|gist|off>]` — write `off` when the user does not want this task's `Walkthrough.md` read back by a fresh agent, `once` for one read and one revision, `gist` for one read and one revision of the top of the file only (`## What changed` and `## Summary`), or `on` for up to two rounds; `auto`, the default, is `once` at `deep` and `off` at `brief`. Never written for `REVIEW` or `RESEARCH`, where the profile writes no walkthrough.
   - `[PLAN_CHECK] = [<auto|on|off>]` — write `off` only when the user does not want this task's `Plan.md` read back by a fresh agent, or `on` to have a `lite` task's read back too; `auto`, the default, reads it back at `full` only. Never written for `QUICK`, `RESEARCH` or `REVIEW`, whose `Plan.md` is never read back.
   - `[DONE_CHECK] = [<auto|on|off>]` — the same for this task's `Done.md`. Never written for `REVIEW`.
   - `[SECURITY] = [<auto|on|off>]` — write `on` when the user wants the security lens on this task whatever it touches, `off` when they said it needs none; otherwise leave it out and let the triage decide. Never written for `REVIEW`, `RESEARCH` or `TEST`, which run no lens.
   - `[SCALE] = [<lite|full>]` — write it only when the user sized the task themselves. `full` also switches off the raise a stage could otherwise perform, so writing it on a guess costs the task its cheap path; `lite` does not switch the raise off, since a declared-small task stays a hypothesis until something measures its perimeter.
   - `[MODELS] = [<key>: <value>, …]` — overrides the project's key by key; write it only when the user chose a model for this task, such as `architect: opus` for a hard design or `developer: sonnet` for a sweep of mechanical phases. Values are the runtime's models, `session`, or `fast`, the project's cheap model, which its `[MODEL_TIERS]` names for each runtime. Keys are `light`, `walkthrough`, `done` and the eight roles the profiles dispatch; a key it does not name keeps the project's value, and an epic's keys reach every step that does not name them itself.
   - `[EFFORT] = [<key>: <value>, …]` — overrides the project's key by key; write it only when the user chose a reasoning level for this task. It takes effect only where the profile runs as a workflow script.
   - `[LONG_RUN] = [<key>: <minutes>, …]` — overrides the project's key by key; write it only when the user named a budget for this task's long commands, such as a full UI test run. Never written for `REVIEW` or `RESEARCH`.
   - `[DOCS] = [<on|off>]` — write `off` only when the user said this task
     changes strings, flags or tooling and raises no documentation question at all. The field is
     a blanket lever: it silences every component for the whole task, and it stays visible in
     `Task.md` at Review.

   One more line goes in the same place and is **not** an override, because the config has no such
   field: `[DOCS_NEW] = [<name>, …]` names the components this task **creates**.
   Write it when the user named a new subsystem; this is the one thing routing
   cannot derive, since a subsystem being born has no `covers` to match against. Declaring is
   not creating: the registry entry and the first file appear at the phase that first answers
   Applicable, when the rule is already in the code.

   Never write which **existing** components the task affects. The author does not know yet —
   the steps that turn out to carry the work are usually raised by findings during it rather than
   foreseen in the plan — and a guess written here is a hand-maintained path list that rots. What
   is affected is computed from the actual diff, at Plan and at the end of each phase.

   One more line of that kind, for `RESEARCH` only: `[RESEARCH_EXPERIMENT] = [on]`, the owner's
   permission for the Research stage to answer by an experiment on a branch that is never merged
   (`skills/workflow-research/SKILL.md` § 2c). Write it only when the user explicitly asked for the
   answer to come from running something — the intent of locale key
   `research_experiment_keywords`, matched across languages as in step 4 — and never on a guess:
   it permits changing code. Never write `off`; an absent line already is.

10. **Verify structural anchors are intact.** Read the just-written `Task.md`. Check that **every** one of the following literal strings is present (case-sensitive, byte-for-byte):
    - `**Date:**`
    - `[TASK_TYPE] = `
    - `[NEED_TEST] = `
    - `[NEED_REVIEW] = `
    - `## 1. [Files]`
    - `## 2. [Description]`
    - `## 3. [Task]`
    - `## 4. [Stack]`
    - `## 5. [Logs]`
    - `## 6. [StackTrace]`

    For step tasks also verify `[STATUS] = `, `### Expected behaviour`, `### Questions for Research` and `### Acceptance`. The last three anchors above — `## 4. [Stack]`, `## 5. [Logs]`, `## 6. [StackTrace]` — are not in the step template and are not checked for a step: it has `## 4. [Stack]` only when step 8 of the step process added it.

    If ANY anchor is missing — that means the model translated / adapted / localized the template against instruction. Fix it via Edit:
    - Find whatever non-canonical variant is present in `Task.md` for the missing anchor.
    - Edit it back to the canonical English literal listed above (e.g. whatever stands in place of `**Date:**` becomes `**Date:**`; whatever stands in place of `## 1. [Files]` becomes `## 1. [Files]`; and so on for every missing anchor).
    - Re-verify after each Edit. Only proceed once all anchors are present in the canonical form.

    This is a defensive net for cases where the byte-for-byte copy step did not survive the model's attempt to "help" by localizing labels. The toolkit cannot run on a `Task.md` whose anchors have been translated, so this verification step is mandatory.
11. **Regenerate the directions.** Run `<core root>/scripts/directions.sh generate <project root>` (once the anchors are verified, the new `Task.md` being on disk). It is silent when directions are off. It prints `regenerated <path>` or `refused <path>: <reason>` per direction file, and exits 1 only when a file is refused. Exit 2 is one `refused: <reason>` line and nothing rewritten: no task found while a table lists tasks, or a core older than the installed one. Report the regenerated files using key `report_directions_regenerated` with placeholder `{files}`, the refused ones using key `report_directions_refused` with placeholder `{files}`, and the reason of an exit 2 — the text after `refused: ` — using key `report_directions_run_refused` with placeholder `{reason}`. A refusal does not undo the creation of the task.
12. **Report** the created folder path to the user. Do not start the workflow.

## Process — step task (sub-task of an epic)

0. **The task root.** As step 0 of the root-task process: `<core root>/scripts/resolve-settings.sh tasks-root`, stop on exit 2 with its message; `<tasks_root>` is the printed folder.
1. **Identify the parent** — by number ("for 052"), slug ("for checkout-redesign"), or current conversation context. Ambiguous → ask the user via the structured question mechanism using key `ambiguous_parent_question` with placeholder `{candidates}` (the matching folder names).
2. **Find the parent folder**: `052-*` in any STATUS folder (explicit per-status `ls <tasks_root>/<STATUS>/`; a recursive glob may not follow a symlinked `<tasks_root>` or a link under it).
3. **Choose the step name**:
   - Numeric: find the max existing `N.step` in the parent (including sibling steps in nested epics), increment by 1 → `<N+1>.step`.
   - Named: the user said "step address-form" → `address-form.step`.
4. **Decide `{{TASK_TYPE}}`, `{{NEED_TEST}}`, `{{NEED_REVIEW}}`** — same rules as the root-task process steps 4–5, QUICK included: only the user's own word types a step QUICK, never an epic's architect.
5. **Decide `{{STATUS}}`** — default `PENDING`. Any other starting status requires an explicit user statement.
6. **Locate the template**:
   `<core root>/templates/task-md/task-step.md`, the core root found as `conventions/agent-tooling.md` → Plugin Roots And Templates says — never a version folder of the plugin cache found by listing.
7. **Read the template, substitute placeholders, write the result** to `parent/<name>.step/Task.md` — exactly the same Read+substitute+Write pass as for root tasks, plus the `{{STATUS}}` placeholder. Touch ONLY `{{...}}` tokens.
8. **Fill section bodies** via the file-edit mechanism, like for root tasks. Step tasks do NOT have their own STATUS-subfolder — they inherit their parent's folder. Apply the `task-documents` skill, its section on a step's `Task.md`: what the step delivers goes directly under `## 3. [Task]`, above the anchors; the expected behaviour, the questions for Research and the acceptance go under their three anchors, and an anchor that does not apply carries `— <reason>`. Copy the owner's files by the **Attachments.** paragraph of the root-task process step 8, into the step's own folder, `<step folder>/Attachments/<name>`. Fill the template's own headings in place — never append a second copy of a heading. A step whose stack differs from the epic's gets `## 4. [Stack]` at the end of the file with only the axes that differ; a step that inherits the epic's has no such section.
9. **Dependencies.** The direction is **not asked for a step**: a step belongs to its epic's direction and has no `[DIRECTION]` line. Write `[DEPENDS] = [<slug>, <slug>/<step>[/<step>…]]` via Edit immediately after the `[STATUS]` line only from the user's words, in the way step 8a of the root-task process does; with no such words the line is not written.
10. **Verify structural anchors** exactly as step 10 of the root-task process does, including its line for step tasks.
11. **Regenerate the directions** exactly as step 11 of the root-task process does (`<core root>/scripts/directions.sh generate <project root>`, reported with `report_directions_regenerated`, `report_directions_refused` and `report_directions_run_refused`; a refusal does not undo the step's creation), then **report** the created path.

## Rules

- Do NOT research the codebase (no file reads, no grep, no glob beyond folder discovery and the template Read). Copying an owner's file into `Attachments/` is not research: the copy never reads the file.
- Do NOT add information that isn't in the user's request. Step 8a is the one exception to the no-reading rule above: the `directions.sh dir` call and the listing of the directions folder. The direction it asks for is the user's answer, not added information.
- Do NOT propose architecture or a plan — that is the job of later workflow stages.
- Sections Logs / StackTrace / Stack are created only if the user's request contains that data.
- For steps, `[STATUS] = [PENDING]` by default; any other starting status requires an explicit user statement.
- The language of the formalized prose follows the user's natural language (Russian in → Russian out; English in → English out). Structural anchors come from the template file and are NOT modified by this skill — Read+Write copy guarantees they reach disk byte-for-byte.
