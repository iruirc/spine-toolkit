---
name: task-redo
description: "The explicit /spine-toolkit:task-redo entry into the orchestrator, for when the user types the command itself; a request in plain words goes to spine-toolkit:orchestrator. Redoes a single stage or phase of a task / Переделать одну стадию или фазу задачи"
---

# Task Redo

Activate `spine-toolkit:orchestrator` with action=redo, stage_scope=single, and pass on what the arguments resolve to. This skill does none of the task's work itself.

Arguments: `<id> <stage|phase>`

- First token — task_id (required)
- Second token — stage (e.g., `Plan`) or phase (e.g., `2.3`)

If task_id is missing — print the orchestrator's `error_no_task_id` localized string and stop: do not look for a task to run.

The orchestrator archives the indicated stage's/phase's artifact under `_archive/` and re-runs only that stage/phase. Subsequent stages are not touched.

In manual mode — structured confirmation before archiving.
