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
#
# Usage: scripts/open-questions.sh assumed <task dir>
# Prints {assumed, open}. assumed: {id, question, decision, decided_by} of every id whose last entry
# in the task's Questions.md is an agent's, in log order. open: the open records of its Research.md,
# Reproduce.md and Plan.md, those that exist, one per id, Plan.md's kept, and with them the items
# marked [DEFERRED] whose last log entry is a deferral. An id whose last log entry holds a decision
# that is not a deferral is left out, and so is one with no decision in the log that [RESOLVED] or
# [DEFERRED] closes in one of the three. Exit 0; 2: usage, no such folder.
#
# Usage: scripts/open-questions.sh assume --log <Questions.md> --stage <stage>
#          [--only <id>,<id> | --pick <id>:<n>] <artifact>…
# Records what an agent decides in an unattended run (scripts/lib/assume_questions.py). Every open
# question with one recommended option gets the mark [ASSUMED] in each artifact and one entry in the
# log, "Decided by: agent (<stage>, auto), <date>"; its number leaves the artifacts'
# "**Waits for answer:**" lines that hold nothing but numbers, each with a note in round brackets or
# without; any other wait line stays as it is. --only takes the named questions; --pick takes option n of one, in
# source order from 1, over the agent's own earlier decision too, and reads the reason on stdin.
# Prints a line per question: assumed <id>; owner <id> or deferred <id>, the owner's word stands;
# conflict <id>: the number is another question's, two artifacts list its options differently (the
# reason of a recommendation aside), or the last line of the log that opens with it is no entry the
# script can read; left <id>, or left <artifact>:<line> for one with no id: it has
# not exactly one recommended option, with --pick too. Only assumed changes a file.
# Exit 0; 2, nothing written: usage, missing artifact, an unknown id, no such option, no reason, a
# file that is not UTF-8 or cannot be read, a log the entry cannot be read back from. 2 as well when a
# file cannot be written: the line on stderr names the files already saved, the log being the first.
set -uo pipefail

usage() {
  echo "usage: open-questions.sh [--log <Questions.md>] <artifact>…" >&2
  echo "       open-questions.sh waits <Plan.md> [--log <Questions.md>]" >&2
  echo "       open-questions.sh assumed <task dir>" >&2
  echo "       open-questions.sh assume --log <Questions.md> --stage <stage> [--only <id>,<id> | --pick <id>:<n>] <artifact>…" >&2
  exit 2
}
mode=collect log=''
if [ "${1-}" = waits ]; then
  [ $# -eq 2 ] || { [ $# -eq 4 ] && [ "$3" = --log ] && [ -n "$4" ]; } || usage
  mode=waits log=${4-}
  set -- "$2"
elif [ "${1-}" = assumed ]; then
  [ $# -eq 2 ] && [ -d "$2" ] || usage
  mode=assumed log=$2/Questions.md
  set -- "$2"
elif [ "${1-}" = assume ]; then
  mode=assume stage='' only='' pick='' reason=''
  shift
  while [ $# -gt 0 ] && [ "${1#--}" != "$1" ]; do
    [ $# -ge 2 ] && [ -n "$2" ] || usage
    case "$1" in
      --log) log=$2 ;;
      --stage) stage=$2 ;;
      --only) only=$2 ;;
      --pick) pick=$2 ;;
      *) usage ;;
    esac
    shift 2
  done
  [ $# -ge 1 ] && [ -n "$log" ] && [ -n "$stage" ] || usage
  [ -z "$only" ] || [ -z "$pick" ] || usage
  # The stage stands in brackets on the entry's one line.
  case "$stage" in *[]$'\n']*) usage ;; esac
  if [ -n "$pick" ]; then
    [[ "$pick" =~ ^[^:]+:[0-9]+$ ]] || usage
    [ -t 0 ] || reason=$(cat)
  fi
  set -- "$stage" "$only" "$pick" "$reason" "$(date +%F)" "$@"
elif [ "${1-}" = --log ]; then
  [ $# -ge 2 ] && [ -n "$2" ] || usage
  log=$2
  shift 2
fi
[ $# -ge 1 ] || usage
exec python3 - "$(dirname -- "${BASH_SOURCE[0]}")/lib" "$mode" "$log" "$@" <<'PY'
import json, os, sys

# No bytecode: a python without a cache prefix would otherwise leave scripts/lib/__pycache__.
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
from open_questions import PUT_OFF, closing_mark, collect, item_id, items, owner_mark, record, waits, written_id
from question_log import by_agent, last_entries

mode, log_path, entries = sys.argv[2], sys.argv[3], {}
if mode == "assume":
    from assume_questions import AssumeError, assume
    stage, only, pick, reason, today = sys.argv[4:9]
    paths = sys.argv[9:]
    pick = pick and pick.rsplit(":", 1)
    try:
        for path in paths:
            if not os.path.isfile(path):
                raise AssumeError("no such file: " + path)
        for line in assume(paths, log_path, stage, only and [k.strip() for k in only.split(",")],
                           pick and (pick[0], int(pick[1])), reason, today):
            print(line)
    except AssumeError as e:
        print("open-questions: %s" % e, file=sys.stderr)
        sys.exit(2)
    sys.exit(0)

if log_path:
    try:
        with open(log_path, encoding="utf-8") as f:
            entries = last_entries(f.readlines())
    except FileNotFoundError:
        pass
logged = {key: entry for key, (_, entry) in entries.items()}

if mode == "assumed":
    left, marks = {}, {}
    for name in ("Research.md", "Reproduce.md", "Plan.md"):   # Plan.md last: its record is kept
        path = os.path.join(sys.argv[4], name)
        if not os.path.isfile(path):
            continue
        with open(path, encoding="utf-8") as f:
            lines = f.readlines()
        for i in items(path, lines, []):
            key, mark = item_id(i["head"]), closing_mark(i["head"])
            marks.setdefault(key, []).append(mark)
            decision = logged.get(key, {}).get("decision")
            put_off = bool(decision and PUT_OFF.match(decision))
            # A question put off has no answer yet, whether its item carries the mark or not.
            if not (put_off if mark == "DEFERRED" else mark is None and (put_off or not decision)):
                continue
            r = record(i)
            del r["line"]
            if mark:
                r["id"] = written_id(i["head"])
            left[key or r["id"]] = r
    left = [r for key, r in left.items()
            if logged.get(key, {}).get("decision") or not (key in marks and owner_mark(marks[key]))]
    assumed = [dict(id=written, **e) for written, e in entries.values() if by_agent(e)]
    print(json.dumps({"assumed": assumed, "open": left}, ensure_ascii=False))
    sys.exit(0)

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
