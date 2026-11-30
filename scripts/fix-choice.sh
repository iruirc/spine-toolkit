#!/usr/bin/env bash
# Reads the findings of a Review.md by their ids, and the owner's typed reply against them.
# How the orchestrator uses it: skills/orchestrator/SKILL.md → The fix choice.
# What a finding and its id look like: scripts/lib/review_findings.py.
#
# Usage: scripts/fix-choice.sh list <Review.md> [--only <id>…]
#          One line per finding, "finding id=<id> section=<section> title=<title>"; --only keeps
#          the findings it names.
#          Exit 0; 1 no finding; 2 a finding without an id or a duplicate id (each on stderr as
#          "fix-choice: <line>: <message>", the findings still printed), usage, a missing file.
set -uo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec python3 - "$HERE/lib" "$@" <<'PY'
import os, sys
sys.path.insert(0, sys.argv[1])
from review_findings import read

USAGE = 'usage: fix-choice.sh list <Review.md> [--only <id>...]'


def usage():
    print(USAGE, file=sys.stderr)
    sys.exit(2)


args = sys.argv[2:]
if len(args) < 2 or args[0] != 'list':
    usage()
cmd, path, rest = args[0], args[1], args[2:]
only = None
if rest:
    if rest[0] != '--only' or len(rest) < 2:
        usage()
    only = rest[1:]
if not os.path.isfile(path):
    print('fix-choice: no such file: %s' % path, file=sys.stderr)
    sys.exit(2)

with open(path, encoding='utf-8', errors='replace') as fh:
    findings, problems = read(fh.read())
for n, message in problems:
    print('fix-choice: %d: %s' % (n, message), file=sys.stderr)
if only is not None:
    findings = [f for f in findings if f.id in only]

for f in findings:
    print('finding id=%s section=%s title=%s' % (f.id, f.section, f.title))
sys.exit(2 if problems else 0 if findings else 1)
PY
