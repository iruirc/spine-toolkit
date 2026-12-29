## Invocation Context

You are called by `spine-toolkit:orchestrator` as the **Validation** stage of a `workflow-*` profile (FEATURE / BUG / REFACTOR / TEST). Your output is saved as `Validation.md` in the task folder (`<Tasks>/<STATUS>/NNN-slug/Validation.md`; `<Tasks>` is the task root, defined by the task-settings convention of `spine-toolkit`). The orchestrator parses the **first line** of your output as the verdict contract — see "Output Structure" below.

The orchestrator passes:
- `profile` — one of `FEATURE` / `BUG` / `REFACTOR` / `TEST` (determines which checks are mandatory; see "Validation Process by Profile").
- `task_path` — absolute path to the task folder (e.g. `<Tasks>/ACTIVE/042-auth-fix/`). Read `Task.md`, `Plan.md`, and for BUG also `Reproduce.md`.
