---
name: task-restart
description: "The explicit /spine-toolkit:task-restart entry into the orchestrator, for when the user types the command itself; a request in plain words goes to spine-toolkit:orchestrator. Restarts a task from a stage to the end (with archival) / Перезапустить задачу с этапа до конца (с архивацией)"
---

# Task Restart

Activate `spine-toolkit:orchestrator` with action=restart, and pass on what the arguments resolve to. This skill does none of the task's work itself.

Arguments: `<id> <stage> | <id> --full`

- First token — task_id (required)
- `<id> <stage>` → start_stage = <stage>, stage_scope=forward (moves the documents of the stage and all subsequent ones into `_archive/`; from a stage that writes code, `Plan.md` is copied and its phases go back to waiting; the steps of an epic do not change)
- `<id> --full` → action=restart-full, stage_scope=all (full reset, moves the document of every stage, Done.md included)

If task_id is missing — print the orchestrator's `error_no_task_id` localized string and stop: do not look for a task to run.

The code and its commits stay.

In manual mode — one structured confirmation before archiving, for a task in DONE/ too.
