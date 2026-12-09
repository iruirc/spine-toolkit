#!/usr/bin/env bash
set -euo pipefail

# The links a project declares in `## Paths`, one line each: `- Link: /<path> -> <target>`, repeatable.
# The path is written from the project folder and may name a folder or a file; the target is what
# `ln -s` takes, relative to the folder the link sits in, or absolute. The line only declares: the
# link here, to that target, is to be checked. `- Work: /Work -> <target>` is checked the same way,
# by work-root.sh.
#
# Usage:
#   scripts/links.sh check <project-root>
#       # a line per declared Link: `<path> ok|missing-link|missing-target|not-a-link|wrong-target`
#   scripts/links.sh link  <project-root> [<path>]
#       # create the missing links, every one or the one <path>, and print `linked <path> -> <target>`
#
# The cases are checked in this order, the first that holds wins: not-a-link (a folder or a file
# where the link should be), missing-target, missing-link, wrong-target; a link is compared with its
# target by realpath. `link` creates only a missing link: any other case prints `refused: <reason>`,
# changes nothing and exits 1, because a folder in a link's place may hold what the target should.
# With no config, or a `- Link:` line that is refused, both say why on stderr and exit 2.
#
# Exit: 0 done or a no-op, 1 a refusal, 2 usage or an unusable config.

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PYTHONDONTWRITEBYTECODE=1 exec python3 "$HERE/lib/links.py" "$@"
