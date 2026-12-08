---
description: "Show task progress (or all ACTIVE) / Показать прогресс задачи (или всех ACTIVE)"
argument-hint: [id]
---

Activate `spine-toolkit:task-status`.

$ARGUMENTS parsing:
- Non-empty — show progress for a specific task (task_id = $ARGUMENTS)
- Empty — show a compact table of all tasks in `<tasks_root>/ACTIVE/` (`<tasks_root>` is the task root)
