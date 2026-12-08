---
name: direction-assign
description: |
  Binds open tasks to a direction: shows the tasks that belong to no direction, takes the owner's selection, and writes `[DIRECTION]` into their Task.md through the script. Can also move tasks over from other directions. Writes nothing before the owner confirms the summary.
  Use when (en): "assign tasks to a direction", "bind tasks to a direction", "put tasks into a direction", "direction-assign"
  Use when (ru): "привяжи задачи к направлению", "отнеси задачи к направлению", "раздай задачи по направлениям", "direction-assign"
---

# Direction Assign

Writes `[DIRECTION] = [<name>]` into the `Task.md` of the open root tasks the owner selects. The mechanics live in `<core root>/scripts/directions.sh`; this skill holds the dialogue. The format and the doctrine are `conventions/directions.md`.

Invoked as `/direction-assign [<name>]`, or by `spine-toolkit:direction-new` with `{name, from_new: true}`.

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

`<core root>` is the root of the toolkit that this skill belongs to, the folder that holds `scripts/` and `templates/`; resolve it the way `task-new` resolves `<core-root>`. Every call below is `<core root>/scripts/directions.sh <subcommand> <project root> …`.

Exit codes: 0 success or a no-op, 1 a refusal or a finding, 2 usage. A refusal is one line `refused: <reason>` and nothing was written. Read the output, not the exit code alone: `assign` prints its `assigned` lines and then runs `generate`, so exit 1 can follow a successful write. An `assigned` line means the write happened. A line `refused <file>: <reason>` from `generate` is a direction file without its marker pair: report it as such, with key `report_directions_refused` with placeholder `{files}`, and do not take it for a failed assignment.

**Options.** The options of every structured question are the labels of the question's options key in `<lang>`: `<key>_options`, the question's key with `_options` after it, its labels separated by ` | `. Offer them in that order, never the English words this file uses for them. Below, an option is named by its position and meaning, such as "the first option (yes)", and the user's choice is matched by position. `auq_direction_pick` has no options key: its options are the file names of the folder.

## Process

