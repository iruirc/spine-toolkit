#!/usr/bin/env bash
# The steps of an epic that still have to run, read from the step folders themselves.
#
# The orchestrator asks before it sends an epic to Acceptance or Done after the walk of its
# `pending_steps` (skills/orchestrator/references/epic.md, "Before the epic closes."): the list it walked
# was made before the first step, and a step added since is not in it. The epic's Plan.md cannot
# answer: nobody ticks there a step the orchestrator ran.
#
# Usage: scripts/epic-open-steps.sh <epic dir>
# Output: one line per direct step whose [STATUS] is not DONE, SKIPPED, DEFERRED or BLOCKED, numeric
#   names first, by value, then the others by name, fields joined by a TAB:
#   <step folder name>  <status>
# <status> is `unset` for a step with no [STATUS] or no Task.md; TODO and ACTIVE, the older
# spellings, are printed as PENDING and IN_PROGRESS.
# Exit: 0 no line; 1 some line; 2 usage, or a folder without Task.md.
set -euo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PYTHONDONTWRITEBYTECODE=1 exec python3 "$HERE/lib/epic_open_steps.py" "$@"
