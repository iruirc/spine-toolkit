---
name: task-status
description: |
  Show task progress: current stage, phase, checkboxes, resume point. Read-only.
  Use when (en): "task status N", "where did we stop in N", "what's done in N", "show progress N", "/task-status N", "status of active tasks", "what's in progress"
  Use when (ru): "статус задачи N", "где остановились в N", "что готово в N", "покажи прогресс N", "/task-status N", "статус активных задач", "что в работе"
---

# Task Status

Read-only overview of task progress in the task root. Shows the current stage, phase progress from `Plan.md`, the resume point, and a list of existing artifacts. Without `task_id` — a compact summary of every task in `<tasks_root>/ACTIVE/`.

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

Bilingual triggers are listed in the frontmatter `description:`. The skill is invoked either via the `/task-status` slash command or directly by NL phrases that match those triggers.

## Input

| Field | Type | Description |
|---|---|---|
| `task_id` | string, optional | Task number or slug (e.g. `026`, `001-profile-screen`). If absent — produce a summary across every `<tasks_root>/ACTIVE/*/`. |

## Algorithm

```
0. Run `<core root>/scripts/resolve-settings.sh tasks-root` from the project root (`<core root>` is the toolkit
   root this skill belongs to, resolved the way `task-new` resolves it). Exit 2 → there is no project config or the
   task root is refused: a `Tasks:` or `Work:` line, or a declared `Work` link that is not in place. Print its
   message and stop. Otherwise the printed folder is `<tasks_root>`, the task root (`conventions/task-settings.md`);
   every `<tasks_root>` below is that folder.
   Then run `<core root>/scripts/resolve-settings.sh tasks-layout` from the project root. It prints `legacy` when
   the root is the old layout, `Tasks` in the project root with neither a `Tasks:` nor a `Work:` line → print one
   line using key `warn_legacy_tasks_layout` above the output. Any other answer, or an exit 2, adds nothing.

1. If task_id is provided:
   a. Locate <tasks_root>/<STATUS>/<task_id>-*/ (scan every STATUS folder + <tasks_root>/<task_id>-*).
      ↓ if the folder is not found → render the error using key `error_task_not_found` with placeholder {task_id}.
   b. Read Task.md → [TASK_TYPE], [WORKFLOW_MODE] (if present), [NEED_TEST], [NEED_REVIEW], [STATUS] (for steps).
   c. If Done.md exists, and the folder lies in `<tasks_root>/DONE/` or `bash "<core root>/scripts/restart-task.sh" reopened <task dir>` does not print `true` (a changed
      decision sent the task back to Plan; its card is the one of step d. An epic's step is judged by its own `Done.md` and that mark alone: lying inside an epic in `DONE/` does not complete it) → the task is complete; render the card using key `card_done_template` with placeholders {task_id}, {profile}, {mode}, {date}, {artifacts}.
      Then run `bash "<core root>/scripts/lint-walkthrough.sh" --stale <task dir>`. Exit 1 → a record of the task was committed after its
      Walkthrough.md: render one line under the card using key `warn_walkthrough_stale` with {path}, the task folder, and {files}, the
      records its lines name, comma-separated. Exit 0 or 2 → nothing.
   d. If Plan.md exists → parse:
      - The phase progress table (status icons: `conventions/status-icons.md`).
      - Count: completed ✅ / in progress 🔵 / pending ⚪ / other.
      - Resume point: the first 🔵 phase, otherwise the first ⚪.
      - Inside the phase, find the first unticked checkbox `- [ ]` and extract its label (text after the checkbox) for the Resume field,
        passing over an item of a `Review fixes <n>` section with a line that starts with `→` or `⏭️` under it: it is already decided.
      - If the progress table is missing or unparseable → see Edge cases.
      Render the card using key `card_active_template` with placeholders {task_id}, {profile}, {mode}, {done}, {total}, {in_progress}, {pending}, {stage}, {phase}, {resume}, {artifacts}.
   e. If only Research.md exists (no Plan.md) → the Plan stage has not yet run;
      Resume = value from key `resume_plan_stage`.
   f. If neither Research.md nor Plan.md exists → the Research stage has not yet run;
      Resume = value from key `resume_first_stage_research`.

2. If task_id is not provided:
   a. List every <tasks_root>/ACTIVE/*/.
      ↓ if empty → render the error using key `error_no_active_tasks`.
   b. For each folder, run steps 1.b–1.f and collect rows for the table.
   c. Render the compact table:
      - Heading using key `table_header_active`.
      - Column header line using key `table_header_columns`.
      - One row per task.
```

The progress icons are those of `conventions/status-icons.md`, as in the orchestrator's State Detection.

## Output templates

User-facing card and table layouts are defined as locale keys (see `locales/<lang>.md`):

- `card_active_template` — single task with `Plan.md` present.
- `card_todo_template` — single task with only `Task.md` present (just created).
- `card_done_template` — single task with `Done.md` present.
- `table_header_active` + `table_header_columns` — compact table for the all-ACTIVE summary.

## Edge cases

- `Task.md` without `[TASK_TYPE]` → render the error using key `error_profile_undefined`.
- `Plan.md` without a progress table or with a corrupted one → render Progress as `error_plan_unparseable`; Resume = `resume_dash`.
- Task folder not found → render the error using key `error_task_not_found` with placeholder `{task_id}`.
- `<tasks_root>/ACTIVE/` is empty → render the error using key `error_no_active_tasks`.
- Step task (`<id>.step` inside an epic) → search by the full path `<tasks_root>/**/<parent>-*/.../<id>.step/`; in the status row also display the step's `[STATUS]` (PENDING / IN_PROGRESS / DONE / DEFERRED / BLOCKED / SKIPPED).
- Multiple tasks match `task_id` (should not happen in practice) → list the matching paths and ask the user to disambiguate.

## What this skill does NOT do

- Does NOT modify files — only reads `Task.md` / `Plan.md` / `Done.md` / `Research.md`.
- Does NOT start workflows and does not call workflow-* or orchestrator — informational only.
- Does NOT resolve stack / mode (that is the orchestrator's job); shows only what is physically recorded in the task files and/or the project config.
- Does NOT create backups and does not touch `_archive/`.
