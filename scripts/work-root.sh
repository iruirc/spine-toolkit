#!/usr/bin/env bash
set -euo pipefail

# The Work root: one folder of the project that holds the task root, declared in `## Paths` as
# `- Work: /Work`, or as a link to a task repository, `- Work: /Work -> <target>`.
#
# Usage:
#   scripts/work-root.sh check <project-root>
#       # print the state of the declared link: none | ok | missing-link | missing-target |
#       # not-a-link | wrong-target
#   scripts/work-root.sh link  <project-root>
#       # create the declared link when it is missing
#   scripts/work-root.sh init  <project-root> folder|folder-ignored|<path> [commit|ignore]
#       # lay out a project that has no task root yet
#
# `check` exits 0 with the state on stdout; with no config, or a `- Work:` line that is refused, it
# says why on stderr and exits 2. `link` prints `linked Work -> <target>` after creating the link,
# or `ok` when it is there; with no declared link, or a link that is not what the line says
# (a folder in its place may hold tasks), it prints `refused: <reason>`, changes nothing and exits 1.
#
# `init` works only where the task root is not set yet: no `- Tasks:` or `- Work:` line and no
# `Tasks` folder in the project. `folder` writes `- Work: /Work`; `folder-ignored` also adds `/Work`
# to .gitignore (unless `Work`, `/Work`, `Work/` or `/Work/` is there). A <path> to an existing task repository links `Work` to it and writes
# `- Work: /Work -> <target>`: a relative <path> is taken from the project root, not the current
# folder, and written as given; an absolute one is written relative to the project root, both
# resolved through any link above them, as the kernel reads the link. The fourth word is then
# required: `ignore` adds `/Work` to .gitignore, `commit` leaves it. A <path> that is the project
# folder or a folder holding it is refused: the link would loop. It prints a line per action
# (`linked`, `wrote`, `ignored`) or `refused: <reason>` and changes nothing.
#
# Exit: 0 done or a no-op, 1 a refusal, 2 usage or an unusable config.

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PYTHONDONTWRITEBYTECODE=1 exec python3 "$HERE/lib/work_root.py" "$@"
