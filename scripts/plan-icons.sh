#!/usr/bin/env bash
set -euo pipefail

# Plan icons: a one-time converter of a project's Plan.md files to the status-icons set of
# conventions/status-icons.md (⬜ -> ⚪, 🔄 -> 🔵, ⏸ -> ⏸️, 🚫 -> ⛔, ⊘ -> ⏭️).
#
# Usage:
#   scripts/plan-icons.sh migrate <project-root> [--dry-run]
#
# Reaches the Plan.md of every task folder (all statuses, DONE and UNABLE_FIX included) and of every
# *.step folder below it at any depth, never under _archive. The tasks root is the project config's
# `## Paths` value, Tasks by default. Changes the icons in table rows (lines starting with `|`) and
# the ⊘ of a `left by owner` line; prose and headings are left as they are.
#
# Prints `migrated <path>: <n> marks` per changed file, or `nothing to migrate`; with `--dry-run`
# prints `would migrate <path>: <n> marks` and the `- <old>` / `+ <new>` lines instead and writes
# nothing. Paths are relative to <project-root>. A second run changes nothing. It does not commit.
#
# Exit: 0 done or nothing to do, 1 wrong arguments (usage on stderr) or a refused tasks root.

exec python3 -I "$(dirname "$0")/lib/plan_icons.py" "$@"
