#!/usr/bin/env bash
set -euo pipefail

# Directions: the task table of a direction of work, generated from the tasks themselves.
# The format and the doctrine: conventions/directions.md.
#
# Usage:
#   scripts/directions.sh dir      <project-root>   # print the directions folder; nothing when off
#   scripts/directions.sh generate <project-root>   # rewrite the block of every <dir>/*.md
#
# `generate` prints `regenerated <path>` per file it changed and `refused <path>: <reason>` per
# file without a valid marker pair. Directions are off when `## Paths` has no `- Directions:` line.
#
# Exit: 0 clean or directions off, 1 a refused file, 2 usage.

[ "$#" -ge 2 ] || { echo "usage: $0 dir|generate <project-root>" >&2; exit 2; }

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PYTHONDONTWRITEBYTECODE=1 exec python3 "$HERE/lib/directions.py" "$HERE/resolve-settings.sh" "$@"
