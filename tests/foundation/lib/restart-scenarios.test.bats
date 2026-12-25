#!/usr/bin/env bats
# changed: sweep workflows
# A restart and a redo as a whole: the folder scripts/restart-task.sh leaves, read by what runs next —
# State Detection, the workflow, scripts/task-ranges.sh. Each part has a test of its own; a restart that
# still skips its phases or its stages shows only where they meet.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  RT="$ROOT/scripts/restart-task.sh"
  TR="$ROOT/scripts/task-ranges.sh"
  S="$ROOT/skills/orchestrator/SKILL.md"
  PROJ="$BATS_TEST_TMPDIR/proj"
  TASK="$PROJ/Tasks/ACTIVE/001-x"
  mkdir -p "$TASK"
  printf '# Config\n' >"$PROJ/SPINE.md"
  printf '# Task\n' >"$TASK/Task.md"
  git -C "$PROJ" init -q -b main
  commit start
}

commit() { # $1 message: everything in the project
  echo "$1" >>"$PROJ/app.txt"
  git -C "$PROJ" add -A
  git -C "$PROJ" -c user.name=t -c user.email=t@t commit -qm "$1"
}

# A task that has been through Done: two phases and a review-fix round, all ✅, and every record.
finished() {
  "$TR" record "$TASK"
  printf '# Questions\n' >"$TASK/Questions.md"
  printf '# Research\n' >"$TASK/Research.md"
  cat >"$TASK/Plan.md" <<'MD'
# Plan

| Phase | What | Status |
|---|---|---|
| 1 | model | ✅ |
| 2 | screen | ✅ |
| R1 | Review fixes 1 | ✅ |

### Phase 1 — model

- [x] build

### Phase 2 — screen

- [x] layout

### Phase R1 — Review fixes 1

- [x] m1 — Title
MD
  commit work
  printf '[VALIDATION_STATUS] = PASSED\n' >"$TASK/Validation.md"
  { echo '[REVIEW_STATUS] = APPROVED'; "$TR" tips "$TASK" --kind reviewed; } >"$TASK/Review.md"
  { echo '# Done'; "$TR" tips "$TASK" --kind done; } >"$TASK/Done.md"
  commit done
}

restart() { # $1 profile, $2 stage: the archive call of a restart, which has to succeed
  run --separate-stderr "$RT" archive "$TASK" --profile "$1" --from "$2"
  [ "$status" -eq 0 ] && [ -n "$output" ] || { echo "archive $1 $2: $status $output $stderr"; return 1; }
}

reset() { # $1 the counts it has to print, then the flags
  local want="$1"; shift
  run --separate-stderr "$RT" reset "$TASK/Plan.md" "$@"
  [ "$status" -eq 0 ] && [ "$output" = "$want" ] || { echo "reset $*: $status $output $stderr"; return 1; }
}

# The ids of the rows of Plan.md whose status is $1.
rows() { awk -F' *[|] *' -v icon="$1" '$4 == icon {print $2}' "$TASK/Plan.md"; }

