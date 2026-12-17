#!/usr/bin/env bash
# Reads and answers the rows of `### Estimation conditions` in a Plan.md, the table a blocked
# estimation gate holds Execute on (conventions/estimation-gate.md → ## Conditions).
# How the orchestrator uses it: skills/orchestrator/SKILL.md → After Plan: the estimation gate.
#
# Usage: scripts/estimation-conditions.sh list <Plan.md>
#        scripts/estimation-conditions.sh set <Plan.md> <row> <status>   (the evidence on stdin)
# list prints a JSON array of {row, condition, owner, status, evidence}, row counting the table's
# data rows from 1; a row it cannot read goes to stderr as
# estimation-conditions: <file>:<line>: <message>, and is left out of the array.
# set writes <status> (accepted | deferred | resolved) and the evidence read from stdin into that row's Status and
# Evidence / next action cells and leaves every other byte of the file as it was; a `|` in the
# evidence is written as `\|`. The evidence is the owner's words: stdin keeps the shell from expanding them.
# A heading inside a code fence is an example and is passed over; words after the heading and prose before
# the table are allowed; a table needs its separator row. Status is read in lower case.
# Exit 0; 1: a bad status or a row that is not there; 2: usage, a missing file, text that is not UTF-8,
# no table.
set -uo pipefail

usage() { echo "usage: estimation-conditions.sh list <Plan.md> | set <Plan.md> <row> <status> < evidence" >&2; exit 2; }
case "${1:-}" in
  list) [ $# -eq 2 ] || usage ;;
  set) [ $# -eq 4 ] || usage ;;
  *) usage ;;
esac
# python3 - takes its program on stdin, so the evidence is read here and passed in the environment.
if [ "$1" = set ]; then ESTIMATION_EVIDENCE="$(cat)"; export ESTIMATION_EVIDENCE; fi
exec python3 - "$(dirname -- "${BASH_SOURCE[0]}")/lib" "$@" <<'PY'
import json, os, sys

# No bytecode: a python without a cache prefix would otherwise leave scripts/lib/__pycache__.
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
from estimation_conditions import read_table, set_row

cmd, path = sys.argv[2], sys.argv[3]
try:
    with open(path, encoding="utf-8", newline="") as f:
        lines = f.read().splitlines(keepends=True)
except FileNotFoundError:
    print("estimation-conditions: no such file: " + path, file=sys.stderr)
    sys.exit(2)
except UnicodeDecodeError as e:
    print("estimation-conditions: %s: not UTF-8 text (byte %d)" % (path, e.start), file=sys.stderr)
    sys.exit(2)

start, rows, bad = read_table(lines)
if start is None:
    print("estimation-conditions: %s: no ### Estimation conditions table" % path, file=sys.stderr)
    sys.exit(2)

if cmd == "list":
    print(json.dumps([{k: v for k, v in r.items() if k != "line"} for r in rows], ensure_ascii=False))
    for n, msg in bad:
        print("estimation-conditions: %s:%d: %s" % (path, n, msg), file=sys.stderr)
    sys.exit(0)

try:
    row = int(sys.argv[4])
except ValueError:
    print("estimation-conditions: row must be a number: " + sys.argv[4], file=sys.stderr)
    sys.exit(1)
try:
    out = set_row(lines, row, sys.argv[5], os.environ.get("ESTIMATION_EVIDENCE", ""))
except ValueError as e:
    print("estimation-conditions: %s: %s" % (path, e), file=sys.stderr)
    sys.exit(1)
# A temporary file beside the plan, then a rename: an interrupted write never leaves half a Plan.md.
tmp = os.path.join(os.path.dirname(os.path.abspath(path)), "." + os.path.basename(path) + ".%d.tmp" % os.getpid())
with open(tmp, "w", encoding="utf-8", newline="") as f:
    f.write("".join(out))
os.replace(tmp, path)
PY
