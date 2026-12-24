#!/usr/bin/env bash
# Collects the open items of a research-style artifact's question sections, each one whole.
# How the orchestrator uses it: skills/orchestrator/SKILL.md → Open-questions inline.
#
# Usage: scripts/open-questions.sh [--log <Questions.md>] <artifact>…
# Prints a JSON array of {artifact, section, id, text, recommended, options}, options being the
# question's direct sub-items as {label, text, recommended} (scripts/lib/open_questions.py).
# With --log every record also has logged: {question, decision, decided_by} of the last entry of the
# decision log with the record's id (scripts/lib/question_log.py), or null. A log that does not exist
# yet leaves every logged null.
# Exit 0; 2: usage, missing artifact.
#
# Usage: scripts/open-questions.sh waits <Plan.md> [--log <Questions.md>]
# Prints a JSON array of {id, line, phase, state, item}: what the plan still waits an answer for, by
# its "**Waits for answer:**" lines and its "**Plan again:**" marks. state is open, deferred,
# unknown or replan; item is the record above, logged included, or null
# (scripts/lib/open_questions.py waits()). Exit 0; 2: usage, missing plan.
# What looks like an open question the gate cannot read goes to stderr, one line per place:
# open-questions: <artifact>:<line>: <message>. So does a question with two or more options and not
# exactly one (recommended), on its own line: "options without (recommended)" or
# "options with more than one (recommended)"; a question of Open Questions or Known unknowns
# with no options: "options absent"; and a question of any section with no options and a proposed
# answer after its "?" (Proposal:, Suggestion: and the like): "options in the question line".
set -uo pipefail

usage() {
  echo "usage: open-questions.sh [--log <Questions.md>] <artifact>…" >&2
  echo "       open-questions.sh waits <Plan.md> [--log <Questions.md>]" >&2
  exit 2
}
mode=collect log=''
if [ "${1-}" = waits ]; then
  [ $# -eq 2 ] || { [ $# -eq 4 ] && [ "$3" = --log ] && [ -n "$4" ]; } || usage
  mode=waits log=${4-}
  set -- "$2"
elif [ "${1-}" = --log ]; then
  [ $# -ge 2 ] && [ -n "$2" ] || usage
  log=$2
  shift 2
fi
[ $# -ge 1 ] || usage
exec python3 - "$(dirname -- "${BASH_SOURCE[0]}")/lib" "$mode" "$log" "$@" <<'PY'
import json, sys

# No bytecode: a python without a cache prefix would otherwise leave scripts/lib/__pycache__.
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
from open_questions import collect, item_id, waits
from question_log import read_log

mode, log_path, logged = sys.argv[2], sys.argv[3], {}
if log_path:
    try:
        with open(log_path, encoding="utf-8") as f:
            logged = read_log(f.readlines())
    except FileNotFoundError:
        pass

out, warnings = [], []
for path in sys.argv[4:]:
    try:
        with open(path, encoding="utf-8") as f:
            lines = f.readlines()
    except FileNotFoundError:
        print("open-questions: no such file: " + path, file=sys.stderr)
        sys.exit(2)
    if mode == "waits":
        out += waits(path, lines, logged)
        continue
    records, warns = collect(path, lines)
    for r in records:
        del r["line"]
        if log_path:
            r["logged"] = logged.get(item_id(r["id"]))
    out += records
    warnings += ["open-questions: %s:%d: %s" % (path, n, msg) for n, msg in warns]
print(json.dumps(out, ensure_ascii=False))
for w in warnings:
    print(w, file=sys.stderr)
PY