documents() { (cd "$TASK" && ls ./*.md | sed 's|^\./||' | sort | tr '\n' ' '); }

# The markers in State Detection's row of profile $1 that are in the task folder.
markers() {
  python3 -I - "$S" "$TASK" "$1" <<'PY'
import os, re, sys
skill, task, profile = sys.argv[1:]
with open(skill, encoding='utf-8') as fh:
    lines = fh.read().split('\n')
cells = lambda line: [c.strip() for c in line.strip().strip('|').split('|')]
head = next(i for i, l in enumerate(lines) if l.startswith('| Profile | `Plan.md` exists'))
row = next(cells(l) for l in lines[head:] if l.startswith('| %s |' % profile))
names = {i: re.match(r'`([^`]+)` exists', c) for i, c in enumerate(cells(lines[head]))}
print(' '.join(m.group(1) for i, m in names.items()
               if m and row[i] != 'n/a' and os.path.exists(os.path.join(task, m.group(1)))))
PY
}

# $1 profile, $2 start stage, $3 action, $4 replies: the workflow's run on the task folder.
run_profile() {
  node "$ROOT/tests/foundation/helpers/run-profile.js" "$ROOT/workflows/profile-$1.js" \
    "{\"task_id\": \"001\", \"task_dir\": \"$TASK\", \"tasks_root\": \"$PROJ/Tasks\", \"plugin_root\": \"$ROOT\", \"lang\": \"en\", \"agents\": {\"architect\": \"a\", \"developer\": \"d\", \"tester\": \"t\", \"reviewer\": \"r\", \"refactorer\": \"f\", \"validator\": \"v\", \"security\": \"—\", \"diagnostics\": \"g\", \"init\": \"—\"}, \"start_stage\": \"$2\", \"stage_scope\": \"single\", \"walkthrough\": \"off\", \"report\": \"off\", \"action\": \"$3\"}" "$4"
}

pick() { node -e 'const o = JSON.parse(require("fs").readFileSync(0, "utf8")); console.log(eval(process.argv[1]))' "$1"; }

# The replies of an Execute whose plan reader does what its brief says: returns the rows that are not ✅.
execute_replies() {
  python3 -I - "$TASK/Plan.md" <<'PY'
import json, re, sys
with open(sys.argv[1], encoding='utf-8') as fh:
    rows = re.findall(r'^\| (\w+) \| ([^|]+) \| ([^|]+) \|$', fh.read(), flags=re.M)
due = [(i, title) for i, title, status in rows if i != 'Phase' and status != '✅']
replies = {'execute:read-plan': {'ok': True, 'artifact_path': 'p', 'summary': 's',
                                 'phases': [{'id': i, 'title': t, 'kind': 'code'} for i, t in due]}}
for i, _ in due:
    replies['execute:' + i] = {'phase_id': i, 'ok': True, 'committed': True, 'summary': 's'}
print(json.dumps(replies))
PY
}

labels() { pick 'o.calls.map((c) => c.label).join(" ")'; }

@test "restart Execute of a finished feature leaves phases to run" {
  finished
  restart FEATURE Execute
  reset 'phases=2 rounds=1 skipped=0'
  [ -z "$(rows '✅')" ] || { cat "$TASK/Plan.md"; return 1; }
  [ "$(rows '⚪' | tr '\n' ' ')" = '1 2 ' ] || { cat "$TASK/Plan.md"; return 1; }
  [ "$(documents)" = 'Base.md Plan.md Questions.md Research.md Task.md ' ] || { documents; return 1; }
  out="$(run_profile feature Execute restart "$(execute_replies)")"
  [ "$(labels <<<"$out")" = 'execute:read-plan execute:1 execute:2' ] || { labels <<<"$out"; return 1; }
  [ "$(pick 'o.result.status' <<<"$out")" = ok ]
  pick 'o.calls[0].prompt' <<<"$out" | grep -qF 'Skip every phase already marked ✅'
}

@test "restart-full of a finished QUICK leaves no plan" {
  finished
  rm "$TASK/Research.md"
  [ "$(markers QUICK)" = Plan.md ]
  restart QUICK Edit
  [ "$(documents)" = 'Base.md Questions.md Task.md ' ] || { documents; return 1; }
  [ -z "$(markers QUICK)" ]
  b="$(run_profile quick Edit restart-full '{"edit": {"phase_id": "1", "ok": true, "committed": true, "summary": "s"}}' | pick 'o.calls[0].prompt')"
  for t in 'check the task against the code. It stays QUICK only if every one of these holds' 'at most two production files' \
           'names where the change goes' "Otherwise write $TASK/Plan.md with a single phase"; do
    grep -qF -- "$t" <<<"$b" || { echo "the Edit brief does not say: $t"; return 1; }
  done
}

@test "a restart stopped after Research goes on with Plan" {
  finished
  [ "$(markers FEATURE)" = 'Plan.md Research.md' ]
  restart FEATURE Research
  # Stopped before Research wrote anything: a continue starts at Research.
  [ -z "$(markers FEATURE)" ] || { markers FEATURE; return 1; }
  [ ! -e "$TASK/Done.md" ]
  printf '# New research\n' >"$TASK/Research.md"
  [ "$(markers FEATURE)" = Research.md ] || { markers FEATURE; return 1; }
  # What that marker alone means is read off the same row, its Research.md cell.
  grep -F '| FEATURE | first `⚪` phase | n/a | `Plan` | n/a | `Research` |' "$S"
}

@test "Review after an interrupted restart reads from the base" {
  finished
  [ "$("$TR" since "$TASK" --action continue)" = reviewed ]
  restart FEATURE Execute
  [ "$("$TR" since "$TASK" --action continue)" = base ]
}

@test "an old task without Base.md gets no base from today" {
  finished
  rm "$TASK/Base.md"
  restart FEATURE Plan
  [ ! -e "$TASK/Plan.md" ]
  [ "$("$RT" landed "$TASK")" = true ]
  # A task with nothing landed gets one, so `true` comes from the archived plan.
  rm -r "$TASK/_archive"
  [ "$("$RT" landed "$TASK")" = false ]
}

@test "redo Execute runs the plan's phases and leaves the rounds" {
  finished
  reset 'phases=2 rounds=0 skipped=0' --keep-rounds
  [ "$(rows '✅')" = R1 ] || { cat "$TASK/Plan.md"; return 1; }
  [ "$(rows '⚪' | tr '\n' ' ')" = '1 2 ' ] || { cat "$TASK/Plan.md"; return 1; }
  grep -qF -- '- [x] m1 — Title' "$TASK/Plan.md"
  out="$(run_profile feature Execute redo "$(execute_replies)")"
  [ "$(labels <<<"$out")" = 'execute:read-plan execute:1 execute:2' ] || { labels <<<"$out"; return 1; }
  [ "$(pick 'o.result.status + " " + o.result.last_completed_stage' <<<"$out")" = 'ok Execute' ]
}

@test "redo Plan keeps done phases" {
  finished
  out="$(run_profile feature Plan redo '{}')"
  b="$(pick 'o.calls.find((c) => c.phase === "Plan").prompt' <<<"$out")"
  grep -qF 'A phase marked ✅ or 🔵 keeps its row, id, mark and ticked items' <<<"$b" || { echo "$b"; return 1; }
  grep -qF 'every phase ⚪' <<<"$b" || { echo "$b"; return 1; }
  for t in 'A phase marked ⏭️ keeps its row, id and mark' 'a phase R<n> marked ⏸️ with its section'; do
    grep -qF "$t" <<<"$b" || { echo "$b"; return 1; }
  done
  tr -d '`' <"$ROOT/skills/task-documents/SKILL.md" | grep -F 'A phase marked ⏭️ keeps its row, id and mark' | grep -qF 'a phase R<n> marked ⏸️ with its section'
}
