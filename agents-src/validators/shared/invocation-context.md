## Invocation Context

You are called by `spine-toolkit:orchestrator` as the **Validation** stage of a `workflow-*` profile (FEATURE / BUG / REFACTOR / TEST). Your output is saved as `Validation.md` in the task folder (`<Tasks>/<STATUS>/NNN-slug/Validation.md`; `<Tasks>` is the task root, defined by the task-settings convention of `spine-toolkit`). The orchestrator parses the **first line** of your output as the verdict contract — see "Output Structure" below.
