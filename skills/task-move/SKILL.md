---
name: task-move
description: |
  Moves a root task between status folders (physical mv) or changes the [STATUS] field of a step task inside an epic.
  Use when (en): "move task to DONE", "move task to ACTIVE", "task 038 to DONE", "step 2 of epic 052 to DONE", "step address-form of task 052 to DEFERRED"
  Use when (ru): "перемести задачу в DONE", "move task to ACTIVE", "задачу 038 в DONE", "2.step задачи 052 в DONE", "шаг 1 эпика 052 в BLOCKED", "шаг address-form задачи 052 в DEFERRED"
---

# Task Move

Moves a root task between STATUS subdirectories of the task root, or changes the `[STATUS]` field of a step task (no physical move for steps).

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

Bilingual triggers are listed in the frontmatter `description:`. Both EN and RU phrasings activate the skill regardless of the project's active language.

Root task moves (physical) cover variants like: "move task to DONE/ACTIVE/TODO/BACKLOG/CHECK/RESEARCH/UNABLE_FIX", with the task identified by number, slug, or "this task" (current conversation context). Batch form is also accepted: "move 008, 011 to DONE".

Step status changes (field update) cover variants like: "step 2 of epic 052 to DONE", "step address-form of epic 052 to DEFERRED".

## Available Root Statuses (folders)

| Folder | Meaning |
|--------|---------|
| `TODO` | Planned, not started |
| `ACTIVE` | In progress |
| `DONE` | Completed |
| `RESEARCH` | Research / analysis phase, often epics |
| `BACKLOG` | Deferred, low priority |
| `CHECK` | Awaiting review/verification |
| `UNABLE_FIX` | Blocked / unfixable |
| the task root itself | Unclassified |

## Available Step Statuses (`[STATUS]` field)

`PENDING | IN_PROGRESS | DONE | DEFERRED | BLOCKED | SKIPPED`

## Process — root task

0. **The task root.** Run `<core root>/scripts/resolve-settings.sh tasks-root` from the project root. Exit 2 means there is no project config or the task root is refused: a `Tasks:` or `Work:` line, or a declared `Work` link that is not in place. Print its message and stop. Otherwise the printed folder is `<tasks_root>`, the task root (`conventions/task-settings.md`); every `<tasks_root>` below is that folder.
1. **Identify the task** by number, slug, or current context. Ambiguous → ask.
2. **Find the task folder** by searching `<tasks_root>/*/NNN-slug/` across every status subfolder (and `<tasks_root>/NNN-slug/` at root). If no match → render the error using key `error_task_not_found` with placeholder `{task_id}`.
3. **Identify the target status** from the user's message. Missing → ask. Unknown value → render the error using key `error_invalid_status` with placeholder `{status}`.
4. **Move**: `mv <tasks_root>/<source>/NNN-slug <tasks_root>/<target>/`.
   - If the target is "root" → `mv <tasks_root>/<source>/NNN-slug <tasks_root>/`.
5. **If the root task is an epic**, its nested `.step` folders move with it (they are inside the epic folder — no extra action needed).
6. **If the target is DONE and Plan.md still has unchecked phases**, warn the user but still move if the original request confirmed it.
7. **Report** the move using key `report_moved_root` with placeholders `{task_id}`, `{from}`, `{to}`.
8. **Regenerate the directions**, after the report, so the move is reported first. Run `<core root>/scripts/directions.sh generate <project root>` — the move changes which table a task stands in. It is silent when directions are off, prints `regenerated <path>` or `refused <path>: <reason>` per direction file, and exits 1 only when a file is refused. Exit 2 is one `refused: <reason>` line and nothing rewritten: no task found while a table lists tasks, or a core older than the installed one. Report the regenerated files using key `report_directions_regenerated` with placeholder `{files}`, the refused ones using key `report_directions_refused` with placeholder `{files}`, and the reason of an exit 2 — the text after `refused: ` — using key `report_directions_run_refused` with placeholder `{reason}`. A refusal does not undo the move. In a batch, run it once, after the last move and its report.

## Process — step

0. **The task root.** As step 0 of the root process: `<core root>/scripts/resolve-settings.sh tasks-root`, stop on exit 2 with its message; `<tasks_root>` is the printed folder.
1. **Locate the step folder** — find the parent epic first, then the `.step` inside it.
   Path example: `<tasks_root>/ACTIVE/052-checkout-redesign/2.step/`.
2. **Open the step's Task.md**.
3. **Update the `[STATUS]` line** to the new value. Preserve the rest of the file.
4. **Update the parent epic's Plan.md** — find the progress table row for this step, update the status cell and icon (see icon map).
5. **Report** the change using key `report_moved_step` with placeholders `{step_id}`, `{parent_id}`, `{from}`, `{to}`.
6. **Regenerate the directions** exactly as step 8 of the root process does, after the report: `<core root>/scripts/directions.sh generate <project root>`, reported with `report_directions_regenerated`, `report_directions_refused` and `report_directions_run_refused`; a refusal does not undo the status change.

### Icon Map for Plan.md progress table

The icons are those of `conventions/status-icons.md`.

| STATUS | Icon |
|--------|------|
| PENDING | ⚪ |
| IN_PROGRESS | 🔵 |
| DONE | ✅ |
| DEFERRED | ⏸️ |
| BLOCKED | ⛔ |
| SKIPPED | ⏭️ |

## Rules

- If the task is already at the target status — report and do nothing.
- Support both Russian and English status names — bilingual triggers in the frontmatter cover the natural-language matching; the `STATUS` value itself is always one of the literal English enum values listed above.
- Batch: when several tasks are mentioned in one command — move them all and report each result.
- For steps, never move the physical folder — steps live inside their parent epic.
- Never ask for confirmation before moving — just do it and report.
- Do NOT modify any file other than the step's `Task.md` and its parent's `Plan.md` (when a step status changes).
- The only other files this skill changes are the direction files `directions.sh generate` rewrites, inside their generated block.
