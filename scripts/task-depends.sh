#!/usr/bin/env bash
# Resolution step 1.6 of the orchestrator: the dependencies a task waits for that are not closed yet.
#
# A task names the tasks it waits for in a [DEPENDS] line of its Task.md (conventions/directions.md):
# full slugs, or <epic slug>/<step>[/<step>...]. Only DONE meets one. This script reads the line of the
# one folder it is given — an epic's own line, never its steps' — and finds the tasks through the task
# root the nearest project config names. It holds whether directions are on or off: the field does.
#
# Usage: scripts/task-depends.sh <task dir>
# Output: one line per unmet dependency, in the order of the field, fields joined by a TAB:
#   <item as written>  <status>  <argument>
# <status> is the root task's status folder, the step's [STATUS] (`unset` when it has none), or
# `missing` when the item names nothing. <argument> is what the run command takes for it: the folder
# name of an open root task, the absolute path of an open step's folder; empty for UNABLE_FIX, a
# SKIPPED step and a missing one, which no run closes.
# Exit: 0 no line (no field, or every dependency DONE); 1 some line; 2 usage, a folder without
#       Task.md, no project config at or above it, or a refused `- Tasks:` line.
set -euo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PYTHONDONTWRITEBYTECODE=1 exec python3 "$HERE/lib/task_depends.py" "$@"
