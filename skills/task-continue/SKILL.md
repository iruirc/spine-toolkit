---
name: task-continue
description: "The explicit /spine-toolkit:task-continue entry into the orchestrator, for when the user types the command itself; a request in plain words goes to spine-toolkit:orchestrator. Continues a task from the last stop point / Продолжить задачу с точки последней остановки"
---

# Task Continue

Activate `spine-toolkit:orchestrator` with action=continue, and pass on what the arguments resolve to. This skill does none of the task's work itself.

Arguments: `<id>`

- First token — task_id (required)

If task_id is missing — print the orchestrator's `error_no_task_id` localized string and stop: do not look for a task to run.

The orchestrator reads `Plan.md` (if present), determines the first incomplete phase or stage (via checkboxes / progress table), and resumes from there.
