#!/usr/bin/env bash
# Checks the `## Open review findings` section of a Done.md.
#
# When the owner closes a task whose Review is not APPROVED, Done.md carries that section and it names
# every finding still open. This script says which ids the section does not name.
#
# Usage: scripts/done-open-findings.sh <Done.md> <id>...
# Output: nothing when the section is there and names every id as a whole word. Otherwise one line per
#   gap on stdout, in argument order: `missing section` (and nothing else) when no line is exactly
#   `## Open review findings`, or `missing <id>`. The section runs from that line to the next line
#   that starts with `## `, or to the end of the file.
# Exit: 0 no gap (with no <id>, the section is present); 1 some gap; 2 usage or a file that is absent.
set -euo pipefail

if [ "$#" -lt 1 ]; then
  echo "usage: done-open-findings.sh <Done.md> <id>..." >&2
  exit 2
fi
file="$1"
shift
if [ ! -f "$file" ]; then
  echo "done-open-findings.sh: no such file: $file" >&2
  exit 2
fi

# found=1 on the heading line; the heading line itself is not printed.
section="$(awk '
  found && /^## / { exit }
  found { print }
  $0 == "## Open review findings" { found = 1; seen = 1 }
  END { if (!seen) exit 3 }
' "$file")" && rc=0 || rc=$?

if [ "$rc" -eq 3 ]; then
  echo "missing section"
  exit 1
fi

gap=0
for id in "$@"; do
  if ! printf '%s\n' "$section" | grep -qw -- "$id"; then
    echo "missing $id"
    gap=1
  fi
done
exit "$gap"
