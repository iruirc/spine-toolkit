# Directions

A **direction** is a line of work that spans several tasks: audio, subtitles, a migration. It has a
goal, stages, an order between tasks and findings that have no task yet. The toolkit follows one
task at a time; a direction is the layer above, written in one file.

The record is `<Directions>/<name>.md`. The key `- Directions: /<path>` in the project config's
`## Paths` names the folder, from the project root. Without the line, directions are off:
`task-new` does not ask, and `scripts/directions.sh` does nothing and exits 0. A configured folder
that does not exist is the same as no line. The scripts are `scripts/directions.sh` and
`scripts/lib/directions.py`; this file is the format they enforce.

## The rule: a status lives in the task's folder

The status of a task is its folder, `<tasks_root>/<STATUS>/<NNN-slug>/`, and for a step of an epic the
`[STATUS]` line of its `Task.md`. Nowhere else. A direction file never states a status: it names a
task by its slug, and the table of statuses is generated from the folders. A second place that
says `[x]` or `DONE` is a place that falls behind the first.

## What a task says

Two optional fields in the `Task.md` of a root task, after `[NEED_REVIEW]`:

```
[DIRECTION] = [audio]
[DEPENDS] = [182-ui-application-api/21, 182-ui-application-api/3d/01, 184-provider-config-trust]
```

- `[DIRECTION]` is the name of a direction file without `.md`, or `none`.
- `[DEPENDS]` is a comma-separated list of full task slugs, or `<epic slug>/<step>[/<step>…]`, where
  each `<step>` is the name of a step's folder without `.step`, a step of a step written with the
  names of its parents before it: `182-ui-application-api/3d/01`. A short number such as `503` is not a
  dependency: write the slug. Spaces and an empty item are ignored. A task with no dependencies has
  no line. What a task blocks is never written; it is computed.
- A step of an epic has no `[DIRECTION]`: it belongs to the direction of its epic. It may carry
  `[DEPENDS]`.
- `[DEPENDS]` holds directions on or off; at a task's first run the orchestrator reads it through
  `scripts/task-depends.sh` (Resolution Algorithm, step 1.6).

Both lines are commented out in `templates/task-md/task-root.md`, `[DEPENDS]` alone in
`templates/task-md/task-step.md`, like every optional field.

## Statuses

- A root task is **closed** in `DONE` and `UNABLE_FIX`, and **open** in `TODO`, `ACTIVE`, `BACKLOG`,
  `RESEARCH` and `CHECK`.
- A step is **closed** in `DONE` and `SKIPPED`, and **open** in `PENDING`, `IN_PROGRESS`,
  `DEFERRED` and `BLOCKED`.
- A dependency is met only by `DONE`. A dependency in `UNABLE_FIX` or `SKIPPED` does not meet it;
  for `UNABLE_FIX` the waiting task is blocked with the note `unable to fix`.
- A task is **ready** when it is `TODO`, or a step is `PENDING` in an open epic, and every
  dependency is met. `ACTIVE` and `BACKLOG` are never ready.

## The direction file

Headings are English anchors, as `## 1. [Files]` is in `Task.md`; the text under them is in the
project's language. `templates/directions/direction.md` is the skeleton.

```
> Status: LIVE
> Last reviewed with Tasks: 2026-01-15

# Audio

## Goal
## Stages
### 1. Session off the main thread
Tasks: 001-bug-audio-session
Exit: the fix is merged; checks 1-3 pass
## Tasks
<!-- spine:direction:begin -->
<!-- spine:direction:end -->
## Not filed
## Readiness
## Notes
## Journal
- 2026-01-15 — what was decided and why
```

| Part | Required | Written by |
|---|---|---|
| the header: `> Status:` (`LIVE`, `SNAPSHOT` or `ARCHIVE`) and `> Last reviewed with Tasks:` a date | yes | a person; `check` only looks for a `> Status:` line in the leading `>` block, and reads neither its value nor the date |
| `## Goal` — the aim, the scope, what is out of scope, the state on a date | yes | a person |
| `## Stages` — `### <N>. <name>`, then `Tasks:` (slugs, comma-separated), `Exit:` and an optional `Why:` | yes | a person |
| `## Tasks` — the block between the markers | yes | the generator |
| `## Not filed` — one line per finding that has no task | no | a person |
| `## Readiness` — the criteria of the direction, without checkboxes | no | a person |
| `## Notes` — free text | no | a person |
| `## Journal` — `- YYYY-MM-DD — …`; the closing of a task is not logged | yes | a person |