0. **The task root.** Run `<core root>/scripts/resolve-settings.sh tasks-root` from the project root. Exit 2 means there is no project config or the task root is refused: a `Tasks:` or `Work:` line, or a declared `Work` link that is not in place. Print its message and stop. Otherwise the printed folder is `<tasks_root>`, the task root (`conventions/task-settings.md`).
1. **Which direction.**
   - Called by `direction-new` (`from_new: true`): the name is given and its file was just created; skip the rest of this step.
   - `<core root>/scripts/directions.sh dir <project root>` prints nothing: directions are off. Say so with key `error_directions_off` and stop.
   - The folder holds no file besides `README.md` (the folder's index, never a direction): say so with key `error_no_directions` and stop.
   - No name given: ask via the structured question mechanism using key `auq_direction_pick` with placeholder `{directions}`, the file names of the folder without `.md`, `README.md` excluded; the options are those names. When the folder holds more directions than the mechanism offers options, the user picks one through the free-text "Other" answer. A name given that has no file in the folder: ask the same question.
2. **Now or later.** Only when called by `direction-new`: ask via the structured question mechanism using key `auq_assign_now` with placeholder `{name}`; its options, `auq_assign_now_options`, are the first (yes) and the second (later). The second option (later) → return the report with key `report_later` with placeholder `{name}` and stop. Called directly: go to step 3.
3. **List A, the tasks with no direction.** Run `<core root>/scripts/directions.sh tasks <project root>`. Each line is `<slug>`, a tab, `<STATUS>`, a tab, `<direction>` or `—`. Number the lines whose direction is `—` from 1 in the order printed and show them as a table, using key `list_a_prompt` with placeholders `{name}` and `{rows}`, one `| <n> | <slug> | <STATUS> |` row per task. The answer is typed text: numbers and ranges (`1-5, 8, 12`), `all` or `none`, or their words in the other supported language (the ones the Russian prompt names), whatever the project's language is. List A empty → skip this step.
   - A number outside the list, a reversed range or an answer that is not one of these forms → ask the same question again, with key `error_bad_selection` with placeholder `{problem}`, the offending part of the answer as the user wrote it, shown before the question.
   - The tasks of list A that were not selected are the rest. When the rest is not empty, ask via the structured question mechanism using key `auq_rest` with placeholder `{n}`; its options, `auq_rest_options`, are the first (none) and the second (leave for later). The first option (none) → the rest is bound to no direction, `[DIRECTION] = [none]`. The second option (leave for later) → the rest is left untouched and stays in the `no-direction` findings of `check`.
4. **List B, tasks of other directions.** From the same `tasks` output, the tasks whose direction is neither `—` nor `<name>`, tasks in `none` included. List B empty → skip this step. Otherwise ask via the structured question mechanism using key `auq_move_from_others` with placeholder `{name}`; its options, `auq_move_from_others_options`, are the first (no) and the second (yes). The second option (yes) → number list B from 1 and show it with key `list_b_prompt` with placeholders `{name}` and `{rows}`, one `| <n> | <slug> | <STATUS> | <direction> |` row per task; the answer is numbers and ranges or `none`, checked as in step 3, a bad one re-asked with key `error_bad_selection`. The tasks of list B stay where they are unless selected.
5. **Summary and confirmation.** Show one line with key `summary`, placeholders `{name}` the direction, `{n}` the count of tasks going into it, moved ones included, `{moved}` the count of those moved from another direction, `{none}` the count going to `none`, `{later}` the count left for later. Nothing selected at all (`{n}` and `{none}` both 0) → stop after the line, nothing to write. Otherwise ask via the structured question mechanism using key `auq_confirm`; its options, `auq_confirm_options`, are the first (write), the second (correct) and the third (cancel). The second option (correct) → back to step 3 with the lists as they were. The third option (cancel) → stop, nothing is written. Nothing is written before the first option (write).
6. **Write.** Run `<core root>/scripts/directions.sh assign <project root> <name> <slug>…` with the slugs going into `<name>`, then `<core root>/scripts/directions.sh assign <project root> none <slug>…` with the slugs going to `none`. Each `assign` call is skipped when its slug list is empty, the `<name>` call as well as the `none` call: a call without slugs is a usage error, exit 2. Both lists empty is not reached, step 5 stops first. A `refused:` line from either → run no further call. The refusing call wrote nothing, but when the `<name>` call succeeded before a refused `none` call, its `assigned` lines and files were written: report them as in step 7 (the `assigned` lines, the `stage-foreign` lines, the changed files by repository), and then the refusal with key `report_refused_after_write` with placeholder `{reason}`. When nothing was written before the refusal, report it with key `report_refused` with placeholder `{reason}` and stop.
7. **Report.**
   - The `assigned <slug>: <old|—> → <new>` lines, as printed, with key `report_assigned` with placeholder `{lines}`.
   - The refused files of `generate`, if any (see Script).
   - The lines of `assign` that name `stage-foreign`: the slug of a moved task is still listed in the `Tasks:` of a stage of its old direction. This skill does not edit stages; the owner removes those slugs by hand. Report them with key `report_stage_leftovers` with placeholder `{findings}`.
   - One line about order, with key `report_depends_hint`: the order of work is set by a `[DEPENDS] = [<slug>, …]` line in the `Task.md` of the waiting task, and `directions.sh generate` follows an edit of it. Never asked for here.
   - The files changed, with key `report_files_changed` with placeholder `{files}`, grouped by repository: each assigned task's `Task.md`, found as `<tasks_root>/<STATUS>/<slug>/Task.md` with the status from the `tasks` output, and each direction file named by a `regenerated` line, the `<repo>` of each being the `git rev-parse --show-toplevel` of its folder, `none` outside a git repository. Called by `direction-new`, do not print this one: hand the list back to it with the rest of the report.

## Rules

- This skill never commits. It reports the changed files by repository and leaves the commit to the owner.
- Writes nothing before the owner chose the first option (write) of `auq_confirm`.
- Never edits `Task.md` by hand: every write is `directions.sh assign`.
- Never adds a slug to, or removes one from, the `Tasks:` of a stage; a stage leftover is reported, never fixed.
- Never asks for `[DEPENDS]` and never infers it; the one line about it is a hint.
- The script is called as `<core root>/scripts/directions.sh`, never through a plugin-cache path.
