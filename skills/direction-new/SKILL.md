---
name: direction-new
description: |
  Creates a direction file in the project's directions folder, turning directions on first when the project has none, then offers to bind the open tasks to it through direction-assign. Writes only what the user said into the new file.
  Use when (en): "create a direction", "new direction", "start a direction", "turn directions on", "direction-new"
  Use when (ru): "создай направление", "новое направление", "заведи направление", "включи направления", "direction-new"
---

# Direction New

Creates `<Directions>/<name>.md` from the template, turns directions on first when they are off, puts the user's own words into the file, and hands the binding of tasks to `spine-toolkit:direction-assign`. The mechanics live in `<core root>/scripts/directions.sh`; this skill holds the dialogue. The format and the doctrine are `conventions/directions.md`.

Invoked as `/direction-new <name> [— description]`: the text after the name, past the dash, is the description.

## Language Resolution

Before producing any user-facing string:

1. Read the project config from the project root (core's `conventions/task-settings.md` → Project config).
2. Find the `[LANG]` field.
3. Take the field's value, lowercase and trim it. That is `<lang>`.
4. If `<lang>` is `en` or `ru`, use it. Otherwise default to `en`.
5. Read this skill's `locales/<lang>.md`. Look up keys by H2 header.
6. If a key is missing, fall back to the same key in `locales/en.md`. If still missing, that's a bug — fail loudly with key name.

Caching: resolve `<lang>` once per skill invocation; do not re-read the project config per string.

## Script

`<core root>` is the root of the toolkit that this skill belongs to, the folder that holds `scripts/` and `templates/`; resolve it the way `task-new` resolves `<core-root>`. Every call below is `<core root>/scripts/directions.sh <subcommand> <project root> …`, with the project root as the first argument after the subcommand.

Exit codes: 0 success or a no-op, 1 a refusal or a finding, 2 usage. A refusal is one line `refused: <reason>` and nothing was written. Read the output, not the exit code alone: `new` prints its own lines and then runs `generate`, so exit 1 can follow a successful write. A `created` line means the file exists.

**Options.** The options of every structured question are the labels of the question's options key in `<lang>`: `<key>_options`, the question's key with `_options` after it, its labels separated by ` | `. Offer them in that order, never the English words this file uses for them. Below, an option is named by its position and meaning, such as "the first option (yes)", and the user's choice is matched by position.

## Process

0. **The task root.** Run `<core root>/scripts/resolve-settings.sh tasks-root` from the project root. Exit 2 means there is no project config or the task root is refused: a `Tasks:` or `Work:` line, or a declared `Work` link that is not in place. Print its message and stop. Otherwise the printed folder is `<tasks_root>`, the task root (`conventions/task-settings.md`).
1. **Directions on or off.** Run `<core root>/scripts/directions.sh dir <project root>`. A printed folder means directions are on: go to step 2. Nothing printed means they are off: ask the user via the structured question mechanism using key `auq_enable_directions`; its options, `auq_enable_directions_options`, are the first (yes, in the default folder, shown by filling `{folder}` of the label with that folder) and the second (no); the default folder is `directions` beside the task root, with no link (`<Work>/directions`, `/Work/directions` in a new project), or `/Directions` where the task root is the project's `Tasks`, as `directions.sh enable` decides, and the user gives a path of their own through the free-text "Other" answer.
   - The first option (yes) → run `<core root>/scripts/directions.sh enable <project root>`; with a path from "Other", `<core root>/scripts/directions.sh enable <project root> <path>`. Keep its `created`, `linked` and `wrote` lines for the report. A `refused:` line → report it with key `report_refused` with placeholder `{reason}` and stop.
   - The second option (no) → stop; nothing was changed.
2. **The name.** The name is the word the user wrote right after the command. Without one, ask in plain text with key `ask_direction_name` and wait for the answer. Run `<core root>/scripts/directions.sh new <project root> <name>`. A `refused:` line → report it with key `report_refused` with placeholder `{reason}` and stop. Otherwise the `created <path> (repository <repo>)` line is the file; keep it for the report.
   - Exit 1 together with `refused <file>: <reason>` lines means `generate` found another direction file without its marker pair. The new file is written. Carry on, and report those files with key `report_directions_refused` with placeholder `{files}`.
3. **The user's words.** Put what the user said into the new file with the file-edit mechanism, one targeted edit each, and nothing beyond it:
   - A description → as prose under `## Goal`, below the template's comment.
   - A named stage → `### 1. <stage>`, then a line `Tasks: —` and a line `Exit:`, under `## Stages`, below the template's comment. Nothing is invented for the exit.
   - No description and no stage → the file stays as `new` wrote it.
   Never write a task slug into a `Tasks:` line of a stage.
4. **Bind the tasks.** Hand over to `spine-toolkit:direction-assign` with `{name: <name>, from_new: true}`. In this mode it does not ask which direction, asks first whether to bind the open tasks now, and gives its report back here instead of printing a closing one.
5. **Report.** In this order: the `created`, `linked` and `wrote` lines of `enable` and the `created` line of `new` as the script printed them; the report that `direction-assign` returned; then the files changed, with key `report_files_changed` with placeholder `{files}`, grouped by repository: the `<repo>` of each `created` and `linked` line, the files `direction-assign` returned, and the project config named by the `wrote` line, which lies in the project's own repository. A path outside any git repository is listed under `none`.

## Rules

- This skill never commits. It reports the changed files by repository and leaves the commit to the owner.
- Never writes into a file what the user did not say: no stage the user did not name, no goal the user did not give, no task in a `Tasks:` line.
- Never edits `Task.md` itself; that is `direction-assign`'s step, through the script.
- The script is called as `<core root>/scripts/directions.sh`, never through a plugin-cache path.
- A refusal changes nothing on disk. Do not retry it with a different name unless the user supplies one.