The stages live in the file, not in a task field: stages are reshuffled more often than tasks are.
A slug on a `Tasks:` line carries no status, so it cannot drift. Only slug-shaped items count on a
`Tasks:` line, and each is a full slug: a bare number such as `503` or `503/2` is not a task name and
`check` flags it as `unknown-task`, with the hint to write the full slug. A placeholder such as `—`,
`-`, `TBD` or `(not filed yet)` is allowed and stays silent. The condition of an `Exit:` line is
judged by a person; the generator only counts closed tasks.

`README.md` in the folder is the folder's index, not a direction. `generate` and `check` skip it and
`task-new` never offers it. An appendix of a direction lives in `<Directions>/<name>/`.

### Handwritten text carries no status mark

A task is named by its slug and nothing else says how it stands. In the handwritten part, outside
the markers, do not write `[x]` or `[ ]` next to a slug, and do not put a status word in a table row
that names a slug. The word "done" in prose is fine. Fenced code is never handwritten text for the
checks: a marker, a slug or a checkbox shown inside a fenced block is an example, and no check
reads it.

## The generated block

`directions.sh generate <project-root>` rewrites the block between `<!-- spine:direction:begin -->`
and `<!-- spine:direction:end -->`, each on a line of its own. It reads every task folder of
`<tasks_root>/<STATUS>/` once and rewrites the block of every direction file, since a dependency can stand
in another direction. A marker shown inside fenced code is not the pair.

```
| Stage | Task | Status | Waits for | Opened |
|---|---|---|---|---|
| 1 | 001-epic-audio-engine | ✅ DONE | — | 2026-01-02 |
| | ↳ 3 steps: 2 ✅ · 1 ⏭️ | | | |
| 2 | 002-epic-editor-audio | 🔵 ACTIVE | 001 ✓ | 2026-01-05 |
| | ↳ 002/01-model | ✅ DONE | — | — |
| |   ↳ 2 steps: 2 ✅ | | | |
| | ↳ 002/02-ui | 🔵 IN_PROGRESS | — | — |
| |   ↳ 002/02-ui/01-toolbar | ⚪ PENDING | — | — |
| | ↳ 002/03-export | ⛔ PENDING | 004 ✗ | — |
| 3 | 004-feature-record-state | ⚪ TODO | — | 2026-01-07 |
| — | 005-test-audio-device | ⚪ TODO | — | 2026-01-08 |

Ready: 002/02-ui/01-toolbar, 004-feature-record-state, 005-test-audio-device
Blocked: 002/03-export (004)
Stages: 1 done · 2 0/1 · 3 0/1
Legend: ✅ DONE · ⏭️ SKIPPED · 🔵 ACTIVE/IN_PROGRESS · ⚪ TODO/PENDING · ⛔ waits for an unmet dependency
```

- Rows go by stage number, then task number. A task of the direction outside every stage comes last
  with `—` in the Stage column. A task outside every stage is not a finding: the row shows it.
- The status cell is `<icon> <STATUS>`; the word stays. The icons are those of
  `conventions/status-icons.md`. A status that file does not know has no icon, and a step without a
  `[STATUS]` shows `—`. ⛔ also stands, in place of the status icon, for an open task or step that
  lands in `Blocked`.
  A closed task or step is never ⛔, whatever it waits for.
- A step of an epic is a row `↳ <epic number>/<step path>` under its epic, with the step's
  `[STATUS]`. A step's own steps follow it, one more indent in: two em spaces (U+2003) per level of
  depth beyond the first, which survive the parsing of a table cell and show as an indent in the raw
  file too. The Stage cell of a step row is empty.
- A closed node, a task in `DONE` or `UNABLE_FIX` or a step in `DONE` or `SKIPPED`, has no rows for
  its steps. One counter row stands in, one level in, with the count of its direct steps by status:
  `↳ 30 steps: 28 ✅ · 2 ⏭️`, `↳ 1 step: 1 ✅`, in the order DONE, SKIPPED, UNABLE_FIX, ACTIVE,
  IN_PROGRESS, TODO, PENDING, DEFERRED, BACKLOG, RESEARCH, CHECK, BLOCKED, then a status the table
  does not know as the word itself (`2 WEIRD`), sorted, and a step without a status last as `—`.
  Its other cells are empty. An open epic lists all its steps, closed ones too,
  and a closed step inside it folds the same way.
