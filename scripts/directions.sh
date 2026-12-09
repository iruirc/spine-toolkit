#!/usr/bin/env bash
set -euo pipefail

# Directions: the task table of a direction of work, generated from the tasks themselves.
# The format and the doctrine: conventions/directions.md.
#
# Usage:
#   scripts/directions.sh dir      <project-root>   # print the directions folder; nothing when off
#   scripts/directions.sh generate <project-root>   # rewrite the block of every <dir>/*.md
#   scripts/directions.sh check    <project-root> [--task <task-dir>]
#                                                   # report drift in direction files and task links
#   scripts/directions.sh enable   <project-root> [<path>]
#                                                   # turn directions on: create the folder, write the
#                                                   # `- Directions: <path>` line of `## Paths`
#   scripts/directions.sh new      <project-root> <name>
#                                                   # create <dir>/<name>.md from the template
#   scripts/directions.sh tasks    <project-root>   # open root tasks: <slug> TAB <STATUS> TAB <direction|—>
#   scripts/directions.sh assign   <project-root> <name|none> <slug>...
#                                                   # write [DIRECTION] into those open tasks
#
# `generate` prints `regenerated <path>` per file it changed and `refused <path>: <reason>` per
# file without a valid marker pair. `check` prints `<where>: <kind>: <message>` per finding; with
# `--task` only those of the task and its direction file, then `N more findings elsewhere — run
# directions.sh check`. Backticked paths in direction files that exist in no checkout are
# `broken-path` findings (conventions/docs-components.md, "Paths in a document"). Directions are off when `## Paths` has no `- Directions:` line or its value is
# empty: then `dir`, `generate`, `check` and `tasks` do nothing and exit 0, `new` and `assign` refuse
# (exit 1), and `enable` turns them on.
#
# `enable` takes <path> as written in `## Paths`. The default is the `directions` folder beside the
# task root, `/Work/directions` in a new project and under a `Work` line (a link declared with `->`
# included). Where the task root is the project's `Tasks` folder or link, however the line says so
# (none, or `- Tasks: /Tasks`), it is `/Directions`; beside a symlinked `Tasks` that is the real
# `directions` next to it, linked from the project. It prints `created`, `linked` and `wrote` lines, or `refused: <reason>` and changes
# nothing; run again it changes nothing. Under a `Work` declared as a link that is not in place it
# refuses and creates nothing; `dir`, `generate`, `check`, `tasks`, `new` and `assign` exit 2 with the
# link's message when the `Directions` line is under such a `Work`.
#
# `new` takes a <name> of lowercase letters, digits and hyphens (not `readme` or `none`), creates the file with
# an empty task table and prints `created <path> (repository <repo>)`. It refuses, changing nothing,
# when directions are off or the file exists.
#
# `tasks` prints one line per task in TODO, ACTIVE, BACKLOG, RESEARCH or CHECK, by number; nothing
# when directions are off. `assign` checks every slug and the direction first, refuses as a whole
# (`refused: <reason>`, nothing written) on an unknown or closed task, a step, a missing direction
# file or directions off, then prints `assigned <slug>: <old|—> → <name>` per task, regenerates the
# tables and prints the `stage-foreign` findings of the tasks it moved. A repeated slug is written once.
#
# `generate` and `check` refuse with exit 2 (`refused: no task found under <tasks root>; N direction
# tables list tasks`) when no task is found while a table lists tasks. In Claude Code (CLAUDECODE=1)
# a core older than the installed spine-toolkit refuses `generate`, `enable`, `new` and `assign`
# (`refused: this core is <own>, the installed one is <installed> (<path>); run <path>/scripts/directions.sh`,
# exit 2) and warns with the same text on stderr for `check`, `dir` and `tasks`
# (conventions/directions.md).
#
# Exit: 0 clean or a no-op, 1 a refusal, a refused file or a finding, 2 usage, an empty task list
# under a filled table, or a stale core.

[ "$#" -ge 2 ] || { echo "usage: $0 dir|generate|check|enable|new|tasks|assign <project-root> [--task <task-dir>] [<path>] [<name>] [<name|none> <slug>...]" >&2; exit 2; }

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PYTHONDONTWRITEBYTECODE=1 exec python3 "$HERE/lib/directions.py" "$HERE/resolve-settings.sh" "$@"
