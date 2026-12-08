---
description: "Create a new task in the task root with a filled-in Task.md / Создать новую задачу в корне задач с заполненным Task.md"
argument-hint: <task description> [in STATUS]
---

Activate skill `spine-toolkit:task-new` with arguments: $ARGUMENTS

The skill creates a numbered task folder under `<tasks_root>/<STATUS>/` (default `TODO`; `<tasks_root>` is the task root, `conventions/task-settings.md`) and fills in `Task.md` based on the user's description.