- `Waits for` shows each dependency by its short number (`182/21` for a step, `182/3d/01` for a step
  of a step) and `✓` when met, `✗` when not.
- `Ready` lists the ready tasks and steps. `Blocked` lists open ones with an unmet dependency, and
  names it: `515 (503)`, `518 (503 unable to fix)`. A closed node closes everything under it, as a
  closed epic closes its steps: a step under one is neither ready nor blocked.
- `Stages` shows `done` or `<closed>/<total>` for each stage.
- `Legend` names the icons that stand in the block, in the order DONE, SKIPPED, UNABLE_FIX,
  ACTIVE/IN_PROGRESS, TODO/PENDING, DEFERRED, BACKLOG, RESEARCH, CHECK, then ⛔ for an unmet
  dependency: `✅ DONE · ⚪ TODO/PENDING`. A block with no icon reads `Legend: —`.
- The labels are English whatever the project's language.

`generate` prints `regenerated <path>` for each file it changed and `refused <path>: <reason>` for a
file without a valid marker pair, and exits 1 on a refusal. When it finds no task at all while a
table lists tasks — a task root that is missing or not read — it prints `refused: no task found
under <tasks root>; N direction tables list tasks`, rewrites nothing and exits 2; `check` refuses
the same way. It never creates a direction file: one
named by `[DIRECTION]` and missing is a finding of `check`; `directions.sh new` creates a new file from the template. A
block that did not change leaves the file untouched. Text outside the markers stays byte for byte.
The folder, and the task root, may be symlinks into another repository; paths are resolved after the
links are followed, and `directions.sh dir <project-root>` prints the real folder.

## The check

`directions.sh check <project-root> [--task <task-folder>]` reports drift, one line per finding:

```
<where>: <kind>: <message>
```

`<where>` is `<file>:<line>` for a direction file and the task folder for a task. The kinds are
thirteen:

| Kind | When |
|---|---|
| `section` | a direction file lacks `## Goal`, `## Stages`, `## Tasks`, `## Journal`, or a `> Status:` line in the leading `>` block; the status value and `Last reviewed with Tasks` are not checked |
| `markers` | the marker pair is missing or malformed |
| `status-mark` | `[x]` or `[ ]` right before a slug or a backticked number in the handwritten text, or a table row with a slug and a separate cell that is a status word; not reported for a file whose marker pair is broken, which gets only `markers` |
| `unknown-task` | the handwritten text names a slug or a step that does not exist, or a `Tasks:` line of a stage names a task by its bare number; a slug is `\d{3}-` and at least two words joined by hyphens, the first word starting with a letter, so `555-123-4567` is a phone number, not a task |
| `stage-twice` | a task stands in two stages |
| `stage-foreign` | a stage lists a task whose `[DIRECTION]` is another one |
| `no-direction` | an open root task has no `[DIRECTION]` line |
| `missing-direction` | `[DIRECTION]` names a file that does not exist |
| `unknown-dependency` | `[DEPENDS]` names a slug or a step that does not exist |
| `cycle` | the dependencies form a cycle; the chain is printed, `640 → 641 → 640` |
| `broken-path` | a backticked path in a direction file exists in no checkout of the project; the rules are `conventions/docs-components.md`, "Paths in a document" |
| `stale-missing-ok` | a line carrying `<!-- missing-ok` whose paths all exist, or that holds none |
| `directions-location` | the directions folder lies inside the task root, whose folders are task statuses; the message names the root, `Directions lies inside the task root <path>` |

Checks only report. They never block a stage, a move or a commit.

With `--task` the argument is a root task folder, or a step folder of an epic, which stands for its
epic. A folder that is not a task under `<tasks_root>/<STATUS>/`, a task directly in the task root for one, prints
nothing and exits 0, as `--task` does with directions off. Only the findings of that task and of its direction file are printed, then one line
`N more findings elsewhere — run directions.sh check` (the exit is 1 when that line is all it prints), so that a project with hundreds of old
tasks without a direction does not get them on every Done.

Not checked: the format of the journal, the findings of
`## Not filed` that have since become tasks, and open tasks outside every stage, which the table
shows as `—` rows.

Exit codes of the script: 0 clean, or directions off; 1 a finding or a refused file; 2 usage, no
task found while a table lists tasks, or a stale core.

