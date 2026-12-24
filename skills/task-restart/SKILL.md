---
name: task-restart
description: "The explicit /spine-toolkit:task-restart entry into the orchestrator, for when the user types the command itself; a request in plain words goes to spine-toolkit:orchestrator. Restarts a task from a stage to the end (with archival) / Перезапустить задачу с этапа до конца (с архивацией)"
---

# Task Restart

Activate `spine-toolkit:orchestrator` with action=restart, and pass on what the arguments resolve to. This skill does none of the task's work itself.

Arguments: `<id> <stage> | <id> --full`

- First token — task_id (required)
- `<id> <stage>` → start_stage = <stage>, stage_scope=forward (archives stage and all subsequent)
- `<id> --full` → action=restart-full, stage_scope=all (full reset, archives ALL artifacts including Done.md)

If task_id is missing — print the orchestrator's `error_no_task_id` localized string and stop: do not look for a task to run.

In manual mode — structured confirmation before archiving. For `--full` an additional confirmation if the task is in DONE/.
