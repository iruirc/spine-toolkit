---
name: task-run
description: "The explicit /spine-toolkit:task-run entry into the orchestrator, for when the user types the command itself; a request in plain words goes to spine-toolkit:orchestrator. Runs a task from the first unfinished stage / Запустить задачу с первой незавершённой стадии"
---

# Task Run

Activate `spine-toolkit:orchestrator` with action=run, and pass on what the arguments resolve to. This skill does none of the task's work itself.

Arguments: `<id> [--from <stage>] [--to <stage>]`

- First token — task_id (required)
- `--from <stage>` → start_stage = <stage>
- `--to <stage>` → end_stage = <stage>

If task_id is missing — print the orchestrator's `error_no_task_id` localized string and stop: do not look for a task to run.

The orchestrator resolves profile, mode, and stack via its Resilient Input Contract. In manual mode it asks for confirmation before starting.