A stale core: in Claude Code (`CLAUDECODE=1`), a `spine-toolkit` older than the one
`installed_plugins.json` installs for the project — one an agent took from the plugin cache.
`generate`, `enable`, `new` and `assign` print `refused: this core is <own>, the installed one is
<installed> (<installPath>); run <installPath>/scripts/directions.sh`, write nothing and exit 2;
`check`, `dir` and `tasks` print the same text after `warning: ` on stderr and run as usual. A
registry it cannot read, and every other host, mean no check (`scripts/lib/core_compat.py`
`stale_core`).

## When it runs

| Where | What |
|---|---|
| `task-new` | with `Directions:` set, asks for the direction (the folder's files, or none) unless the user named one or the folder holds only `README.md`, and writes `[DIRECTION]`; writes `[DEPENDS]` whenever the user named dependencies, directions on or off, never otherwise; then `directions.sh generate` |
| `/setup` step 6a | asks whether to turn directions on and, on yes, runs `directions.sh enable`; skipped when step 6 stopped on a `Work` link that is not in place. The `Directions:` line and, in step 6, the `Work:` line are the keys of `## Paths` that `/setup` writes, each on the user's answer |
| `/direction-new` | runs `directions.sh enable` when directions are off, then `directions.sh new <name>`; fills the goal and the stages with the user |
| `/direction-assign` | takes one direction (asks which when none is named), lists the open tasks with `directions.sh tasks`, asks which of them go into it, and on the user's word runs `directions.sh assign` |
| `task-move` | after a folder move or a step's `[STATUS]` change: `directions.sh generate`; the automatic move to REVIEW goes the same way |
| `orchestrator` | at the first run of the task the owner typed, reads its `[DEPENDS]` through `task-depends.sh`, directions on or off; `manual` asks in `confirm_dispatch`, `auto` stops |
| Done, every profile | `directions.sh generate`, then `directions.sh check --task <task-folder>`; findings go into the stage's report |
| the commit of the task's documents | when the directions folder shares the task folder's repository, the orchestrator commits every changed file under it, hand edits included, not only what `generate` rewrote; else it names them in the note about an uncommitted file |

Generation sits on the move, not only on Done: Done does not move the task to `DONE/`, `task-move`
does, and at Done the task is still in `ACTIVE/`.

## Turning directions on

Four subcommands of `scripts/directions.sh` do what a person would otherwise do by hand. None asks a
question; the skills and `/setup` ask, then call them. Each checks everything first and then writes,
so a refusal leaves the disk as it was. Exit codes: 0 success or a no-op, 1 a refusal, 2 usage, a
stale core, or — for `new` — no task found while a table lists tasks. The
commands never commit: a skill reports the files it changed by repository.

`directions.sh enable <project-root> [<path>]` turns directions on. `<path>` is written as it goes
into `## Paths`: from the project root, with a leading `/`, no `..` component, not `/` alone;
the default is `directions` beside the task root, `<Work>/directions` under a `Work` root (below). It needs a project config (`SPINE.md`, or `CLAUDE-spine-toolkit.md`),
and refuses without one before it creates anything. Only the `Directions:` line turns directions on: a
`- Work:` line gives the default path and nothing more.

- A `Directions:` line is already there and its folder exists: `enable` prints the folder and changes
  nothing. The line is there and the folder is not: the folder is created at the line's path, and
  `<path>` is ignored.
- The task root is anything but `<project root>/Tasks` (`conventions/task-settings.md` gives the
  order it is found in), and no `<path>` is given: the folder `directions` beside the task root, in
  the folder that holds it, written as that path in `## Paths`, with no link. That is
  `<Work>/directions` under a `- Work:` line, `/Work/directions` in a new project with neither line,
  and `/Work/directions` for `- Tasks: /Work/tasks`. A `<path>` of the user's own is used as it is,
  `/Directions` written out included.
- The folder lies under a `Work` the config declares as a link (`- Work: /Work -> <target>`), and the
  link is not in place: `enable` prints `refused: <reason>`, the reason being the link's message, and
  creates nothing. The same holds for a `<path>` outside `Work` while the task root lies under that
  link: directions cannot be turned on while the task root is unusable.
- Otherwise the task root is `Tasks` in the project root, the old layout, with no line or with
  `- Tasks: /Tasks`, and the layout follows it. A plain folder: a plain folder at `<path>`, the default
  being `/Directions`. `Tasks` is a symlink and `<path>` is the default: the real folder `directions`
  beside the target of the link, and a relative symlink `Directions` in the project root pointing at
  it; where `<root>/Directions` already exists, folder or link, it is the folder and nothing is created
  for it. `Tasks` is a symlink and `<path>` is the user's own: a plain folder at `<path>`, no link.
  `Tasks` is a symlink to the root of a git repository (the target is that repository's toplevel):
  the default path does not put a sibling outside that repository; it falls back to the plain
  folder `<root>/Directions` inside the project, with no link, as for a plain `Tasks`.
- It refuses when the folder would lie inside the task root, after links are followed, since the
  folders there are task statuses, and when a file is in the way of the folder or of one of its parents.
  The config side of the same rule is the refusal of a `- Tasks:` value equal to the directions path
  or inside it, and `check` reports a directions folder inside the task root.
- The last step appends `- Directions: <path>` at the end of the `## Paths` block, after a blank line
  when the block ends with a note paragraph, and appends the block when there is none. A note
  `(optional: …)` of the template stays as it is. The line is written only after the folder exists.

```
before:  code/Tasks      -> ../x-tasks/tasks
after:   code/Tasks      -> ../x-tasks/tasks
         code/Directions -> ../x-tasks/directions
         x-tasks/directions/
```

With a `Work` root there is no link: `- Work: /Work -> ../x-tasks` and `code/Work -> ../x-tasks` give
`x-tasks/directions/`, and `- Directions: /Work/directions` is written.

It prints one line per action; where directions are already on and the folder exists, it prints the
folder's real path and changes nothing:

```
created <path> (repository <repo>)
linked <link> -> <target> (repository <repo>)
wrote - Directions: <path> to <config>
refused: <reason>
```

`<repo>` is the `git rev-parse --show-toplevel` of the folder, or `none`. A path under the project
root is shown relative to it, any other one absolute, links followed. The repository is how a skill
tells the user which repository holds the new folder, and so where the commit belongs.

`directions.sh new <project-root> <name>` creates `<Directions>/<name>.md` from
`templates/directions/direction.md`, with today's date and the name filled in and no stage yet; the
file passes `check` as it is. A name is lowercase letters, digits and hyphens, starting with a letter
or a digit, and is never `readme`. It refuses when directions are off or the file exists; a missing `<name>` is a usage error, exit 2. It
prints `created <path> (repository <repo>)`, then runs `generate` and returns its exit code: the file is
written even when the exit is 1, which happens when another direction file has no marker pair.

`directions.sh tasks <project-root>` reads only. It prints a line per open root task, by number,
`<slug>`, a tab, `<STATUS>`, a tab, the direction or `—` when the task has no `[DIRECTION]` line.
Directions off: nothing, exit 0.

`directions.sh assign <project-root> <name|none> <slug>…` writes `[DIRECTION] = [<name>]` into the
`Task.md` of each open root task named. It refuses as a whole, with one `refused: <reasons>` line
and nothing written, when a slug is unknown, is a step, or names a closed task, when `<name>` is not
`none` and has no file, or when directions are off. A missing `<name>` or slug is not a refusal but a
usage error: the usage line on stderr and exit 2. A slug given twice is written once. A `[DIRECTION]` line at the start of a line is replaced in place. Without one, the
line goes right after `[NEED_REVIEW]`, as `task-new` writes it, and the commented line of the
template stays. It prints `assigned <slug>: <old|—> → <new>` per task, a task already in the
direction included (`assigned 001-a-a: audio → audio`), then runs `generate` and returns its exit code
as `new` does, then prints the `stage-foreign` findings of the tasks it moved. `assign` never edits
the `Tasks:` lines of the stages: a task moved away from a direction stays listed in the stage of the
old file until a person removes it, and that finding is how it is noticed.

## Layout

Keep `<tasks_root>/` and the directions folder in one repository, apart from the code. The recommended
layout is one entry into that repository: a symlink `Work -> ../x-tasks` in the code root, `tasks/`
and `directions/` inside it, and `- Work: /Work -> ../x-tasks` and `- Directions: /Work/directions` in
`## Paths`; `/setup` lays it out, and `docs/configuration.md` has the move from an older layout. Two
symlinks, `Tasks` and one at the path `Directions:` names, still work. The code repository then holds no task state,
and a direction file changes in the same commit as the task folder that moved it. Where the folder lies in another repository than the tasks, a person commits the direction
files after Done.
